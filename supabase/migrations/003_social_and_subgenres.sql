-- ReadScape Migration 003:
-- 1. Secondary genres + read-only catalogue tags/sub-genres for users
-- 2. Reader codes & mutual Friendships (read-only library access)
-- 3. Reading Rooms (Book Clubs) with time frames and spoiler-locked reviews

-- =====================================================================
-- 1. Catalogue secondary genre & read-only user tag enforcement
-- =====================================================================
alter table public.catalogue_books
  add column if not exists secondary_genre_id text references public.genres(id) on delete set null;

create index if not exists idx_catalogue_books_secondary_genre
  on public.catalogue_books (secondary_genre_id, published);

-- Lock down tag creation/modification so regular users cannot edit book tags
drop policy if exists "Users can create their own tags" on public.tags;
drop policy if exists "Users can delete their own tags" on public.tags;
drop policy if exists "Users manage own book tags" on public.user_book_tags;

create policy "Users can view own legacy book tags"
  on public.user_book_tags for select
  to authenticated
  using (auth.uid() = user_id);

-- =====================================================================
-- 2. Profiles: Reader Code & Email (for safe friend requests)
-- =====================================================================
alter table public.profiles
  add column if not exists reader_code text unique,
  add column if not exists email text;

update public.profiles p
set
  reader_code = coalesce(p.reader_code, 'RS-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6))),
  email = coalesce(p.email, lower(u.email))
from auth.users u
where u.id = p.id and (p.reader_code is null or p.email is null);

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  fallback_name text;
  gen_code text;
begin
  fallback_name := coalesce(
    nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''),
    nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''),
    split_part(coalesce(new.email, 'Reader'), '@', 1),
    'Reader'
  );
  gen_code := 'RS-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6));

  insert into public.profiles (id, display_name, onboarding_completed, reader_code, email)
  values (new.id, fallback_name, false, gen_code, lower(new.email))
  on conflict (id) do update
    set email = coalesce(public.profiles.email, excluded.email),
        reader_code = coalesce(public.profiles.reader_code, excluded.reader_code);

  return new;
end;
$$;

-- =====================================================================
-- 3. Mutual Friendships & Read-only Library Access
-- =====================================================================
create table if not exists public.friendships (
  id uuid primary key default gen_random_uuid(),
  requester_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  addressee_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'accepted', 'declined')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (requester_id <> addressee_id)
);

create unique index if not exists idx_friendships_unique_pair
  on public.friendships (least(requester_id, addressee_id), greatest(requester_id, addressee_id));

drop trigger if exists friendships_set_updated_at on public.friendships;
create trigger friendships_set_updated_at
  before update on public.friendships
  for each row execute function public.set_updated_at();

alter table public.friendships enable row level security;

create policy "Users view own friendships"
  on public.friendships for select
  to authenticated
  using (auth.uid() = requester_id or auth.uid() = addressee_id);

create policy "Users send friend requests as requester"
  on public.friendships for insert
  to authenticated
  with check (auth.uid() = requester_id and status = 'pending');

create policy "Addressee responds to friend request"
  on public.friendships for update
  to authenticated
  using (auth.uid() = addressee_id)
  with check (auth.uid() = addressee_id and status in ('accepted', 'declined'));

create policy "Participants can remove friendship"
  on public.friendships for delete
  to authenticated
  using (auth.uid() = requester_id or auth.uid() = addressee_id);

create or replace function public.are_friends(user_a uuid, user_b uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.friendships f
    where f.status = 'accepted'
      and (
        (f.requester_id = user_a and f.addressee_id = user_b)
        or (f.requester_id = user_b and f.addressee_id = user_a)
      )
  );
$$;

create or replace function public.send_friend_request(identifier text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  caller_id uuid := auth.uid();
  target_id uuid;
  clean_id text := trim(coalesce(identifier, ''));
  new_id uuid;
begin
  if caller_id is null then
    raise exception 'Authentication required';
  end if;
  if clean_id = '' then
    raise exception 'Please enter an email or Reader Code';
  end if;

  select p.id into target_id
  from public.profiles p
  where lower(p.email) = lower(clean_id)
     or upper(p.reader_code) = upper(clean_id)
  limit 1;

  if target_id is null then
    raise exception 'No reader found with that email or Reader Code';
  end if;
  if target_id = caller_id then
    raise exception 'You cannot send a friend request to yourself';
  end if;

  if exists (
    select 1 from public.friendships f
    where least(f.requester_id, f.addressee_id) = least(caller_id, target_id)
      and greatest(f.requester_id, f.addressee_id) = greatest(caller_id, target_id)
      and f.status in ('pending', 'accepted')
  ) then
    raise exception 'A friend request or connection already exists';
  end if;

  delete from public.friendships f
  where least(f.requester_id, f.addressee_id) = least(caller_id, target_id)
    and greatest(f.requester_id, f.addressee_id) = greatest(caller_id, target_id)
    and f.status = 'declined';

  insert into public.friendships (requester_id, addressee_id, status)
  values (caller_id, target_id, 'pending')
  returning id into new_id;

  return new_id;
end;
$$;

-- Read-only friend SELECT access (never INSERT/UPDATE/DELETE)
create policy "Friends and room members can view basic profile"
  on public.profiles for select
  to authenticated
  using (
    auth.uid() = id
    or public.are_friends(auth.uid(), id)
    or exists (
      select 1 from public.friendships f
      where (f.requester_id = auth.uid() and f.addressee_id = id)
         or (f.addressee_id = auth.uid() and f.requester_id = id)
    )
  );

create policy "Accepted friends can view library read-only"
  on public.user_library_books for select
  to authenticated
  using (auth.uid() = user_id or public.are_friends(auth.uid(), user_id));

create policy "Accepted friends can view book notes read-only"
  on public.book_notes for select
  to authenticated
  using (auth.uid() = user_id or public.are_friends(auth.uid(), user_id));

create policy "Accepted friends can view book quotes read-only"
  on public.book_quotes for select
  to authenticated
  using (auth.uid() = user_id or public.are_friends(auth.uid(), user_id));

-- =====================================================================
-- 4. Reading Rooms (Book Clubs)
-- =====================================================================
create table if not exists public.reading_rooms (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  book_id text not null references public.catalogue_books(id) on delete restrict,
  creator_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  start_date date not null,
  end_date date not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (end_date >= start_date)
);

drop trigger if exists reading_rooms_set_updated_at on public.reading_rooms;
create trigger reading_rooms_set_updated_at
  before update on public.reading_rooms
  for each row execute function public.set_updated_at();

create table if not exists public.reading_room_members (
  room_id uuid not null references public.reading_rooms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  invite_status text not null default 'invited' check (invite_status in ('invited', 'accepted', 'declined')),
  reading_status text not null default 'Want to Read' check (reading_status in ('Want to Read', 'Reading', 'Finished', 'Abandoned')),
  joined_at timestamptz not null default now(),
  primary key (room_id, user_id)
);

create table if not exists public.reading_room_reviews (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.reading_rooms(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  rating integer check (rating is null or (rating >= 1 and rating <= 5)),
  review_text text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (room_id, user_id)
);

drop trigger if exists reading_room_reviews_set_updated_at on public.reading_room_reviews;
create trigger reading_room_reviews_set_updated_at
  before update on public.reading_room_reviews
  for each row execute function public.set_updated_at();

alter table public.reading_rooms enable row level security;
alter table public.reading_room_members enable row level security;
alter table public.reading_room_reviews enable row level security;

create or replace function public.is_room_participant(rid uuid, uid uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.reading_rooms r
    where r.id = rid and r.creator_id = uid
  ) or exists (
    select 1 from public.reading_room_members m
    where m.room_id = rid and m.user_id = uid and m.invite_status in ('invited', 'accepted')
  );
$$;

create or replace function public.can_view_room_reviews(rid uuid, uid uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.reading_rooms r
    join public.reading_room_members m on m.room_id = r.id and m.user_id = uid
    where r.id = rid
      and m.invite_status = 'accepted'
      and (m.reading_status = 'Finished' or current_date > r.end_date)
  );
$$;

create policy "Room participants can view reading rooms"
  on public.reading_rooms for select
  to authenticated
  using (public.is_room_participant(id, auth.uid()));

create policy "Authenticated users create reading rooms"
  on public.reading_rooms for insert
  to authenticated
  with check (auth.uid() = creator_id);

create policy "Creator updates reading room"
  on public.reading_rooms for update
  to authenticated
  using (auth.uid() = creator_id)
  with check (auth.uid() = creator_id);

create policy "Room participants view members"
  on public.reading_room_members for select
  to authenticated
  using (public.is_room_participant(room_id, auth.uid()));

create policy "Creator invites friends or adds self to reading room"
  on public.reading_room_members for insert
  to authenticated
  with check (
    exists (
      select 1 from public.reading_rooms r
      where r.id = room_id and r.creator_id = auth.uid()
    )
    and (user_id = auth.uid() or public.are_friends(auth.uid(), user_id))
  );

create policy "Members update own status in reading room"
  on public.reading_room_members for update
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

create policy "Members view own review or unlocked club reviews"
  on public.reading_room_reviews for select
  to authenticated
  using (
    auth.uid() = user_id
    or public.can_view_room_reviews(room_id, auth.uid())
  );

create policy "Unlocked accepted members post own review"
  on public.reading_room_reviews for insert
  to authenticated
  with check (
    auth.uid() = user_id
    and public.can_view_room_reviews(room_id, auth.uid())
  );

create policy "Members update own review"
  on public.reading_room_reviews for update
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);
