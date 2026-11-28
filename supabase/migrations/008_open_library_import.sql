-- ReadScape Migration 008: On-demand Open Library Book Import RPC
-- Allows authenticated users to import any book discovered via Open Library search
-- into public.catalogue_books without granting arbitrary UPDATE/DELETE permissions
-- on curated books or creating custom tags.
-- Safe to re-run (idempotent).

create or replace function public.import_catalogue_book(
  p_id text,
  p_title text,
  p_author text,
  p_isbn text default '',
  p_publication_year integer default null,
  p_genre_id text default 'fiction',
  p_secondary_genre_id text default null,
  p_description text default '',
  p_cover_url text default '',
  p_tags text[] default '{}'
)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_genre_id text;
  v_sec_genre_id text;
  v_title text;
  v_author text;
  v_cover text;
begin
  v_uid := auth.uid();
  if v_uid is null then
    raise exception 'Authentication required.';
  end if;

  if p_id is null or p_id !~ '^ol-[a-z0-9_-]{2,64}$' then
    raise exception 'Invalid external catalogue book id.';
  end if;

  v_title := left(trim(coalesce(p_title, '')), 300);
  v_author := left(trim(coalesce(p_author, '')), 200);
  if v_title = '' or v_author = '' then
    raise exception 'Book title and author are required.';
  end if;

  select id into v_genre_id from public.genres where id = p_genre_id;
  if v_genre_id is null then
    v_genre_id := 'fiction';
  end if;

  if p_secondary_genre_id is not null and p_secondary_genre_id <> v_genre_id then
    select id into v_sec_genre_id from public.genres where id = p_secondary_genre_id;
  else
    v_sec_genre_id := null;
  end if;

  v_cover := trim(coalesce(p_cover_url, ''));
  if v_cover <> '' and v_cover !~ '^https?://' then
    v_cover := '';
  end if;

  insert into public.catalogue_books (
    id,
    title,
    author,
    isbn,
    publication_year,
    genre_id,
    secondary_genre_id,
    description,
    cover_url,
    published
  ) values (
    p_id,
    v_title,
    v_author,
    left(trim(coalesce(p_isbn, '')), 64),
    p_publication_year,
    v_genre_id,
    v_sec_genre_id,
    left(trim(coalesce(p_description, '')), 600),
    nullif(v_cover, ''),
    true
  )
  on conflict (id) do nothing;

  if p_tags is not null and coalesce(array_length(p_tags, 1), 0) > 0 then
    insert into public.catalogue_book_tags (book_id, tag_id)
    select p_id, t.id
    from public.tags t
    where t.created_by is null
      and lower(t.name) = any(select lower(x) from unnest(p_tags) as x)
    on conflict do nothing;
  end if;

  return p_id;
end;
$$;

revoke all on function public.import_catalogue_book(text, text, text, text, integer, text, text, text, text, text[]) from public;
grant execute on function public.import_catalogue_book(text, text, text, text, integer, text, text, text, text, text[]) to authenticated;
