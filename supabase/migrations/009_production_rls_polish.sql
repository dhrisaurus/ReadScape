-- ReadScape Migration 009: Production RLS Polish for Reading Room Profiles & Grants
-- Safe to re-run (idempotent).

create or replace function public.shares_reading_room(uid_a uuid, uid_b uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.reading_room_members m1
    join public.reading_room_members m2 on m1.room_id = m2.room_id
    where m1.user_id = uid_a
      and m2.user_id = uid_b
      and m1.invite_status <> 'declined'
      and m2.invite_status <> 'declined'
  );
$$;

drop policy if exists "Friends and room members can view basic profile" on public.profiles;
create policy "Friends and room members can view basic profile"
  on public.profiles for select
  to authenticated
  using (
    auth.uid() = id
    or public.are_friends(auth.uid(), id)
    or public.shares_reading_room(auth.uid(), id)
    or exists (
      select 1 from public.friendships f
      where (f.requester_id = auth.uid() and f.addressee_id = id)
         or (f.addressee_id = auth.uid() and f.requester_id = id)
    )
  );

revoke all on function public.send_friend_request(text) from public;
grant execute on function public.send_friend_request(text) to authenticated;
