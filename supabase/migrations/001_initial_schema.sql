-- ReadScape Initial PostgreSQL Schema + Row Level Security (Supabase)
-- Run this migration first in the Supabase SQL Editor or via `supabase db push`.

create extension if not exists pgcrypto;

-- Shared updated_at trigger helper
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

-- 1. User Profiles (1:1 with auth.users)
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default 'Reader',
  onboarding_completed boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger profiles_set_updated_at
  before update on public.profiles
  for each row execute function public.set_updated_at();

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  fallback_name text;
begin
  fallback_name := coalesce(
    nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''),
    nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''),
    split_part(coalesce(new.email, 'Reader'), '@', 1),
    'Reader'
  );

  insert into public.profiles (id, display_name, onboarding_completed)
  values (new.id, fallback_name, false)
  on conflict (id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- 2. Master Genres
create table if not exists public.genres (
  id text primary key,
  name text not null unique,
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

-- 3. User Selected Genres (Onboarding & Initial Recommendations)
create table if not exists public.user_genres (
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  genre_id text not null references public.genres(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, genre_id)
);

-- 4. Master ReadScape Book Catalogue (Strict separation from user library)
create table if not exists public.catalogue_books (
  id text primary key,
  title text not null,
  author text not null,
  isbn text,
  description text not null default '',
  publication_year integer,
  cover_url text,
  genre_id text not null references public.genres(id) on delete restrict,
  published boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_catalogue_books_genre_published
  on public.catalogue_books (genre_id, published);

create trigger catalogue_books_set_updated_at
  before update on public.catalogue_books
  for each row execute function public.set_updated_at();

-- 5. Tags (created_by NULL = canonical catalogue tag; non-null = user custom tag)
create table if not exists public.tags (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  created_by uuid references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create unique index if not exists idx_tags_global_name
  on public.tags (lower(name))
  where created_by is null;

create unique index if not exists idx_tags_user_name
  on public.tags (created_by, lower(name))
  where created_by is not null;

-- 6. Master Catalogue Book Tags
create table if not exists public.catalogue_book_tags (
  book_id text not null references public.catalogue_books(id) on delete cascade,
  tag_id uuid not null references public.tags(id) on delete cascade,
  primary key (book_id, tag_id)
);

-- 7. Personal User Library Entries
create table if not exists public.user_library_books (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  book_id text not null references public.catalogue_books(id) on delete cascade,
  status text not null default 'Want to Read'
    check (status in ('Want to Read', 'Reading', 'Finished', 'Abandoned')),
  rating integer check (rating is null or (rating >= 1 and rating <= 5)),
  is_favourite boolean not null default false,
  started_at date,
  finished_at date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, book_id)
);

create index if not exists idx_user_library_books_user
  on public.user_library_books (user_id, status);

create trigger user_library_books_set_updated_at
  before update on public.user_library_books
  for each row execute function public.set_updated_at();

-- 8. Personal User Book Tags
create table if not exists public.user_book_tags (
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  book_id text not null references public.catalogue_books(id) on delete cascade,
  tag_id uuid not null references public.tags(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, book_id, tag_id)
);

-- 9. Personal Book Notes
create table if not exists public.book_notes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  book_id text not null references public.catalogue_books(id) on delete cascade,
  content text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, book_id)
);

create trigger book_notes_set_updated_at
  before update on public.book_notes
  for each row execute function public.set_updated_at();

-- 10. Personal Book Quotes
create table if not exists public.book_quotes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  book_id text not null references public.catalogue_books(id) on delete cascade,
  quote_text text not null,
  page_number text,
  created_at timestamptz not null default now()
);

create index if not exists idx_book_quotes_user_book
  on public.book_quotes (user_id, book_id, created_at);

-- 11. Dismissed Similar-Book Recommendations
create table if not exists public.dismissed_recommendations (
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  source_book_id text not null references public.catalogue_books(id) on delete cascade,
  recommended_book_id text not null references public.catalogue_books(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, source_book_id, recommended_book_id)
);

-- =====================================================================
-- Row Level Security (RLS)
-- =====================================================================
alter table public.profiles enable row level security;
alter table public.genres enable row level security;
alter table public.user_genres enable row level security;
alter table public.catalogue_books enable row level security;
alter table public.tags enable row level security;
alter table public.catalogue_book_tags enable row level security;
alter table public.user_library_books enable row level security;
alter table public.user_book_tags enable row level security;
alter table public.book_notes enable row level security;
alter table public.book_quotes enable row level security;
alter table public.dismissed_recommendations enable row level security;

-- Public/authenticated readable master data
create policy "Genres readable by authenticated users"
  on public.genres for select
  to authenticated
  using (true);

create policy "Published catalogue books readable by authenticated users"
  on public.catalogue_books for select
  to authenticated
  using (published = true);

create policy "Catalogue book tags readable for published books"
  on public.catalogue_book_tags for select
  to authenticated
  using (
    exists (
      select 1 from public.catalogue_books b
      where b.id = book_id and b.published = true
    )
  );

-- Tags: read canonical or own tags; insert own tags
create policy "Tags readable by owner or canonical"
  on public.tags for select
  to authenticated
  using (created_by is null or auth.uid() = created_by);

create policy "Users can create their own tags"
  on public.tags for insert
  to authenticated
  with check (auth.uid() = created_by);

create policy "Users can delete their own tags"
  on public.tags for delete
  to authenticated
  using (auth.uid() = created_by);

-- Profiles: own profile only
create policy "Users can view own profile"
  on public.profiles for select
  to authenticated
  using (auth.uid() = id);

create policy "Users can insert own profile"
  on public.profiles for insert
  to authenticated
  with check (auth.uid() = id);

create policy "Users can update own profile"
  on public.profiles for update
  to authenticated
  using (auth.uid() = id)
  with check (auth.uid() = id);

-- User Genres
create policy "Users manage own genres"
  on public.user_genres for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

-- User Library Books
create policy "Users manage own library books"
  on public.user_library_books for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

-- User Book Tags
create policy "Users manage own book tags"
  on public.user_book_tags for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

-- Book Notes
create policy "Users manage own book notes"
  on public.book_notes for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

-- Book Quotes
create policy "Users manage own book quotes"
  on public.book_quotes for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

-- Dismissed Recommendations
create policy "Users manage own dismissed recommendations"
  on public.dismissed_recommendations for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);
