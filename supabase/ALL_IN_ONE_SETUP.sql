-- =============================================================================
-- ReadScape Complete All-in-One Supabase Database Setup (001 through 009)
-- Paste this entire file into Supabase SQL Editor and click Run.
-- =============================================================================

-- >>> BEGIN 001_initial_schema.sql <<<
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

drop trigger if exists profiles_set_updated_at on public.profiles;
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

drop trigger if exists user_library_books_set_updated_at on public.user_library_books;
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

drop trigger if exists book_notes_set_updated_at on public.book_notes;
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
-- >>> END 001_initial_schema.sql <<<

-- >>> BEGIN 002_seed_catalogue.sql <<<
-- ReadScape Master Catalogue Seed (15 genres, canonical tags, and 35 published books)
-- Safe to re-run (idempotent upserts).

insert into public.genres (id, name, sort_order) values
  ('fantasy', 'Fantasy', 1),
  ('science-fiction', 'Science Fiction', 2),
  ('mystery-thriller', 'Mystery & Thriller', 3),
  ('romance', 'Romance', 4),
  ('historical-fiction', 'Historical Fiction', 5),
  ('literary-fiction', 'Literary Fiction', 6),
  ('history', 'History', 7),
  ('biography-memoir', 'Biography & Memoir', 8),
  ('business', 'Business', 9),
  ('leadership', 'Leadership', 10),
  ('psychology', 'Psychology', 11),
  ('technology', 'Technology', 12),
  ('science', 'Science', 13),
  ('philosophy', 'Philosophy', 14),
  ('self-development', 'Self Development', 15)
on conflict (id) do update
  set name = excluded.name,
      sort_order = excluded.sort_order;

insert into public.tags (name, created_by)
select t.name, null
from (values
  ('Fantasy'),
  ('Fiction'),
  ('Classic'),
  ('High Fantasy'),
  ('Quest'),
  ('Adventure'),
  ('History'),
  ('Biography'),
  ('Business'),
  ('Leadership'),
  ('Psychology'),
  ('Technology'),
  ('Science'),
  ('Philosophy'),
  ('Nature'),
  ('Mythology')
) as t(name)
where not exists (
  select 1 from public.tags existing
  where existing.created_by is null and lower(existing.name) = lower(t.name)
);

insert into public.catalogue_books (id, title, author, isbn, publication_year, genre_id, description, cover_url, published) values
  ('sapiens', 'Sapiens: A Brief History of Humankind', 'Yuval Noah Harari', '978-0-06-231609-7', 2014, 'history', 'An exploration of how Homo sapiens came to dominate the Earth through shared myths, agriculture, and science.', 'https://covers.openlibrary.org/b/id/8634250-L.jpg', true),
  ('silk-roads', 'The Silk Roads: A New History of the World', 'Peter Frankopan', '978-1-10-191237-9', 2015, 'history', 'A sweeping reassessment of world history centered on the trade routes linking East and West.', 'https://covers.openlibrary.org/b/id/8963642-L.jpg', true),
  ('piranesi', 'Piranesi', 'Susanna Clarke', '978-1-63-557563-7', 2020, 'fantasy', 'An endless house of statues and tides holds a solitary keeper who records its mysteries in his journals.', 'https://covers.openlibrary.org/b/id/10226290-L.jpg', true),
  ('name-of-the-wind', 'The Name of the Wind', 'Patrick Rothfuss', '978-0-75-640407-9', 2007, 'fantasy', 'The tale of Kvothe—musician, arcanist, and legend—recounted in his own words at the Waystone Inn.', 'https://covers.openlibrary.org/b/id/11480483-L.jpg', true),
  ('circe', 'Circe', 'Madeline Miller', '978-0-31-655634-7', 2018, 'fantasy', 'Banished to the island of Aiaia, the goddess Circe hones her witchcraft and crosses paths with Odysseus.', 'https://covers.openlibrary.org/b/id/8739376-L.jpg', true),
  ('earthsea', 'A Wizard of Earthsea', 'Ursula K. Le Guin', '978-0-54-777374-2', 1968, 'fantasy', 'Young Ged travels to the Isle of Roke to learn the true names of all things and face a shadow of his own making.', 'https://covers.openlibrary.org/b/id/13617691-L.jpg', true),
  ('left-hand-of-darkness', 'The Left Hand of Darkness', 'Ursula K. Le Guin', '978-0-44-147812-5', 1969, 'science-fiction', 'A lone human emissary is sent to Winter, an icy alien world whose inhabitants have no fixed gender.', 'https://covers.openlibrary.org/b/id/10618463-L.jpg', true),
  ('dune', 'Dune', 'Frank Herbert', '978-0-44-117271-9', 1965, 'science-fiction', 'Paul Atreides arrives on the desert planet Arrakis, where politics, ecology, and prophecy collide.', 'https://covers.openlibrary.org/b/id/11481354-L.jpg', true),
  ('project-hail-mary', 'Project Hail Mary', 'Andy Weir', '978-0-59-313520-4', 2021, 'science-fiction', 'A lone astronaut awakens millions of miles from home with no memory and the fate of Earth on his shoulders.', 'https://covers.openlibrary.org/b/id/11200092-L.jpg', true),
  ('gone-girl', 'Gone Girl', 'Gillian Flynn', '978-0-30-758837-1', 2012, 'mystery-thriller', 'When Amy Dunne disappears on her fifth wedding anniversary, every clue points uncomfortably close to home.', 'https://covers.openlibrary.org/b/id/8368314-L.jpg', true),
  ('girl-with-the-dragon-tattoo', 'The Girl with the Dragon Tattoo', 'Stieg Larsson', '978-0-30-745454-6', 2005, 'mystery-thriller', 'A disgraced journalist and a brilliant hacker investigate a decades-old disappearance in northern Sweden.', 'https://covers.openlibrary.org/b/id/9274740-L.jpg', true),
  ('pride-and-prejudice', 'Pride and Prejudice', 'Jane Austen', '978-0-14-143951-8', 1813, 'romance', 'Elizabeth Bennet and Fitzwilliam Darcy navigate family pride, social expectations, and first impressions.', 'https://covers.openlibrary.org/b/id/14348537-L.jpg', true),
  ('song-of-achilles', 'The Song of Achilles', 'Madeline Miller', '978-0-06-206062-4', 2011, 'romance', 'A retelling of the Trojan War seen through the devotion between Patroclus and Achilles.', 'https://covers.openlibrary.org/b/id/7098465-L.jpg', true),
  ('wolf-hall', 'Wolf Hall', 'Hilary Mantel', '978-0-80-508068-1', 2009, 'historical-fiction', 'Thomas Cromwell rises from blacksmith’s son to chief minister in the turbulent court of Henry VIII.', 'https://covers.openlibrary.org/b/id/8345848-L.jpg', true),
  ('book-thief', 'The Book Thief', 'Markus Zusak', '978-0-37-584220-7', 2005, 'historical-fiction', 'In 1939 Germany, young Liesel Meminger finds solace in stolen books and shared words.', 'https://covers.openlibrary.org/b/id/15267110-L.jpg', true),
  ('overstory', 'The Overstory', 'Richard Powers', '978-0-39-363552-2', 2018, 'literary-fiction', 'Nine strangers are drawn together by the hidden, centuries-long lives of ancient trees.', 'https://covers.openlibrary.org/b/id/8758252-L.jpg', true),
  ('never-let-me-go', 'Never Let Me Go', 'Kazuo Ishiguro', '978-1-40-007877-6', 2005, 'literary-fiction', 'Kathy looks back on her quiet childhood at Hailsham boarding school and the fate binding its students.', 'https://covers.openlibrary.org/b/id/1047334-L.jpg', true),
  ('gentleman-in-moscow', 'A Gentleman in Moscow', 'Amor Towles', '978-0-67-002619-7', 2016, 'literary-fiction', 'Sentenced to house arrest inside the Metropol Hotel, Count Alexander Rostov builds a rich life within four walls.', 'https://covers.openlibrary.org/b/id/11326818-L.jpg', true),
  ('braiding-sweetgrass', 'Braiding Sweetgrass', 'Robin Wall Kimmerer', '978-1-57-131356-0', 2013, 'biography-memoir', 'A botanist and Indigenous scholar weaves ecological science with traditional teachings of reciprocity with the land.', 'https://covers.openlibrary.org/b/id/7281575-L.jpg', true),
  ('educated', 'Educated', 'Tara Westover', '978-0-39-959050-4', 2018, 'biography-memoir', 'Born to survivalists in the mountains of Idaho, Tara Westover sets foot in a classroom for the first time at seventeen.', 'https://covers.openlibrary.org/b/id/8314077-L.jpg', true),
  ('steve-jobs', 'Steve Jobs', 'Walter Isaacson', '978-1-45-164853-9', 2011, 'biography-memoir', 'An authorized biography chronicling the obsessive craft, vision, and contradictions of Apple’s co-founder.', 'https://covers.openlibrary.org/b/id/12374726-L.jpg', true),
  ('lean-startup', 'The Lean Startup', 'Eric Ries', '978-0-30-788789-4', 2011, 'business', 'How validated learning and rapid experimentation help teams build products people genuinely need.', 'https://covers.openlibrary.org/b/id/7104760-L.jpg', true),
  ('good-to-great', 'Good to Great', 'Jim Collins', '978-0-06-662099-2', 2001, 'business', 'A long-term study of the disciplined people, thought, and action behind enduring companies.', 'https://covers.openlibrary.org/b/id/7431270-L.jpg', true),
  ('leaders-eat-last', 'Leaders Eat Last', 'Simon Sinek', '978-1-59-184532-4', 2014, 'leadership', 'Why teams thrive when leaders create circles of safety, trust, and shared purpose.', 'https://covers.openlibrary.org/b/id/8246311-L.jpg', true),
  ('extreme-ownership', 'Extreme Ownership', 'Jocko Willink & Leif Babin', '978-1-25-006705-0', 2015, 'leadership', 'Principles of accountability and decentralized command applied from high-stakes operations to everyday teams.', 'https://covers.openlibrary.org/b/id/12835042-L.jpg', true),
  ('thinking-fast-and-slow', 'Thinking, Fast and Slow', 'Daniel Kahneman', '978-0-37-427563-1', 2011, 'psychology', 'A landmark tour of the two systems that drive the way we think, judge, and make decisions.', 'https://covers.openlibrary.org/b/id/13290711-L.jpg', true),
  ('mans-search-for-meaning', 'Man''s Search for Meaning', 'Viktor E. Frankl', '978-0-80-701427-1', 1946, 'psychology', 'Psychiatrist Viktor Frankl reflects on survival, human dignity, and the pursuit of meaning.', 'https://covers.openlibrary.org/b/id/8516506-L.jpg', true),
  ('innovators', 'The Innovators', 'Walter Isaacson', '978-1-47-670869-0', 2014, 'technology', 'The story of the collaborative pioneers—from Ada Lovelace to the web—who built the digital age.', 'https://covers.openlibrary.org/b/id/7313659-L.jpg', true),
  ('clean-code', 'Clean Code', 'Robert C. Martin', '978-0-13-235088-4', 2008, 'technology', 'A practical handbook on writing readable, maintainable software with craft and discipline.', 'https://covers.openlibrary.org/b/id/8065615-L.jpg', true),
  ('cosmos', 'Cosmos', 'Carl Sagan', '978-0-34-553943-4', 1980, 'science', 'Carl Sagan traces fifteen billion years of cosmic evolution and humanity’s search for understanding.', 'https://covers.openlibrary.org/b/id/8283901-L.jpg', true),
  ('selfish-gene', 'The Selfish Gene', 'Richard Dawkins', '978-0-19-878860-7', 1976, 'science', 'A lucid account of evolution viewed from the perspective of the gene.', 'https://covers.openlibrary.org/b/id/133936-L.jpg', true),
  ('meditations', 'Meditations', 'Marcus Aurelius', '978-0-14-044933-4', 180, 'philosophy', 'Private journals of the Roman emperor reflecting on Stoic duty, stillness, and character.', 'https://covers.openlibrary.org/b/id/13202688-L.jpg', true),
  ('sophies-world', 'Sophie''s World', 'Jostein Gaarder', '978-0-37-453071-6', 1991, 'philosophy', 'Fourteen-year-old Sophie receives mysterious letters inviting her on a journey through the history of philosophy.', 'https://covers.openlibrary.org/b/id/223463-L.jpg', true),
  ('atomic-habits', 'Atomic Habits', 'James Clear', '978-0-73-521129-2', 2018, 'self-development', 'An actionable framework for compounding tiny daily habits into remarkable long-term change.', 'https://covers.openlibrary.org/b/id/12539702-L.jpg', true),
  ('deep-work', 'Deep Work', 'Cal Newport', '978-1-45-558669-1', 2016, 'self-development', 'Rules for focused success in a distracted world through deliberate, uninterrupted concentration.', 'https://covers.openlibrary.org/b/id/7988607-L.jpg', true)
on conflict (id) do update
  set title = excluded.title,
      author = excluded.author,
      isbn = excluded.isbn,
      publication_year = excluded.publication_year,
      genre_id = excluded.genre_id,
      description = excluded.description,
      cover_url = excluded.cover_url,
      published = excluded.published;

-- Link master catalogue books to canonical tags
with pairs(book_id, tag_name) as (
  values
    ('sapiens', 'History'), ('sapiens', 'Science'), ('sapiens', 'Philosophy'),
    ('silk-roads', 'History'), ('silk-roads', 'Philosophy'),
    ('piranesi', 'Fantasy'), ('piranesi', 'Fiction'),
    ('name-of-the-wind', 'Fantasy'), ('name-of-the-wind', 'High Fantasy'), ('name-of-the-wind', 'Adventure'), ('name-of-the-wind', 'Fiction'),
    ('circe', 'Fantasy'), ('circe', 'Mythology'), ('circe', 'Fiction'),
    ('earthsea', 'Fantasy'), ('earthsea', 'Classic'), ('earthsea', 'Quest'), ('earthsea', 'High Fantasy'),
    ('left-hand-of-darkness', 'Fiction'), ('left-hand-of-darkness', 'Philosophy'), ('left-hand-of-darkness', 'Classic'),
    ('dune', 'Classic'), ('dune', 'Adventure'), ('dune', 'Philosophy'),
    ('project-hail-mary', 'Science'), ('project-hail-mary', 'Adventure'), ('project-hail-mary', 'Fiction'),
    ('gone-girl', 'Fiction'), ('gone-girl', 'Psychology'),
    ('girl-with-the-dragon-tattoo', 'Fiction'), ('girl-with-the-dragon-tattoo', 'Adventure'),
    ('pride-and-prejudice', 'Classic'), ('pride-and-prejudice', 'Fiction'),
    ('song-of-achilles', 'Mythology'), ('song-of-achilles', 'Fiction'),
    ('wolf-hall', 'History'), ('wolf-hall', 'Fiction'),
    ('book-thief', 'History'), ('book-thief', 'Fiction'),
    ('overstory', 'Fiction'), ('overstory', 'Science'), ('overstory', 'Nature'),
    ('never-let-me-go', 'Fiction'), ('never-let-me-go', 'Philosophy'),
    ('gentleman-in-moscow', 'Fiction'), ('gentleman-in-moscow', 'History'),
    ('braiding-sweetgrass', 'Science'), ('braiding-sweetgrass', 'Philosophy'), ('braiding-sweetgrass', 'Biography'), ('braiding-sweetgrass', 'Nature'),
    ('educated', 'Biography'), ('educated', 'Psychology'),
    ('steve-jobs', 'Biography'), ('steve-jobs', 'Technology'), ('steve-jobs', 'Business'),
    ('lean-startup', 'Business'), ('lean-startup', 'Technology'),
    ('good-to-great', 'Business'), ('good-to-great', 'Leadership'),
    ('leaders-eat-last', 'Leadership'), ('leaders-eat-last', 'Business'), ('leaders-eat-last', 'Psychology'),
    ('extreme-ownership', 'Leadership'), ('extreme-ownership', 'Business'),
    ('thinking-fast-and-slow', 'Psychology'), ('thinking-fast-and-slow', 'Science'), ('thinking-fast-and-slow', 'Philosophy'),
    ('mans-search-for-meaning', 'Psychology'), ('mans-search-for-meaning', 'Philosophy'), ('mans-search-for-meaning', 'Biography'),
    ('innovators', 'Technology'), ('innovators', 'History'), ('innovators', 'Biography'),
    ('clean-code', 'Technology'),
    ('cosmos', 'Science'), ('cosmos', 'Philosophy'), ('cosmos', 'History'),
    ('selfish-gene', 'Science'), ('selfish-gene', 'Classic'),
    ('meditations', 'Philosophy'), ('meditations', 'History'), ('meditations', 'Classic'),
    ('sophies-world', 'Philosophy'), ('sophies-world', 'Fiction'),
    ('atomic-habits', 'Psychology'), ('atomic-habits', 'Leadership'),
    ('deep-work', 'Psychology'), ('deep-work', 'Technology')
)
insert into public.catalogue_book_tags (book_id, tag_id)
select p.book_id, t.id
from pairs p
join public.tags t on t.created_by is null and lower(t.name) = lower(p.tag_name)
on conflict do nothing;
-- >>> END 002_seed_catalogue.sql <<<

-- >>> BEGIN 003_social_and_subgenres.sql <<<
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
-- >>> END 003_social_and_subgenres.sql <<<

-- >>> BEGIN 004_seed_expanded_catalogue.sql <<<
-- ReadScape Migration 004: Expanded Catalogue (77 total books with sub-genres/tropes & secondary genres)
-- Safe to re-run (idempotent upserts).

-- Ensure all canonical sub-genre & trope tags exist
insert into public.tags (name, created_by)
select t.name, null
from (values
  ('Romantasy'),
  ('Enemies to Lovers'),
  ('Arranged Marriage'),
  ('Slow Burn'),
  ('Second Chance'),
  ('Contemporary Romance'),
  ('Historical Romance'),
  ('High Fantasy'),
  ('Cozy Fantasy'),
  ('Dark Fantasy'),
  ('Dark Academia'),
  ('Mythology'),
  ('Quest'),
  ('Adventure'),
  ('Whodunit'),
  ('Psychological Thriller'),
  ('Cozy Mystery'),
  ('Space Opera'),
  ('Cyberpunk'),
  ('Dystopian'),
  ('World War II'),
  ('Magical Realism'),
  ('Gothic'),
  ('Classic'),
  ('Ancient History'),
  ('Memoir'),
  ('Behavioral Economics'),
  ('Startup Strategy'),
  ('Neuroscience'),
  ('AI & Computing'),
  ('Astrophysics'),
  ('Stoicism'),
  ('Habit & Mindset'),
  ('Productivity'),
  ('Nature'),
  ('Fantasy'),
  ('Fiction'),
  ('History'),
  ('Biography'),
  ('Business'),
  ('Leadership'),
  ('Psychology'),
  ('Technology'),
  ('Science'),
  ('Philosophy'),
  ('Mystery')
) as t(name)
where not exists (
  select 1 from public.tags existing
  where existing.created_by is null and lower(existing.name) = lower(t.name)
);

-- Update secondary genres on original seed books
update public.catalogue_books set secondary_genre_id = 'literary-fiction' where id = 'piranesi';
update public.catalogue_books set secondary_genre_id = 'historical-fiction' where id in ('circe', 'gentleman-in-moscow');
update public.catalogue_books set secondary_genre_id = 'literary-fiction' where id = 'pride-and-prejudice';
update public.catalogue_books set secondary_genre_id = 'historical-fiction' where id = 'song-of-achilles';
update public.catalogue_books set secondary_genre_id = 'philosophy' where id in ('left-hand-of-darkness', 'cosmos');
update public.catalogue_books set secondary_genre_id = 'science' where id in ('project-hail-mary', 'overstory', 'sapiens');
update public.catalogue_books set secondary_genre_id = 'psychology' where id in ('gone-girl', 'leaders-eat-last');
update public.catalogue_books set secondary_genre_id = 'literary-fiction' where id = 'pachinko';
update public.catalogue_books set secondary_genre_id = 'science' where id = 'braiding-sweetgrass';
update public.catalogue_books set secondary_genre_id = 'technology' where id in ('steve-jobs', 'lean-startup', 'deep-work');
update public.catalogue_books set secondary_genre_id = 'leadership' where id = 'good-to-great';
update public.catalogue_books set secondary_genre_id = 'business' where id = 'thinking-fast-and-slow';
update public.catalogue_books set secondary_genre_id = 'philosophy' where id = 'mans-search-for-meaning';
update public.catalogue_books set secondary_genre_id = 'history' where id in ('innovators', 'meditations');
update public.catalogue_books set secondary_genre_id = 'psychology' where id = 'atomic-habits';

-- Insert expanded catalogue books (Romantasy, tropes, deeper sub-genres)
insert into public.catalogue_books (id, title, author, isbn, publication_year, genre_id, secondary_genre_id, description, cover_url, published) values
  ('fourth-wing', 'Fourth Wing', 'Rebecca Yarros', '978-1-64-937404-2', 2023, 'fantasy', 'romance', 'At Basgiath War College, dragon rider cadets forge deadly bonds while sparks fly between sworn rivals.', 'https://covers.openlibrary.org/b/id/14407898-L.jpg', true),
  ('acotar', 'A Court of Thorns and Roses', 'Sarah J. Maas', '978-1-61-963444-2', 2015, 'fantasy', 'romance', 'A huntress is dragged into a treacherous magical realm where an ancient curse binds fae courts.', 'https://covers.openlibrary.org/b/id/15254465-L.jpg', true),
  ('radiance', 'Radiance', 'Grace Draven', '978-1-94-136707-0', 2015, 'fantasy', 'romance', 'Two strangers from rival kingdoms enter a political marriage and build an unexpected, tender alliance.', 'https://covers.openlibrary.org/b/id/8466651-L.jpg', true),
  ('cruel-prince', 'The Cruel Prince', 'Holly Black', '978-0-31-631027-7', 2018, 'fantasy', 'romance', 'Mortal Jude fights for power in the High Court of Faerie while locking wits with wicked Prince Cardan.', 'https://covers.openlibrary.org/b/id/8361789-L.jpg', true),
  ('divine-rivals', 'Divine Rivals', 'Rebecca Ross', '978-1-25-085743-9', 2023, 'fantasy', 'romance', 'Two rival journalists correspond unknowingly through enchanted typewriters amidst a war of gods.', 'https://covers.openlibrary.org/b/id/13268161-L.jpg', true),
  ('fate-inked-in-blood', 'A Fate Inked in Blood', 'Danielle L. Jensen', '978-0-59-359985-3', 2024, 'fantasy', 'romance', 'A Norse shield-maiden bound by an unwanted marriage discovers divine magic and forbidden attraction.', 'https://covers.openlibrary.org/b/id/14599789-L.jpg', true),
  ('legends-and-lattes', 'Legends & Lattes', 'Travis Baldree', '978-1-25-088608-8', 2022, 'fantasy', 'romance', 'An orc barbarian retires from adventure to open the first coffee shop in a bustling fantasy city.', 'https://covers.openlibrary.org/b/id/13028635-L.jpg', true),
  ('poppy-war', 'The Poppy War', 'R. F. Kuang', '978-0-06-266256-9', 2018, 'fantasy', null, 'A war orphan earns a place at a prestigious military academy and awakens dangerous shamanic power.', 'https://covers.openlibrary.org/b/id/8463552-L.jpg', true),
  ('hating-game', 'The Hating Game', 'Sally Thorne', '978-0-06-243959-8', 2016, 'romance', null, 'Two fiercely competitive executive assistants wage an escalating office prank war for a single promotion.', 'https://covers.openlibrary.org/b/id/9247684-L.jpg', true),
  ('book-lovers', 'Book Lovers', 'Emily Henry', '978-0-59-333483-6', 2022, 'romance', null, 'A cutthroat literary agent keeps running into her brooding editorial nemesis in a small North Carolina town.', 'https://covers.openlibrary.org/b/id/11567819-L.jpg', true),
  ('marriage-portrait', 'The Marriage Portrait', 'Maggie O''Farrell', '978-0-59-332062-4', 2022, 'romance', 'historical-fiction', 'Young Lucrezia de'' Medici enters a perilous Renaissance arranged marriage to the Duke of Ferrara.', 'https://covers.openlibrary.org/b/id/12941223-L.jpg', true),
  ('viscount-who-loved-me', 'The Viscount Who Loved Me', 'Julia Quinn', '978-0-06-314132-2', 2000, 'romance', 'historical-fiction', 'Anthony Bridgerton sets out to marry sensibly—until his bride''s fiercely protective older sister intervenes.', 'https://covers.openlibrary.org/b/id/492893-L.jpg', true),
  ('love-hypothesis', 'The Love Hypothesis', 'Ali Hazelwood', '978-0-59-333682-3', 2021, 'romance', null, 'A PhD candidate enters a fake dating arrangement with a famously grumpy young biology professor.', 'https://covers.openlibrary.org/b/id/10601402-L.jpg', true),
  ('happy-place', 'Happy Place', 'Emily Henry', '978-0-59-344127-5', 2023, 'romance', null, 'Former fiancés pretend to still be together for one last week at their friends'' Maine cottage.', 'https://covers.openlibrary.org/b/id/13233403-L.jpg', true),
  ('nineteen-eighty-four', 'Nineteen Eighty-Four', 'George Orwell', '978-0-45-152493-5', 1949, 'science-fiction', 'philosophy', 'Winston Smith navigates surveillance, doublethink, and forbidden rebellion in Oceania.', 'https://covers.openlibrary.org/b/id/9267242-L.jpg', true),
  ('neuromancer', 'Neuromancer', 'William Gibson', '978-0-44-156959-5', 1984, 'science-fiction', 'technology', 'A washed-up console cowboy is hired for one last cyberspace heist against a powerful AI.', 'https://covers.openlibrary.org/b/id/283860-L.jpg', true),
  ('hyperion', 'Hyperion', 'Dan Simmons', '978-0-55-328368-6', 1989, 'science-fiction', null, 'Seven pilgrims travel to the Time Tombs on Hyperion, each carrying a story that shapes humanity''s fate.', 'https://covers.openlibrary.org/b/id/380332-L.jpg', true),
  ('red-rising', 'Red Rising', 'Pierce Brown', '978-0-34-553978-6', 2014, 'science-fiction', 'fantasy', 'Darrow, a low-caste miner on Mars, infiltrates the ruling Gold elite to ignite a revolution.', 'https://covers.openlibrary.org/b/id/7316188-L.jpg', true),
  ('and-then-there-were-none', 'And Then There Were None', 'Agatha Christie', '978-0-06-207348-8', 1939, 'mystery-thriller', null, 'Ten strangers invited to an isolated island are accused of past crimes—and begin vanishing one by one.', 'https://covers.openlibrary.org/b/id/11172296-L.jpg', true),
  ('silent-patient', 'The Silent Patient', 'Alex Michaelides', '978-1-25-030169-7', 2018, 'mystery-thriller', 'psychology', 'A criminal psychotherapist becomes obsessed with uncovering why a famed painter stopped speaking.', 'https://covers.openlibrary.org/b/id/9407338-L.jpg', true),
  ('secret-history', 'The Secret History', 'Donna Tartt', '978-1-40-003170-2', 1992, 'mystery-thriller', 'literary-fiction', 'An elite group of classics students at a Vermont college cross an irreversible line during an ancient rite.', 'https://covers.openlibrary.org/b/id/744854-L.jpg', true),
  ('thursday-murder-club', 'The Thursday Murder Club', 'Richard Osman', '978-1-98-488096-3', 2020, 'mystery-thriller', null, 'Four sharp-witted retirees meet weekly to solve cold cases until a real murder lands on their doorstep.', 'https://covers.openlibrary.org/b/id/10201431-L.jpg', true),
  ('all-the-light-we-cannot-see', 'All the Light We Cannot See', 'Anthony Doerr', '978-1-47-674658-6', 2014, 'historical-fiction', null, 'A blind French girl and a German boy''s paths converge in occupied Saint-Malo during World War II.', 'https://covers.openlibrary.org/b/id/14559680-L.jpg', true),
  ('nightingale', 'The Nightingale', 'Kristin Hannah', '978-0-31-257722-3', 2015, 'historical-fiction', 'romance', 'Two sisters in occupied France take vastly different, courageous paths to resist and survive.', 'https://covers.openlibrary.org/b/id/8314147-L.jpg', true),
  ('pachinko', 'Pachinko', 'Min Jin Lee', '978-1-45-556392-0', 2017, 'historical-fiction', 'literary-fiction', 'Four generations of a resilient Korean family fight to build a life in twentieth-century Japan.', 'https://covers.openlibrary.org/b/id/8044605-L.jpg', true),
  ('one-hundred-years-of-solitude', 'One Hundred Years of Solitude', 'Gabriel García Márquez', '978-0-06-088328-7', 1967, 'literary-fiction', null, 'The mythic rise and fall of the Buendía family in the isolated town of Macondo.', 'https://covers.openlibrary.org/b/id/12627383-L.jpg', true),
  ('rebecca', 'Rebecca', 'Daphne du Maurier', '978-0-38-073040-7', 1938, 'literary-fiction', 'mystery-thriller', 'A young bride arrives at Manderley estate only to find the house haunted by the shadow of its first mistress.', 'https://covers.openlibrary.org/b/id/8238729-L.jpg', true),
  ('spqr', 'SPQR: A History of Ancient Rome', 'Mary Beard', '978-0-87-140423-7', 2015, 'history', null, 'A vivid portrait of how Rome grew from an insignificant village into an empire spanning three continents.', 'https://covers.openlibrary.org/b/id/7418788-L.jpg', true),
  ('dawn-of-everything', 'The Dawn of Everything', 'David Graeber & David Wengrow', '978-0-37-415735-7', 2021, 'history', 'philosophy', 'A bold rethinking of early human societies, cities, and the origins of freedom and inequality.', 'https://covers.openlibrary.org/b/id/11359192-L.jpg', true),
  ('when-breath-becomes-air', 'When Breath Becomes Air', 'Paul Kalanithi', '978-0-81-298840-6', 2016, 'biography-memoir', 'philosophy', 'A neurosurgeon facing terminal lung cancer reflects on mortality, purpose, and what makes life worth living.', 'https://covers.openlibrary.org/b/id/11463139-L.jpg', true),
  ('zero-to-one', 'Zero to One', 'Peter Thiel & Blake Masters', '978-0-80-413929-8', 2014, 'business', 'technology', 'Notes on startups and how to build companies that create genuinely new value.', 'https://covers.openlibrary.org/b/id/9002334-L.jpg', true),
  ('hard-thing-about-hard-things', 'The Hard Thing About Hard Things', 'Ben Horowitz', '978-0-06-227320-8', 2014, 'business', 'leadership', 'Unvarnished advice on leading companies through crises when there are no easy answers.', 'https://covers.openlibrary.org/b/id/7279515-L.jpg', true),
  ('daring-greatly', 'Daring Greatly', 'Brené Brown', '978-1-59-240841-2', 2012, 'leadership', 'psychology', 'How the courage to be vulnerable transforms leadership, creativity, and connection.', 'https://covers.openlibrary.org/b/id/7367250-L.jpg', true),
  ('start-with-why', 'Start with Why', 'Simon Sinek', '978-1-59-184644-4', 2009, 'leadership', 'business', 'How great leaders inspire action by beginning with purpose before process or product.', 'https://covers.openlibrary.org/b/id/6395237-L.jpg', true),
  ('predictably-irrational', 'Predictably Irrational', 'Dan Ariely', '978-0-06-135324-6', 2008, 'psychology', 'business', 'Experiments revealing the hidden cognitive forces that shape our daily choices and prices.', 'https://covers.openlibrary.org/b/id/2314080-L.jpg', true),
  ('body-keeps-the-score', 'The Body Keeps the Score', 'Bessel van der Kolk', '978-0-14-312774-1', 2014, 'psychology', 'science', 'How trauma reshapes mind and body, and the neurobiological paths toward recovery.', 'https://covers.openlibrary.org/b/id/8315367-L.jpg', true),
  ('alignment-problem', 'The Alignment Problem', 'Brian Christian', '978-0-39-363582-9', 2020, 'technology', 'philosophy', 'How machine learning researchers grapple with making artificial intelligence reflect human values.', 'https://covers.openlibrary.org/b/id/10678431-L.jpg', true),
  ('brief-history-of-time', 'A Brief History of Time', 'Stephen Hawking', '978-0-55-338016-3', 1988, 'science', null, 'Stephen Hawking''s accessible journey through black holes, relativity, and the origin of the universe.', 'https://covers.openlibrary.org/b/id/10432365-L.jpg', true),
  ('the-gene', 'The Gene: An Intimate History', 'Siddhartha Mukherjee', '978-1-47-673350-0', 2016, 'science', 'history', 'The story of heredity from Mendel''s monastery garden to modern gene editing.', 'https://covers.openlibrary.org/b/id/11320163-L.jpg', true),
  ('letters-from-a-stoic', 'Letters from a Stoic', 'Seneca', '978-0-14-044210-6', 65, 'philosophy', null, 'Seneca''s timeless letters on friendship, resilience, simplicity, and mastering one''s own mind.', 'https://covers.openlibrary.org/b/id/103759-L.jpg', true),
  ('mindset', 'Mindset', 'Carol S. Dweck', '978-0-34-547232-8', 2006, 'self-development', 'psychology', 'How adopting a growth mindset reshapes learning, resilience, and creative achievement.', 'https://covers.openlibrary.org/b/id/746414-L.jpg', true),
  ('essentialism', 'Essentialism', 'Greg McKeown', '978-0-80-413738-6', 2014, 'self-development', null, 'The disciplined pursuit of less—focusing energy only on what truly matters.', 'https://covers.openlibrary.org/b/id/7285986-L.jpg', true)
on conflict (id) do update
  set title = excluded.title,
      author = excluded.author,
      isbn = excluded.isbn,
      publication_year = excluded.publication_year,
      genre_id = excluded.genre_id,
      secondary_genre_id = excluded.secondary_genre_id,
      description = excluded.description,
      cover_url = excluded.cover_url,
      published = excluded.published;

with pairs(book_id, tag_name) as (
  values
    ('fourth-wing', 'Romantasy'), ('fourth-wing', 'Enemies to Lovers'), ('fourth-wing', 'High Fantasy'), ('fourth-wing', 'Fantasy'),
    ('acotar', 'Romantasy'), ('acotar', 'Enemies to Lovers'), ('acotar', 'High Fantasy'), ('acotar', 'Fantasy'),
    ('radiance', 'Romantasy'), ('radiance', 'Arranged Marriage'), ('radiance', 'Slow Burn'), ('radiance', 'Fantasy'),
    ('cruel-prince', 'Romantasy'), ('cruel-prince', 'Enemies to Lovers'), ('cruel-prince', 'Dark Fantasy'), ('cruel-prince', 'Fantasy'),
    ('divine-rivals', 'Romantasy'), ('divine-rivals', 'Enemies to Lovers'), ('divine-rivals', 'Slow Burn'), ('divine-rivals', 'Fantasy'),
    ('fate-inked-in-blood', 'Romantasy'), ('fate-inked-in-blood', 'Mythology'), ('fate-inked-in-blood', 'Arranged Marriage'), ('fate-inked-in-blood', 'Fantasy'),
    ('legends-and-lattes', 'Cozy Fantasy'), ('legends-and-lattes', 'Slow Burn'), ('legends-and-lattes', 'Fantasy'), ('legends-and-lattes', 'Fiction'),
    ('poppy-war', 'Dark Fantasy'), ('poppy-war', 'High Fantasy'), ('poppy-war', 'Fantasy'),
    ('hating-game', 'Enemies to Lovers'), ('hating-game', 'Contemporary Romance'),
    ('book-lovers', 'Enemies to Lovers'), ('book-lovers', 'Contemporary Romance'), ('book-lovers', 'Slow Burn'),
    ('marriage-portrait', 'Arranged Marriage'), ('marriage-portrait', 'Historical Romance'), ('marriage-portrait', 'Fiction'),
    ('viscount-who-loved-me', 'Enemies to Lovers'), ('viscount-who-loved-me', 'Historical Romance'), ('viscount-who-loved-me', 'Arranged Marriage'),
    ('love-hypothesis', 'Slow Burn'), ('love-hypothesis', 'Contemporary Romance'), ('love-hypothesis', 'Dark Academia'),
    ('happy-place', 'Second Chance'), ('happy-place', 'Contemporary Romance'),
    ('nineteen-eighty-four', 'Dystopian'), ('nineteen-eighty-four', 'Classic'), ('nineteen-eighty-four', 'Philosophy'),
    ('neuromancer', 'Cyberpunk'), ('neuromancer', 'Technology'), ('neuromancer', 'Classic'),
    ('hyperion', 'Space Opera'), ('hyperion', 'Adventure'), ('hyperion', 'Classic'),
    ('red-rising', 'Dystopian'), ('red-rising', 'Adventure'), ('red-rising', 'Space Opera'),
    ('and-then-there-were-none', 'Whodunit'), ('and-then-there-were-none', 'Classic'), ('and-then-there-were-none', 'Fiction'),
    ('silent-patient', 'Psychological Thriller'), ('silent-patient', 'Psychology'),
    ('secret-history', 'Dark Academia'), ('secret-history', 'Psychological Thriller'), ('secret-history', 'Fiction'),
    ('thursday-murder-club', 'Cozy Mystery'), ('thursday-murder-club', 'Whodunit'), ('thursday-murder-club', 'Fiction'),
    ('all-the-light-we-cannot-see', 'World War II'), ('all-the-light-we-cannot-see', 'History'), ('all-the-light-we-cannot-see', 'Fiction'),
    ('nightingale', 'World War II'), ('nightingale', 'Historical Romance'), ('nightingale', 'History'),
    ('pachinko', 'History'), ('pachinko', 'Classic'), ('pachinko', 'Fiction'),
    ('one-hundred-years-of-solitude', 'Magical Realism'), ('one-hundred-years-of-solitude', 'Classic'), ('one-hundred-years-of-solitude', 'Fiction'),
    ('rebecca', 'Gothic'), ('rebecca', 'Classic'), ('rebecca', 'Psychological Thriller'),
    ('spqr', 'Ancient History'), ('spqr', 'History'),
    ('dawn-of-everything', 'Ancient History'), ('dawn-of-everything', 'History'), ('dawn-of-everything', 'Philosophy'),
    ('when-breath-becomes-air', 'Memoir'), ('when-breath-becomes-air', 'Biography'), ('when-breath-becomes-air', 'Philosophy'), ('when-breath-becomes-air', 'Psychology'),
    ('zero-to-one', 'Startup Strategy'), ('zero-to-one', 'Business'), ('zero-to-one', 'Technology'),
    ('hard-thing-about-hard-things', 'Startup Strategy'), ('hard-thing-about-hard-things', 'Business'), ('hard-thing-about-hard-things', 'Leadership'),
    ('daring-greatly', 'Leadership'), ('daring-greatly', 'Psychology'), ('daring-greatly', 'Habit & Mindset'),
    ('start-with-why', 'Leadership'), ('start-with-why', 'Business'),
    ('predictably-irrational', 'Behavioral Economics'), ('predictably-irrational', 'Psychology'), ('predictably-irrational', 'Business'),
    ('body-keeps-the-score', 'Neuroscience'), ('body-keeps-the-score', 'Psychology'), ('body-keeps-the-score', 'Science'),
    ('alignment-problem', 'AI & Computing'), ('alignment-problem', 'Technology'), ('alignment-problem', 'Philosophy'),
    ('brief-history-of-time', 'Astrophysics'), ('brief-history-of-time', 'Science'), ('brief-history-of-time', 'Classic'),
    ('the-gene', 'Science'), ('the-gene', 'History'),
    ('letters-from-a-stoic', 'Stoicism'), ('letters-from-a-stoic', 'Philosophy'), ('letters-from-a-stoic', 'Classic'),
    ('mindset', 'Habit & Mindset'), ('mindset', 'Psychology'),
    ('essentialism', 'Productivity'), ('essentialism', 'Habit & Mindset'),
    ('pride-and-prejudice', 'Enemies to Lovers'), ('pride-and-prejudice', 'Historical Romance'), ('pride-and-prejudice', 'Slow Burn'),
    ('song-of-achilles', 'Historical Romance'),
    ('dune', 'Space Opera'),
    ('project-hail-mary', 'Space Opera'),
    ('braiding-sweetgrass', 'Memoir'),
    ('educated', 'Memoir'),
    ('thinking-fast-and-slow', 'Behavioral Economics'),
    ('mans-search-for-meaning', 'Memoir'),
    ('innovators', 'AI & Computing'),
    ('cosmos', 'Astrophysics'),
    ('meditations', 'Stoicism'),
    ('atomic-habits', 'Habit & Mindset'), ('atomic-habits', 'Productivity'),
    ('deep-work', 'Productivity'), ('deep-work', 'Habit & Mindset')
)
insert into public.catalogue_book_tags (book_id, tag_id)
select p.book_id, t.id
from pairs p
join public.tags t on t.created_by is null and lower(t.name) = lower(p.tag_name)
on conflict do nothing;
-- >>> END 004_seed_expanded_catalogue.sql <<<

-- >>> BEGIN 005_seed_series_and_subgenres.sql <<<
-- ReadScape Migration 005: Series & Sub-genre Expansion (Harry Potter, Percy Jackson, Rick Riordan, YA/Fantasy/Classics)
-- Safe to re-run (idempotent).

insert into public.tags (name, created_by)
select t.name, null
from (values
  ('Adventure'),
  ('Boarding School Fantasy'),
  ('Chosen One'),
  ('Classic'),
  ('Contemporary Romance'),
  ('Dark Fantasy'),
  ('Dystopian'),
  ('Egyptian Mythology'),
  ('Enemies to Lovers'),
  ('Found Family'),
  ('Greek Mythology'),
  ('Hard Sci-Fi'),
  ('Heist'),
  ('High Fantasy'),
  ('Historical Fiction'),
  ('Historical Mystery'),
  ('Historical Romance'),
  ('Middle Grade'),
  ('Norse Mythology'),
  ('Psychological Thriller'),
  ('Quest'),
  ('Roman Mythology'),
  ('Romantasy'),
  ('Science'),
  ('Second Chance'),
  ('Slow Burn'),
  ('Space Opera'),
  ('Time Travel'),
  ('Whodunit'),
  ('Young Adult')
) as t(name)
where not exists (
  select 1 from public.tags existing
  where existing.created_by is null and lower(existing.name) = lower(t.name)
);

insert into public.catalogue_books (id, title, author, isbn, publication_year, genre_id, secondary_genre_id, description, cover_url, published) values
  ('hp-1', 'Harry Potter and the Philosopher''s Stone', 'J. K. Rowling', '8498388910', 1997, 'fantasy', null, 'Harry Potter discovers on his eleventh birthday that he is a wizard and begins his first year at Hogwarts.', 'https://covers.openlibrary.org/b/id/15155833-L.jpg', true),
  ('hp-2', 'Harry Potter and the Chamber of Secrets', 'J. K. Rowling', '8478884955', 1998, 'fantasy', 'mystery-thriller', 'A hidden chamber beneath Hogwarts is opened, and Harry must uncover the truth behind the petrifications.', 'https://covers.openlibrary.org/b/id/15158664-L.jpg', true),
  ('hp-3', 'Harry Potter and the Prisoner of Azkaban', 'J. K. Rowling', '1526606178', 1999, 'fantasy', 'mystery-thriller', 'Sirius Black escapes Azkaban as Harry learns the truth about his parents and the Marauders.', 'https://covers.openlibrary.org/b/id/10580435-L.jpg', true),
  ('hp-4', 'Harry Potter and the Goblet of Fire', 'J. K. Rowling', '9781781100523', 2000, 'fantasy', null, 'Hogwarts hosts the Triwizard Tournament, and Harry is unexpectedly drawn into its deadly trials.', 'https://covers.openlibrary.org/b/id/12059372-L.jpg', true),
  ('hp-5', 'Harry Potter and the Order of the Phoenix', 'J. K. Rowling', '9783551313157', 2003, 'fantasy', null, 'As the Ministry denies Voldemort''s return, Harry trains fellow students in secret.', 'https://covers.openlibrary.org/b/id/15158666-L.jpg', true),
  ('hp-6', 'Harry Potter and the Half-Blood Prince', 'J. K. Rowling', '0747584672', 2005, 'fantasy', 'mystery-thriller', 'Dumbledore and Harry delve into Voldemort''s past while an old potions textbook hides dark secrets.', 'https://covers.openlibrary.org/b/id/10716273-L.jpg', true),
  ('hp-7', 'Harry Potter and the Deathly Hallows', 'J. K. Rowling', '1526618370', 2007, 'fantasy', null, 'Harry, Ron, and Hermione leave Hogwarts behind to hunt down the remaining Horcruxes.', 'https://covers.openlibrary.org/b/id/15158660-L.jpg', true),
  ('pjo-1', 'The Lightning Thief', 'Rick Riordan', '4593533864', 2005, 'fantasy', null, 'Twelve-year-old Percy Jackson discovers he is a demigod son of Poseidon and embarks on a quest to stop a war.', 'https://covers.openlibrary.org/b/id/7239831-L.jpg', true),
  ('pjo-2', 'The Sea of Monsters', 'Rick Riordan', '0439027020', 2005, 'fantasy', null, 'Percy and his friends sail into the Sea of Monsters to rescue Grover and save Camp Half-Blood.', 'https://covers.openlibrary.org/b/id/108909-L.jpg', true),
  ('pjo-3', 'The Titan''s Curse', 'Rick Riordan', '9788392883777', 2007, 'fantasy', null, 'When Artemis is kidnapped, Percy joins the Hunters on a perilous winter quest.', 'https://covers.openlibrary.org/b/id/14601475-L.jpg', true),
  ('pjo-4', 'The Battle of the Labyrinth', 'Rick Riordan', '8416310068', 2005, 'fantasy', null, 'Percy navigates Daedalus''s shifting underground Labyrinth before Kronos''s army can breach camp.', 'https://covers.openlibrary.org/b/id/6274739-L.jpg', true),
  ('pjo-5', 'The Last Olympian', 'Rick Riordan', '0141382937', 2008, 'fantasy', null, 'Demigods stand together to defend Manhattan and Mount Olympus in the final battle against Kronos.', 'https://covers.openlibrary.org/b/id/6624107-L.jpg', true),
  ('hoo-1', 'The Lost Hero', 'Rick Riordan', '9785699503315', 2010, 'fantasy', null, 'Jason awakens with no memories aboard a school bus and learns of a prophecy uniting Greek and Roman demigods.', 'https://covers.openlibrary.org/b/id/12848687-L.jpg', true),
  ('hoo-2', 'The Son of Neptune', 'Rick Riordan', '9798855113051', 2011, 'fantasy', null, 'Percy arrives at Camp Jupiter with his memories wiped and must help free Death himself.', 'https://covers.openlibrary.org/b/id/13012024-L.jpg', true),
  ('hoo-3', 'The Mark of Athena', 'Rick Riordan', '8490430101', 2011, 'fantasy', null, 'Seven demigods sail aboard the Argo II toward Rome as Annabeth follows the Mark of Athena.', 'https://covers.openlibrary.org/b/id/12848680-L.jpg', true),
  ('hoo-4', 'The House of Hades', 'Rick Riordan', '0804171661', 2013, 'fantasy', null, 'Separated from their crew, Percy and Annabeth must survive a perilous journey through Tartarus.', 'https://covers.openlibrary.org/b/id/8057334-L.jpg', true),
  ('hoo-5', 'The Blood of Olympus', 'Rick Riordan', '8580575958', 2014, 'fantasy', null, 'The demigods race to stop Gaea from awakening at the Acropolis.', 'https://covers.openlibrary.org/b/id/7303498-L.jpg', true),
  ('kc-1', 'The Red Pyramid', 'Rick Riordan', '9781484485835', 2010, 'fantasy', null, 'Siblings Carter and Sadie Kane unleash ancient Egyptian gods and discover their family''s magician legacy.', 'https://covers.openlibrary.org/b/id/11272966-L.jpg', true),
  ('kc-2', 'The Throne of Fire', 'Rick Riordan', '6050901953', 2011, 'fantasy', null, 'Carter and Sadie must awaken Ra to prevent Apophis from swallowing the sun.', 'https://covers.openlibrary.org/b/id/6934834-L.jpg', true),
  ('kc-3', 'The Serpent''s Shadow', 'Rick Riordan', '1423142020', 2012, 'fantasy', null, 'The Kane siblings race against the serpent of chaos in a final stand for Ma''at.', 'https://covers.openlibrary.org/b/id/7269191-L.jpg', true),
  ('mc-1', 'The Sword of Summer', 'Rick Riordan', '1423160924', 2015, 'fantasy', null, 'Magnus Chase dies defending Boston and awakens in Valhalla to stop Ragnarok.', 'https://covers.openlibrary.org/b/id/13012106-L.jpg', true),
  ('mc-2', 'The Hammer of Thor', 'Rick Riordan', '1368000371', 2016, 'fantasy', null, 'Thor''s hammer goes missing, forcing Magnus and his friends to strike an uneasy bargain.', 'https://covers.openlibrary.org/b/id/7908649-L.jpg', true),
  ('mc-3', 'The Ship of the Dead', 'Rick Riordan', '9781423160939', 2017, 'fantasy', null, 'Magnus sails to Niflheim to stop Loki from unleashing the Ship of the Dead.', 'https://covers.openlibrary.org/b/id/13012117-L.jpg', true),
  ('toa-1', 'The Hidden Oracle', 'Rick Riordan', '0525433333', 2016, 'fantasy', null, 'Cast down to New York as a mortal teenager, Apollo must restore five ancient oracles.', 'https://covers.openlibrary.org/b/id/7442820-L.jpg', true),
  ('toa-2', 'The Dark Prophecy', 'Rick Riordan', '9780141363950', 2017, 'fantasy', null, 'Apollo and Meg journey to Indianapolis to rescue an oracle held by a Roman emperor.', 'https://covers.openlibrary.org/b/id/11807743-L.jpg', true),
  ('toa-3', 'The Burning Maze', 'Rick Riordan', '8365534797', 2018, 'fantasy', null, 'Through burning mazes beneath California, Apollo faces grief and ancient trials.', 'https://covers.openlibrary.org/b/id/8174272-L.jpg', true),
  ('toa-4', 'The Tyrant''s Tomb', 'Rick Riordan', '8417773096', 2019, 'fantasy', null, 'At Camp Jupiter, Apollo and Meg confront two tyrannical emperors.', 'https://covers.openlibrary.org/b/id/8788784-L.jpg', true),
  ('toa-5', 'The Tower of Nero', 'Rick Riordan', '9573289652', 2020, 'fantasy', null, 'Apollo faces Python at Delphi in the final trial to reclaim his godhood.', 'https://covers.openlibrary.org/b/id/9945247-L.jpg', true),
  ('six-of-crows', 'Six of Crows', 'Leigh Bardugo', '6176907179', 2015, 'fantasy', 'mystery-thriller', 'Six outcasts in Ketterdam attempt an impossible heist at the impenetrable Ice Court.', 'https://covers.openlibrary.org/b/id/12667417-L.jpg', true),
  ('crooked-kingdom', 'Crooked Kingdom', 'Leigh Bardugo', '1780622309', 2016, 'fantasy', 'mystery-thriller', 'Kaz Brekker and his crew fight for survival and payback across Ketterdam''s streets.', 'https://covers.openlibrary.org/b/id/12667428-L.jpg', true),
  ('the-hobbit', 'The Hobbit', 'J.R.R. Tolkien', '0544120027', 1937, 'fantasy', null, 'Bilbo Baggins is swept out of Bag End by Gandalf and thirteen dwarves to reclaim Erebor.', 'https://covers.openlibrary.org/b/id/14627509-L.jpg', true),
  ('fellowship-of-the-ring', 'The Fellowship of the Ring', 'J.R.R. Tolkien', '0061917702', 1954, 'fantasy', null, 'Frodo Baggins sets out from the Shire with a fellowship to destroy the One Ring.', 'https://covers.openlibrary.org/b/id/14627060-L.jpg', true),
  ('mistborn', 'Mistborn: The Final Empire', 'Brandon Sanderson', '9783453523364', 2006, 'fantasy', null, 'In a world of ash and mist, street thief Vin joins a crew plotting to overthrow an immortal emperor.', 'https://covers.openlibrary.org/b/id/14658160-L.jpg', true),
  ('way-of-kings', 'The Way of Kings', 'Brandon Sanderson', '9786589132684', 2010, 'fantasy', null, 'Across the storm-ravaged world of Roshar, knights, scholars, and slaves converge on ancient oaths.', 'https://covers.openlibrary.org/b/id/14658316-L.jpg', true),
  ('hunger-games', 'The Hunger Games', 'Suzanne Collins', '9785271257940', 2008, 'science-fiction', 'romance', 'Katniss Everdeen volunteers in her sister''s place for the televised arena fight to the death.', 'https://covers.openlibrary.org/b/id/12646537-L.jpg', true),
  ('catching-fire', 'Catching Fire', 'Suzanne Collins', '9781407138336', 2009, 'science-fiction', 'romance', 'After defying the Capitol, Katniss and Peeta are thrust back into a Quarter Quell arena.', 'https://covers.openlibrary.org/b/id/12646539-L.jpg', true),
  ('mockingjay', 'Mockingjay', 'Suzanne Collins', '9351035980', 2010, 'science-fiction', null, 'Katniss becomes the reluctant symbol of the rebellion against the Capitol.', 'https://covers.openlibrary.org/b/id/12646459-L.jpg', true),
  ('iron-flame', 'Iron Flame', 'Rebecca Yarros', '034943705X', 2023, 'fantasy', 'romance', 'Violet Sorrengail''s second year at Basgiath tests every bond of loyalty, survival, and love.', 'https://covers.openlibrary.org/b/id/14405746-L.jpg', true),
  ('good-girls-guide', 'A Good Girl''s Guide to Murder', 'Holly Jackson', '9786254141515', 2019, 'mystery-thriller', null, 'High school senior Pippa Fitz-Amobi reopens a closed small-town murder case for her capstone project.', 'https://covers.openlibrary.org/b/id/13156188-L.jpg', true),
  ('housemaid', 'The Housemaid', 'Freida McFadden', '9781408728512', 2022, 'mystery-thriller', null, 'A live-in housekeeper uncovers unsettling secrets behind the Winchesters'' locked attic door.', 'https://covers.openlibrary.org/b/id/15105883-L.jpg', true),
  ('sherlock-holmes', 'The Adventures of Sherlock Holmes', 'Arthur Conan Doyle', '9781519344427', 1892, 'mystery-thriller', null, 'Twelve classic mysteries solved through sharp deduction by Sherlock Holmes and Dr. John Watson.', 'https://covers.openlibrary.org/b/id/6717853-L.jpg', true),
  ('enders-game', 'Ender''s Game', 'Orson Scott Card', '0312853238', 1985, 'science-fiction', null, 'Young Andrew Wiggin is recruited to Battle School to train humanity''s defense against an alien fleet.', 'https://covers.openlibrary.org/b/id/12996033-L.jpg', true),
  ('martian', 'The Martian', 'Andy Weir', '9786155514142', 2011, 'science-fiction', 'science', 'Stranded alone on Mars, botanist Mark Watney improvises science and humor to stay alive.', 'https://covers.openlibrary.org/b/id/11447888-L.jpg', true),
  ('foundation', 'Foundation', 'Isaac Asimov', '8496075443', 1951, 'science-fiction', null, 'Mathematician Hari Seldon establishes a sanctuary of knowledge to shorten a galactic dark age.', 'https://covers.openlibrary.org/b/id/14612610-L.jpg', true),
  ('little-women', 'Little Women', 'Louisa May Alcott', '9781977544711', 1848, 'literary-fiction', 'historical-fiction', 'The four March sisters come of age through ambition, heartbreak, and enduring family devotion.', 'https://covers.openlibrary.org/b/id/8775559-L.jpg', true),
  ('great-gatsby', 'The Great Gatsby', 'F. Scott Fitzgerald', '9781973486497', 1925, 'literary-fiction', null, 'Nick Carraway watches Jay Gatsby chase an unreachable past across 1920s Long Island.', 'https://covers.openlibrary.org/b/id/10590366-L.jpg', true),
  ('persuasion', 'Persuasion', 'Jane Austen', '1519061617', 1817, 'romance', 'literary-fiction', 'Eight years after breaking off their engagement, Anne Elliot and Captain Wentworth meet again.', 'https://covers.openlibrary.org/b/id/12824691-L.jpg', true),
  ('beach-read', 'Beach Read', 'Emily Henry', '9780241989524', 2020, 'romance', null, 'Two burnt-out writers swap genres for a summer on Lake Michigan while sparks fly next door.', 'https://covers.openlibrary.org/b/id/9426296-L.jpg', true)
on conflict (id) do update
  set title = excluded.title,
      author = excluded.author,
      isbn = excluded.isbn,
      publication_year = excluded.publication_year,
      genre_id = excluded.genre_id,
      secondary_genre_id = excluded.secondary_genre_id,
      description = excluded.description,
      cover_url = excluded.cover_url,
      published = excluded.published;

with pairs(book_id, tag_name) as (
  values
    ('hp-1', 'Young Adult'),
    ('hp-1', 'Boarding School Fantasy'),
    ('hp-1', 'Chosen One'),
    ('hp-1', 'Found Family'),
    ('hp-2', 'Young Adult'),
    ('hp-2', 'Boarding School Fantasy'),
    ('hp-2', 'Chosen One'),
    ('hp-3', 'Young Adult'),
    ('hp-3', 'Boarding School Fantasy'),
    ('hp-3', 'Time Travel'),
    ('hp-4', 'Young Adult'),
    ('hp-4', 'Boarding School Fantasy'),
    ('hp-4', 'Adventure'),
    ('hp-5', 'Young Adult'),
    ('hp-5', 'Boarding School Fantasy'),
    ('hp-5', 'Found Family'),
    ('hp-6', 'Young Adult'),
    ('hp-6', 'Boarding School Fantasy'),
    ('hp-6', 'Dark Fantasy'),
    ('hp-7', 'Young Adult'),
    ('hp-7', 'Quest'),
    ('hp-7', 'Chosen One'),
    ('hp-7', 'Found Family'),
    ('pjo-1', 'Greek Mythology'),
    ('pjo-1', 'Middle Grade'),
    ('pjo-1', 'Quest'),
    ('pjo-1', 'Found Family'),
    ('pjo-2', 'Greek Mythology'),
    ('pjo-2', 'Middle Grade'),
    ('pjo-2', 'Quest'),
    ('pjo-2', 'Adventure'),
    ('pjo-3', 'Greek Mythology'),
    ('pjo-3', 'Middle Grade'),
    ('pjo-3', 'Quest'),
    ('pjo-3', 'Found Family'),
    ('pjo-4', 'Greek Mythology'),
    ('pjo-4', 'Middle Grade'),
    ('pjo-4', 'Quest'),
    ('pjo-4', 'Adventure'),
    ('pjo-5', 'Greek Mythology'),
    ('pjo-5', 'Middle Grade'),
    ('pjo-5', 'Chosen One'),
    ('pjo-5', 'Found Family'),
    ('hoo-1', 'Greek Mythology'),
    ('hoo-1', 'Roman Mythology'),
    ('hoo-1', 'Young Adult'),
    ('hoo-1', 'Found Family'),
    ('hoo-2', 'Greek Mythology'),
    ('hoo-2', 'Roman Mythology'),
    ('hoo-2', 'Young Adult'),
    ('hoo-2', 'Quest'),
    ('hoo-3', 'Greek Mythology'),
    ('hoo-3', 'Roman Mythology'),
    ('hoo-3', 'Young Adult'),
    ('hoo-3', 'Found Family'),
    ('hoo-4', 'Greek Mythology'),
    ('hoo-4', 'Roman Mythology'),
    ('hoo-4', 'Young Adult'),
    ('hoo-4', 'Quest'),
    ('hoo-5', 'Greek Mythology'),
    ('hoo-5', 'Roman Mythology'),
    ('hoo-5', 'Young Adult'),
    ('hoo-5', 'Found Family'),
    ('kc-1', 'Egyptian Mythology'),
    ('kc-1', 'Middle Grade'),
    ('kc-1', 'Adventure'),
    ('kc-2', 'Egyptian Mythology'),
    ('kc-2', 'Middle Grade'),
    ('kc-2', 'Quest'),
    ('kc-3', 'Egyptian Mythology'),
    ('kc-3', 'Middle Grade'),
    ('kc-3', 'Adventure'),
    ('mc-1', 'Norse Mythology'),
    ('mc-1', 'Young Adult'),
    ('mc-1', 'Found Family'),
    ('mc-2', 'Norse Mythology'),
    ('mc-2', 'Young Adult'),
    ('mc-2', 'Quest'),
    ('mc-3', 'Norse Mythology'),
    ('mc-3', 'Young Adult'),
    ('mc-3', 'Found Family'),
    ('toa-1', 'Greek Mythology'),
    ('toa-1', 'Young Adult'),
    ('toa-1', 'Adventure'),
    ('toa-2', 'Greek Mythology'),
    ('toa-2', 'Young Adult'),
    ('toa-2', 'Quest'),
    ('toa-3', 'Greek Mythology'),
    ('toa-3', 'Young Adult'),
    ('toa-3', 'Adventure'),
    ('toa-4', 'Greek Mythology'),
    ('toa-4', 'Young Adult'),
    ('toa-4', 'Quest'),
    ('toa-5', 'Greek Mythology'),
    ('toa-5', 'Young Adult'),
    ('toa-5', 'Found Family'),
    ('six-of-crows', 'Heist'),
    ('six-of-crows', 'Found Family'),
    ('six-of-crows', 'Young Adult'),
    ('six-of-crows', 'Dark Fantasy'),
    ('crooked-kingdom', 'Heist'),
    ('crooked-kingdom', 'Found Family'),
    ('crooked-kingdom', 'Young Adult'),
    ('the-hobbit', 'High Fantasy'),
    ('the-hobbit', 'Quest'),
    ('the-hobbit', 'Classic'),
    ('fellowship-of-the-ring', 'High Fantasy'),
    ('fellowship-of-the-ring', 'Quest'),
    ('fellowship-of-the-ring', 'Classic'),
    ('fellowship-of-the-ring', 'Found Family'),
    ('mistborn', 'High Fantasy'),
    ('mistborn', 'Heist'),
    ('mistborn', 'Chosen One'),
    ('way-of-kings', 'High Fantasy'),
    ('way-of-kings', 'Quest'),
    ('way-of-kings', 'Found Family'),
    ('hunger-games', 'Dystopian'),
    ('hunger-games', 'Young Adult'),
    ('hunger-games', 'Chosen One'),
    ('catching-fire', 'Dystopian'),
    ('catching-fire', 'Young Adult'),
    ('mockingjay', 'Dystopian'),
    ('mockingjay', 'Young Adult'),
    ('iron-flame', 'Romantasy'),
    ('iron-flame', 'Enemies to Lovers'),
    ('iron-flame', 'High Fantasy'),
    ('good-girls-guide', 'Young Adult'),
    ('good-girls-guide', 'Whodunit'),
    ('good-girls-guide', 'Psychological Thriller'),
    ('housemaid', 'Psychological Thriller'),
    ('sherlock-holmes', 'Whodunit'),
    ('sherlock-holmes', 'Classic'),
    ('sherlock-holmes', 'Historical Mystery'),
    ('enders-game', 'Space Opera'),
    ('enders-game', 'Young Adult'),
    ('enders-game', 'Classic'),
    ('martian', 'Hard Sci-Fi'),
    ('martian', 'Adventure'),
    ('martian', 'Science'),
    ('foundation', 'Space Opera'),
    ('foundation', 'Classic'),
    ('little-women', 'Classic'),
    ('little-women', 'Found Family'),
    ('great-gatsby', 'Classic'),
    ('great-gatsby', 'Historical Fiction'),
    ('persuasion', 'Second Chance'),
    ('persuasion', 'Historical Romance'),
    ('persuasion', 'Classic'),
    ('beach-read', 'Enemies to Lovers'),
    ('beach-read', 'Contemporary Romance'),
    ('beach-read', 'Slow Burn')
)
insert into public.catalogue_book_tags (book_id, tag_id)
select p.book_id, t.id
from pairs p
join public.tags t on t.created_by is null and lower(t.name) = lower(p.tag_name)
on conflict do nothing;
-- >>> END 005_seed_series_and_subgenres.sql <<<

-- >>> BEGIN 006_seed_more_books_and_blurbs.sql <<<
-- ReadScape Migration 006: Additional 59 Books + 1-2 Line Blurbs (184 Total Books)
-- Safe to re-run (idempotent).

insert into public.tags (name, created_by)
select t.name, null
from (values
  ('AI & Computing'),
  ('Adventure'),
  ('Astrophysics'),
  ('Behavioral Economics'),
  ('Biography'),
  ('Business'),
  ('Chosen One'),
  ('Classic'),
  ('Contemporary Romance'),
  ('Cozy Fantasy'),
  ('Dark Fantasy'),
  ('Dystopian'),
  ('Enemies to Lovers'),
  ('Fantasy'),
  ('Fiction'),
  ('Found Family'),
  ('Gothic'),
  ('Greek Mythology'),
  ('Habit & Mindset'),
  ('Hard Sci-Fi'),
  ('High Fantasy'),
  ('Historical Fiction'),
  ('Historical Mystery'),
  ('Historical Romance'),
  ('History'),
  ('Leadership'),
  ('Magical Realism'),
  ('Memoir'),
  ('Mystery'),
  ('Mythology'),
  ('Nature'),
  ('Neuroscience'),
  ('Philosophy'),
  ('Productivity'),
  ('Psychological Thriller'),
  ('Psychology'),
  ('Quest'),
  ('Romantasy'),
  ('Science'),
  ('Second Chance'),
  ('Slow Burn'),
  ('Space Opera'),
  ('Startup Strategy'),
  ('Technology'),
  ('Time Travel'),
  ('Whodunit'),
  ('Young Adult')
) as t(name)
where not exists (
  select 1 from public.tags existing
  where existing.created_by is null and lower(existing.name) = lower(t.name)
);

insert into public.catalogue_books (id, title, author, isbn, publication_year, genre_id, secondary_genre_id, description, cover_url, published) values
  ('acomaf', 'A Court of Mist and Fury', 'Sarah J. Maas', '1635575583', 2016, 'fantasy', 'romance', 'Feyre struggles to survive the trauma of Under the Mountain as war looms across Prythian and an unexpected bond forms with the Night Court.', 'https://covers.openlibrary.org/b/id/14315081-L.jpg', true),
  ('acowar', 'A Court of Wings and Ruin', 'Sarah J. Maas', '3423762063', 2017, 'fantasy', 'romance', 'Feyre returns to the Spring Court as a spy to dismantle Tamlin''s alliances while uniting the High Lords against Hybern.', 'https://covers.openlibrary.org/b/id/8506724-L.jpg', true),
  ('throne-of-glass', 'Throne of Glass', 'Sarah J. Maas', '8420403679', 2012, 'fantasy', 'romance', 'Assassin Celaena Sardothien is pulled from the salt mines to compete for the King''s Champion title inside a glass castle.', 'https://covers.openlibrary.org/b/id/13312488-L.jpg', true),
  ('caraval', 'Caraval', 'Stephanie Garber', '9788419130136', 2017, 'fantasy', 'romance', 'Scarlett Dragna escapes her controlling father for a once-a-year magical game where nothing is quite what it seems.', 'https://covers.openlibrary.org/b/id/7990753-L.jpg', true),
  ('broken-heart', 'Once Upon a Broken Heart', 'Stephanie Garber', '9781250268396', 2021, 'fantasy', 'romance', 'Heartbroken Evangeline Fox makes a desperate bargain with the Prince of Hearts to stop a wedding—at a dangerous cost.', 'https://covers.openlibrary.org/b/id/11427092-L.jpg', true),
  ('priory-orange-tree', 'The Priory of the Orange Tree', 'Samantha Shannon', '9781408883464', 2018, 'fantasy', 'romance', 'Queens, dragon riders, and mages across divided realms must overcome ancient mistrust before a nameless terror wakes.', 'https://covers.openlibrary.org/b/id/8802446-L.jpg', true),
  ('wise-mans-fear', 'The Wise Man’s Fear', 'Patrick Rothfuss', '9781473223721', 2011, 'fantasy', null, 'Kvothe leaves the University to chase the wind across Vintas, Ademre, and the Fae realm as his legend deepens.', 'https://covers.openlibrary.org/b/id/8294024-L.jpg', true),
  ('well-of-ascension', 'The Well of Ascension', 'Brandon Sanderson', '1628510951', 2007, 'fantasy', null, 'Having overthrown the Lord Ruler, Vin and Elend must defend Luthadel from three rival armies and an unseen mistborn.', 'https://covers.openlibrary.org/b/id/14658341-L.jpg', true),
  ('hero-of-ages', 'The Hero of Ages', 'Brandon Sanderson', '0792776445', 2008, 'fantasy', null, 'As ash chokes the sky and earthquakes shake the Final Empire, Vin and Elend race to unlock the Lord Ruler''s final secret.', 'https://covers.openlibrary.org/b/id/14658094-L.jpg', true),
  ('words-of-radiance', 'Words of Radiance', 'Brandon Sanderson', '8374806486', 2012, 'fantasy', null, 'Kaladin protects the royal family on the Shattered Plains while Shallan seeks the lost city of Urithiru.', 'https://covers.openlibrary.org/b/id/14658334-L.jpg', true),
  ('cerulean-sea', 'The House in the Cerulean Sea', 'T. J. Klune', '9786070791451', 2019, 'fantasy', 'romance', 'A by-the-book caseworker inspects a secretive orphanage of magical youths and discovers an unexpected home.', 'https://covers.openlibrary.org/b/id/9312772-L.jpg', true),
  ('tress-emerald-sea', 'Tress of the Emerald Sea', 'Brandon Sanderson', '9781938570322', 2023, 'fantasy', 'romance', 'Gentle Tress leaves her quiet island to sail treacherous spore seas and rescue the friend she loves from a sorceress.', 'https://covers.openlibrary.org/b/id/13143232-L.jpg', true),
  ('goblin-emperor', 'The Goblin Emperor', 'Sarah Monette', '9788491644286', 2014, 'fantasy', null, 'Maia, the overlooked half-goblin fourth son, inherits the Elflands throne overnight after an airship tragedy.', 'https://covers.openlibrary.org/b/id/9319294-L.jpg', true),
  ('sword-of-kaigen', 'The Sword of Kaigen', 'M. L. Wang', '9781720193869', 2019, 'fantasy', null, 'On a windswept peninsula, a mother and son grapple with legacy, honor, and devastating elemental swordcraft.', 'https://covers.openlibrary.org/b/id/10447029-L.jpg', true),
  ('ariadne', 'Ariadne', 'Jennifer Saint', '125077358X', 2021, 'fantasy', 'historical-fiction', 'Ariadne of Crete risks everything to help Theseus slay the Minotaur, only to face the cost of the gods'' cruelty.', 'https://covers.openlibrary.org/b/id/10917841-L.jpg', true),
  ('evelyn-hugo', 'The Seven Husbands of Evelyn Hugo', 'Taylor Jenkins Reid', '9788652145218', 2017, 'romance', 'historical-fiction', 'Reclusive Hollywood icon Evelyn Hugo finally tells a young reporter the truth behind her glamorous, scandalous seven marriages.', 'https://covers.openlibrary.org/b/id/8354226-L.jpg', true),
  ('red-white-royal-blue', 'Red, White & Royal Blue', 'Casey McQuiston', '9781250316776', 2019, 'romance', null, 'The US First Son and a British prince turn a PR disaster into a secret romance that could upend two nations.', 'https://covers.openlibrary.org/b/id/9171544-L.jpg', true),
  ('spanish-love-deception', 'The Spanish Love Deception', 'Elena Armas', '1797141341', 2021, 'romance', null, 'Catalina needs a wedding date to Spain fast—and her infuriatingly handsome office rival volunteers.', 'https://covers.openlibrary.org/b/id/14425253-L.jpg', true),
  ('kiss-quotient', 'The Kiss Quotient', 'Helen Hoang', '8328712040', 2018, 'romance', null, 'Econometrician Stella hires escort Michael to teach her intimacy, only for their practical arrangement to turn deeply real.', 'https://covers.openlibrary.org/b/id/14635918-L.jpg', true),
  ('people-we-meet', 'People We Meet On Vacation', 'Emily Henry', '9788367247085', 2021, 'romance', null, 'Estranged best friends Poppy and Alex take one last summer trip to repair what broke between them two years ago.', 'https://covers.openlibrary.org/b/id/10476782-L.jpg', true),
  ('emma', 'Emma', 'Jane Austen', '9798447494308', 1815, 'romance', 'literary-fiction', 'Clever, wealthy Emma Woodhouse delights in matchmaking for everyone in Highbury while overlooking her own heart.', 'https://covers.openlibrary.org/b/id/9278312-L.jpg', true),
  ('jane-eyre', 'Jane Eyre', 'Charlotte Brontë', '9780396082590', 1847, 'romance', 'literary-fiction', 'Orphaned Jane Eyre becomes governess at Thornfield Hall, where fiercely independent love collides with a dark secret.', 'https://covers.openlibrary.org/b/id/8235363-L.jpg', true),
  ('wuthering-heights', 'Wuthering Heights', 'Emily Brontë', '2930718552', 1847, 'romance', 'literary-fiction', 'A haunting tale of obsessive love and generational vengeance across the desolate Yorkshire moors.', 'https://covers.openlibrary.org/b/id/12818862-L.jpg', true),
  ('divergent', 'Divergent', 'Veronica Roth', '0062352172', 2010, 'science-fiction', 'romance', 'In a faction-divided Chicago, Beatrice Prior learns she is Divergent and chooses the daring Dauntless initiation.', 'https://covers.openlibrary.org/b/id/13274634-L.jpg', true),
  ('maze-runner', 'The Maze Runner', 'James Dashner', '9780385385206', 2009, 'science-fiction', null, 'Thomas awakens in a grassy Glade with no memory, surrounded by boys trying to map a shifting lethal maze.', 'https://covers.openlibrary.org/b/id/10464801-L.jpg', true),
  ('dark-matter', 'Dark Matter', 'Blake Crouch', '9781447297574', 2016, 'science-fiction', 'mystery-thriller', 'Physicist Jason Dessen is abducted and wakes up in a parallel world where his life took an entirely different path.', 'https://covers.openlibrary.org/b/id/7436634-L.jpg', true),
  ('recursion', 'Recursion', 'Blake Crouch', '9781524759797', 2019, 'science-fiction', 'mystery-thriller', 'A detective and a neuroscientist race to stop a mysterious technology that lets people rewrite their memories and timelines.', 'https://covers.openlibrary.org/b/id/8748478-L.jpg', true),
  ('children-of-time', 'Children of Time', 'Adrian Tchaikovsky', '1035076195', 2015, 'science-fiction', 'science', 'The last remnants of humanity encounter an ancient terraformed world where spiders have evolved into a civilization.', 'https://covers.openlibrary.org/b/id/8264706-L.jpg', true),
  ('three-body-problem', 'The Three-Body Problem', 'Cixin Liu', '9897837019', 2008, 'science-fiction', 'science', 'A secret military signal in Cold War China draws an alien civilization on the brink of collapse toward Earth.', 'https://covers.openlibrary.org/b/id/9157544-L.jpg', true),
  ('psalm-wild-built', 'A Psalm for the Wild-Built', 'Becky Chambers', '1250236215', 2021, 'science-fiction', 'philosophy', 'A wandering tea monk and a curious wild robot cross a quiet wilderness to ask what humans truly need.', 'https://covers.openlibrary.org/b/id/10476616-L.jpg', true),
  ('fahrenheit-451', 'Fahrenheit 451', 'Ray Bradbury', '2070415732', 1953, 'science-fiction', null, 'Fireman Guy Montag burns forbidden books for a living until a curious neighbor sparks him to read what he destroys.', 'https://covers.openlibrary.org/b/id/12993656-L.jpg', true),
  ('brave-new-world', 'Brave New World', 'Aldous Huxley', '996346775X', 1932, 'science-fiction', null, 'In a future of engineered happiness and strict castes, Bernard Marx and John the Savage question what freedom costs.', 'https://covers.openlibrary.org/b/id/8231823-L.jpg', true),
  ('orient-express', 'Murder on the Orient Express', 'Agatha Christie', '9780563406907', 1933, 'mystery-thriller', null, 'Snowbound aboard the luxury Orient Express, Hercule Poirot must identify a killer among twelve guarded passengers.', 'https://covers.openlibrary.org/b/id/11100465-L.jpg', true),
  ('roger-ackroyd', 'The Murder of Roger Ackroyd', 'Agatha Christie', '9780061178559', 1926, 'mystery-thriller', null, 'When a wealthy widower is murdered in King''s Abbot, retired detective Hercule Poirot uncovers a shocking confession.', 'https://covers.openlibrary.org/b/id/13151356-L.jpg', true),
  ('sharp-objects', 'Sharp Objects', 'Gillian Flynn', '9780307351487', 2006, 'mystery-thriller', 'psychology', 'Reporter Camille Preaker returns to her Missouri hometown to cover two murders while confronting her family''s scars.', 'https://covers.openlibrary.org/b/id/167973-L.jpg', true),
  ('girl-on-the-train', 'The Girl on the Train', 'Paula Hawkins', '9869170900', 2014, 'mystery-thriller', null, 'Rachel watches the same couple from her commuter train every day—until the woman vanishes and Rachel wakes up bruised.', 'https://covers.openlibrary.org/b/id/7350360-L.jpg', true),
  ('da-vinci-code', 'The Da Vinci Code', 'Dan Brown', '4047914746', 2003, 'mystery-thriller', 'history', 'Symbologist Robert Langdon follows a trail of Renaissance art clues after a curator''s murder in the Louvre.', 'https://covers.openlibrary.org/b/id/9255229-L.jpg', true),
  ('verity', 'Verity', 'Colleen Hoover', '9786559815043', 2018, 'mystery-thriller', 'romance', 'Struggling writer Lowen Ashleigh stays at the Crawford estate to finish a bestseller and discovers a chilling hidden manuscript.', 'https://covers.openlibrary.org/b/id/8747160-L.jpg', true),
  ('shadow-of-the-wind', 'The Shadow of the Wind', 'Carlos Ruiz Zafón', '9781429521048', 2001, 'historical-fiction', 'mystery-thriller', 'In 1945 Barcelona, young Daniel chooses a forgotten novel from the Cemetery of Forgotten Books and triggers a mystery.', 'https://covers.openlibrary.org/b/id/10107644-L.jpg', true),
  ('kite-runner', 'The Kite Runner', 'Khaled Hosseini', '8499308635', 2003, 'historical-fiction', 'literary-fiction', 'Amir recalls his childhood friendship with Hassan in Kabul and returns decades later to seek redemption.', 'https://covers.openlibrary.org/b/id/14846827-L.jpg', true),
  ('thousand-splendid-suns', 'A Thousand Splendid Suns', 'Khaled Hosseini', '9780747582793', 2007, 'historical-fiction', 'literary-fiction', 'Two Afghan women from different generations forge an unbreakable bond amid decades of upheaval in Kabul.', 'https://covers.openlibrary.org/b/id/8579790-L.jpg', true),
  ('midnight-library', 'The Midnight Library', 'Matt Haig', '9781786892706', 2020, 'literary-fiction', 'philosophy', 'Between life and death, Nora Seed visits a library where every book lets her live a different version of her life.', 'https://covers.openlibrary.org/b/id/10313767-L.jpg', true),
  ('tomorrow-and-tomorrow', 'Tomorrow, and Tomorrow, and Tomorrow', 'Gabrielle Zevin', '9781784744649', 2022, 'literary-fiction', 'technology', 'Two friends reunite in college to build acclaimed video games across thirty years of ambition, love, and creative rivalry.', 'https://covers.openlibrary.org/b/id/12859975-L.jpg', true),
  ('man-called-ove', 'A Man Called Ove', 'Fredrik Backman', '8129300206', 2012, 'literary-fiction', null, 'Grumpy, rule-bound widower Ove has his solitary routine upended by boisterous new neighbors and a stray cat.', 'https://covers.openlibrary.org/b/id/7437001-L.jpg', true),
  ('to-kill-a-mockingbird', 'To Kill a Mockingbird', 'Harper Lee', '9789755706849', 1960, 'literary-fiction', 'historical-fiction', 'Young Scout Finch watches her father Atticus defend an innocent Black man in Depression-era Alabama.', 'https://covers.openlibrary.org/b/id/14351077-L.jpg', true),
  ('crime-and-punishment', 'Crime and Punishment', 'Fyodor Dostoevsky', '0486114856', 1866, 'literary-fiction', 'philosophy', 'Impoverished student Raskolnikov commits a calculated murder in St. Petersburg and unravels under guilt and conscience.', 'https://covers.openlibrary.org/b/id/9411873-L.jpg', true),
  ('crying-in-h-mart', 'Crying in H Mart', 'Michelle Zauner', '1984898957', 2020, 'biography-memoir', null, 'Musician Michelle Zauner reflects on grief, identity, and keeping her late Korean mother alive through shared meals.', 'https://covers.openlibrary.org/b/id/10462708-L.jpg', true),
  ('wright-brothers', 'The Wright Brothers', 'David McCullough', '1471150372', 2015, 'biography-memoir', 'history', 'A gripping biography of Wilbur and Orville Wright''s relentless curiosity and ingenuity on the road to Kitty Hawk.', 'https://covers.openlibrary.org/b/id/7317364-L.jpg', true),
  ('shoe-dog', 'Shoe Dog', 'Phil Knight', '9781471170126', 2014, 'biography-memoir', 'business', 'Nike co-founder Phil Knight recounts the chaotic, near-bankrupt early years of building a global running shoe company.', 'https://covers.openlibrary.org/b/id/8858487-L.jpg', true),
  ('psychology-of-money', 'The Psychology of Money', 'Morgan Housel', '0857199099', 2020, 'business', 'psychology', 'Nineteen short stories exploring how greed, ego, luck, and patience shape our real-world financial decisions.', 'https://covers.openlibrary.org/b/id/10389354-L.jpg', true),
  ('influence', 'Influence', 'Robert B. Cialdini', '1624608124', 1983, 'psychology', 'business', 'Social psychologist Robert Cialdini breaks down the six universal principles that move people to say yes.', 'https://covers.openlibrary.org/b/id/431011-L.jpg', true),
  ('quiet', 'Quiet', 'Susan Cain', '9780670916764', 2012, 'psychology', 'self-development', 'Susan Cain explores how introverts think, work, and lead in a culture built around extroversion.', 'https://covers.openlibrary.org/b/id/7079753-L.jpg', true),
  ('grit', 'Grit', 'Angela Duckworth', '1785040189', 2016, 'self-development', 'psychology', 'Psychologist Angela Duckworth reveals why passion and sustained perseverance outpace raw talent over the long run.', 'https://covers.openlibrary.org/b/id/7438753-L.jpg', true),
  ('pragmatic-programmer', 'The Pragmatic Programmer', 'Andrew Hunt', '9785342616224', 1999, 'technology', null, 'Timeless habits, architectural instincts, and practical craft for software engineers building resilient systems.', 'https://covers.openlibrary.org/b/id/10143650-L.jpg', true),
  ('algorithms-to-live-by', 'Algorithms to Live By', 'Brian Christian', '1480560391', 2016, 'technology', 'psychology', 'How classic computer science rules for caching, scheduling, and stopping illuminate everyday human decisions.', 'https://covers.openlibrary.org/b/id/8042539-L.jpg', true),
  ('why-we-sleep', 'Why We Sleep', 'Matthew P. Walker', '1713584832', 2017, 'science', 'psychology', 'Neuroscientist Matthew Walker examines how sleep restores memory, emotion, immunity, and creative insight.', 'https://covers.openlibrary.org/b/id/8814155-L.jpg', true),
  ('astrophysics-hurry', 'Astrophysics for People in a Hurry', 'Neil deGrasse Tyson', '8449333938', 2017, 'science', null, 'Neil deGrasse Tyson distills black holes, dark matter, and cosmic origins into brisk, lucid chapters.', 'https://covers.openlibrary.org/b/id/7984709-L.jpg', true),
  ('entangled-life', 'Entangled Life', 'Merlin Sheldrake', '9781847927736', 2020, 'science', null, 'Biologist Merlin Sheldrake reveals the hidden underground networks of fungi that quietly sustain ecosystems.', 'https://covers.openlibrary.org/b/id/10152882-L.jpg', true),
  ('art-of-war', 'The Art of War', 'Sun Tzu', '1533142467', -500, 'philosophy', 'leadership', 'Sun Tzu''s concise ancient treatise on strategy, adaptability, timing, and winning conflict without needless waste.', 'https://covers.openlibrary.org/b/id/4849549-L.jpg', true)
on conflict (id) do update
  set title = excluded.title,
      author = excluded.author,
      isbn = excluded.isbn,
      publication_year = excluded.publication_year,
      genre_id = excluded.genre_id,
      secondary_genre_id = excluded.secondary_genre_id,
      description = excluded.description,
      cover_url = excluded.cover_url,
      published = excluded.published;

with pairs(book_id, tag_name) as (
  values
    ('acomaf', 'Romantasy'),
    ('acomaf', 'Enemies to Lovers'),
    ('acomaf', 'High Fantasy'),
    ('acomaf', 'Slow Burn'),
    ('acowar', 'Romantasy'),
    ('acowar', 'High Fantasy'),
    ('acowar', 'Found Family'),
    ('throne-of-glass', 'Romantasy'),
    ('throne-of-glass', 'High Fantasy'),
    ('throne-of-glass', 'Young Adult'),
    ('caraval', 'Romantasy'),
    ('caraval', 'Young Adult'),
    ('caraval', 'Mystery'),
    ('broken-heart', 'Romantasy'),
    ('broken-heart', 'Slow Burn'),
    ('broken-heart', 'Young Adult'),
    ('priory-orange-tree', 'High Fantasy'),
    ('priory-orange-tree', 'Slow Burn'),
    ('priory-orange-tree', 'Mythology'),
    ('wise-mans-fear', 'High Fantasy'),
    ('wise-mans-fear', 'Adventure'),
    ('wise-mans-fear', 'Fantasy'),
    ('well-of-ascension', 'High Fantasy'),
    ('well-of-ascension', 'Fantasy'),
    ('well-of-ascension', 'Quest'),
    ('hero-of-ages', 'High Fantasy'),
    ('hero-of-ages', 'Fantasy'),
    ('hero-of-ages', 'Chosen One'),
    ('words-of-radiance', 'High Fantasy'),
    ('words-of-radiance', 'Fantasy'),
    ('words-of-radiance', 'Found Family'),
    ('cerulean-sea', 'Cozy Fantasy'),
    ('cerulean-sea', 'Found Family'),
    ('cerulean-sea', 'Slow Burn'),
    ('tress-emerald-sea', 'Cozy Fantasy'),
    ('tress-emerald-sea', 'Adventure'),
    ('tress-emerald-sea', 'Romantasy'),
    ('goblin-emperor', 'Cozy Fantasy'),
    ('goblin-emperor', 'High Fantasy'),
    ('sword-of-kaigen', 'High Fantasy'),
    ('sword-of-kaigen', 'Dark Fantasy'),
    ('ariadne', 'Mythology'),
    ('ariadne', 'Greek Mythology'),
    ('ariadne', 'Fiction'),
    ('evelyn-hugo', 'Historical Romance'),
    ('evelyn-hugo', 'Slow Burn'),
    ('evelyn-hugo', 'Fiction'),
    ('red-white-royal-blue', 'Enemies to Lovers'),
    ('red-white-royal-blue', 'Contemporary Romance'),
    ('spanish-love-deception', 'Enemies to Lovers'),
    ('spanish-love-deception', 'Contemporary Romance'),
    ('spanish-love-deception', 'Slow Burn'),
    ('kiss-quotient', 'Contemporary Romance'),
    ('kiss-quotient', 'Slow Burn'),
    ('people-we-meet', 'Second Chance'),
    ('people-we-meet', 'Slow Burn'),
    ('people-we-meet', 'Contemporary Romance'),
    ('emma', 'Classic'),
    ('emma', 'Historical Romance'),
    ('jane-eyre', 'Gothic'),
    ('jane-eyre', 'Classic'),
    ('jane-eyre', 'Historical Romance'),
    ('wuthering-heights', 'Gothic'),
    ('wuthering-heights', 'Classic'),
    ('divergent', 'Dystopian'),
    ('divergent', 'Young Adult'),
    ('divergent', 'Chosen One'),
    ('maze-runner', 'Dystopian'),
    ('maze-runner', 'Young Adult'),
    ('maze-runner', 'Adventure'),
    ('dark-matter', 'Hard Sci-Fi'),
    ('dark-matter', 'Psychological Thriller'),
    ('recursion', 'Time Travel'),
    ('recursion', 'Psychological Thriller'),
    ('children-of-time', 'Space Opera'),
    ('children-of-time', 'Hard Sci-Fi'),
    ('children-of-time', 'Science'),
    ('three-body-problem', 'Hard Sci-Fi'),
    ('three-body-problem', 'Science'),
    ('psalm-wild-built', 'Cozy Fantasy'),
    ('psalm-wild-built', 'Philosophy'),
    ('fahrenheit-451', 'Dystopian'),
    ('fahrenheit-451', 'Classic'),
    ('brave-new-world', 'Dystopian'),
    ('brave-new-world', 'Classic'),
    ('orient-express', 'Whodunit'),
    ('orient-express', 'Classic'),
    ('orient-express', 'Historical Mystery'),
    ('roger-ackroyd', 'Whodunit'),
    ('roger-ackroyd', 'Classic'),
    ('sharp-objects', 'Psychological Thriller'),
    ('sharp-objects', 'Psychology'),
    ('girl-on-the-train', 'Psychological Thriller'),
    ('da-vinci-code', 'Whodunit'),
    ('da-vinci-code', 'Adventure'),
    ('da-vinci-code', 'History'),
    ('verity', 'Psychological Thriller'),
    ('verity', 'Gothic'),
    ('shadow-of-the-wind', 'Historical Mystery'),
    ('shadow-of-the-wind', 'Gothic'),
    ('shadow-of-the-wind', 'Fiction'),
    ('kite-runner', 'History'),
    ('kite-runner', 'Fiction'),
    ('thousand-splendid-suns', 'History'),
    ('thousand-splendid-suns', 'Fiction'),
    ('midnight-library', 'Philosophy'),
    ('midnight-library', 'Magical Realism'),
    ('tomorrow-and-tomorrow', 'Fiction'),
    ('tomorrow-and-tomorrow', 'Found Family'),
    ('tomorrow-and-tomorrow', 'Technology'),
    ('man-called-ove', 'Fiction'),
    ('man-called-ove', 'Found Family'),
    ('to-kill-a-mockingbird', 'Classic'),
    ('to-kill-a-mockingbird', 'Historical Fiction'),
    ('crime-and-punishment', 'Classic'),
    ('crime-and-punishment', 'Philosophy'),
    ('crime-and-punishment', 'Psychology'),
    ('crying-in-h-mart', 'Memoir'),
    ('crying-in-h-mart', 'Biography'),
    ('wright-brothers', 'Biography'),
    ('wright-brothers', 'History'),
    ('wright-brothers', 'Technology'),
    ('shoe-dog', 'Memoir'),
    ('shoe-dog', 'Business'),
    ('shoe-dog', 'Startup Strategy'),
    ('psychology-of-money', 'Behavioral Economics'),
    ('psychology-of-money', 'Business'),
    ('psychology-of-money', 'Psychology'),
    ('influence', 'Behavioral Economics'),
    ('influence', 'Psychology'),
    ('quiet', 'Psychology'),
    ('quiet', 'Habit & Mindset'),
    ('grit', 'Habit & Mindset'),
    ('grit', 'Psychology'),
    ('pragmatic-programmer', 'Technology'),
    ('pragmatic-programmer', 'Productivity'),
    ('algorithms-to-live-by', 'AI & Computing'),
    ('algorithms-to-live-by', 'Psychology'),
    ('algorithms-to-live-by', 'Technology'),
    ('why-we-sleep', 'Neuroscience'),
    ('why-we-sleep', 'Science'),
    ('why-we-sleep', 'Psychology'),
    ('astrophysics-hurry', 'Astrophysics'),
    ('astrophysics-hurry', 'Science'),
    ('entangled-life', 'Nature'),
    ('entangled-life', 'Science'),
    ('art-of-war', 'Classic'),
    ('art-of-war', 'Philosophy'),
    ('art-of-war', 'Leadership')
)
insert into public.catalogue_book_tags (book_id, tag_id)
select p.book_id, t.id
from pairs p
join public.tags t on t.created_by is null and lower(t.name) = lower(p.tag_name)
on conflict do nothing;
-- >>> END 006_seed_more_books_and_blurbs.sql <<<

-- >>> BEGIN 007_seed_250_books.sql <<<
-- ReadScape Migration 007: Additional 70 Books + 1-2 Line Blurbs (254 Total Books)
-- Safe to re-run (idempotent).

insert into public.tags (name, created_by)
select t.name, null
from (values
  ('AI & Computing'),
  ('Adventure'),
  ('Ancient History'),
  ('Behavioral Economics'),
  ('Biography'),
  ('Chosen One'),
  ('Classic'),
  ('Contemporary Romance'),
  ('Cozy Fantasy'),
  ('Cyberpunk'),
  ('Dark Academia'),
  ('Dark Fantasy'),
  ('Dystopian'),
  ('Enemies to Lovers'),
  ('Fantasy'),
  ('Fiction'),
  ('Found Family'),
  ('Gothic'),
  ('Greek Mythology'),
  ('Habit & Mindset'),
  ('Hard Sci-Fi'),
  ('High Fantasy'),
  ('Historical Fiction'),
  ('Historical Mystery'),
  ('Historical Romance'),
  ('History'),
  ('Leadership'),
  ('Magical Realism'),
  ('Memoir'),
  ('Middle Grade'),
  ('Mystery'),
  ('Mythology'),
  ('Philosophy'),
  ('Productivity'),
  ('Psychological Thriller'),
  ('Psychology'),
  ('Quest'),
  ('Romantasy'),
  ('Science'),
  ('Second Chance'),
  ('Slow Burn'),
  ('Space Opera'),
  ('Technology'),
  ('Time Travel'),
  ('Whodunit'),
  ('World War II'),
  ('Young Adult')
) as t(name)
where not exists (
  select 1 from public.tags existing
  where existing.created_by is null and lower(existing.name) = lower(t.name)
);

insert into public.catalogue_books (id, title, author, isbn, publication_year, genre_id, secondary_genre_id, description, cover_url, published) values
  ('acosf', 'A Court of Silver Flames', 'Sarah J. Maas', '1526620642', 2021, 'fantasy', 'romance', 'Nesta Archeron battles inner torment and a deadly Valkyrie trial alongside Cassian as an ancient trove threatens Prythian.', 'https://covers.openlibrary.org/b/id/10643508-L.jpg', true),
  ('crown-of-midnight', 'Crown of Midnight', 'Sarah J. Maas', '1619630621', 2013, 'fantasy', 'romance', 'Serving as the King''s Assassin in secret, Celaena must decide where her loyalties lie while dark magic stirs beneath the glass castle.', 'https://covers.openlibrary.org/b/id/14348029-L.jpg', true),
  ('heir-of-fire', 'Heir of Fire', 'Sarah J. Maas', '9786050946864', 2014, 'fantasy', 'romance', 'Exiled to Wendlyn, Celaena trains with an unforgiving Fae warrior to unlock her fiery heritage before Valg forces overrun Erilea.', 'https://covers.openlibrary.org/b/id/9318480-L.jpg', true),
  ('wicked-king', 'The Wicked King', 'Holly Black', '9789022591611', 2019, 'fantasy', 'romance', 'Jude rules Elfhame through Cardan from the shadows while dodging treachery across a court that never forgives mortal weakness.', 'https://covers.openlibrary.org/b/id/8361788-L.jpg', true),
  ('queen-of-nothing', 'The Queen of Nothing', 'Holly Black', '9781549150180', 2019, 'fantasy', 'romance', 'Banished to the mortal world, Jude risks a fatal return to Faerie when a dark curse splits the High King''s crown.', 'https://covers.openlibrary.org/b/id/9146990-L.jpg', true),
  ('ruthless-vows', 'Ruthless Vows', 'Rebecca Ross', '0008588236', 2023, 'fantasy', 'romance', 'Separated across rival divine armies, Iris and Roman fight through war-torn trenches to reunite and stop Dacre''s reign.', 'https://covers.openlibrary.org/b/id/14572083-L.jpg', true),
  ('two-towers', 'The Two Towers', 'J.R.R. Tolkien', '9786070792397', 1954, 'fantasy', null, 'With the Fellowship shattered, Frodo and Sam press toward Mordor with Gollum while Aragorn, Legolas, and Gimli rally Rohan.', 'https://covers.openlibrary.org/b/id/14627564-L.jpg', true),
  ('return-of-the-king', 'The Return of the King', 'J.R.R. Tolkien', '0007522924', 1955, 'fantasy', null, 'As Sauron''s armies besiege Minas Tirith, Aragorn claims his crown and Frodo climbs Mount Doom to destroy the One Ring.', 'https://covers.openlibrary.org/b/id/14627062-L.jpg', true),
  ('oathbringer', 'Oathbringer', 'Brandon Sanderson', '057509334X', 2017, 'fantasy', null, 'Dalinar Kholin confronts fractured memories of his brutal past as ancient Voidbringers awaken across Roshar.', 'https://covers.openlibrary.org/b/id/14658111-L.jpg', true),
  ('game-of-thrones', 'A Game of Thrones', 'George R. R. Martin', '2756408522', 1996, 'fantasy', null, 'Noble houses scheme for the Iron Throne in Westeros while winter gathers and banished Targaryens plot across the sea.', 'https://covers.openlibrary.org/b/id/9269962-L.jpg', true),
  ('clash-of-kings', 'A Clash of Kings', 'George R. R. Martin', '9781644735817', 1998, 'fantasy', null, 'Five rival kings tear the Seven Kingdoms apart in civil war while Jon Snow ventures beyond the Wall into rising dread.', 'https://covers.openlibrary.org/b/id/8231751-L.jpg', true),
  ('storm-of-swords', 'A Storm of Swords', 'George R. R. Martin', '9783764531591', 2000, 'fantasy', null, 'Betrayal at royal weddings, red magic, and battles at the Wall shatter alliances across Westeros.', 'https://covers.openlibrary.org/b/id/15124196-L.jpg', true),
  ('eragon', 'Eragon', 'Christopher Paolini', '9783442370108', 2000, 'fantasy', null, 'Farm boy Eragon finds a sapphire stone in the mountains that hatches a dragon and pulls him into rebellion against King Galbatorix.', 'https://covers.openlibrary.org/b/id/13921600-L.jpg', true),
  ('golden-compass', 'The Golden Compass', 'Philip Pullman', '9788422690221', 1995, 'fantasy', null, 'Lyra Belacqua journeys to the frozen North with her daemon Pantalaimon to rescue kidnapped children and uncover the secret of Dust.', 'https://covers.openlibrary.org/b/id/8747028-L.jpg', true),
  ('stardust', 'Stardust', 'Neil Gaiman', '1401287840', 1997, 'fantasy', 'romance', 'Young Tristran Thorn crosses a stone wall into Faerie to retrieve a fallen star—and finds far more danger and magic than he bargained for.', 'https://covers.openlibrary.org/b/id/8216379-L.jpg', true),
  ('good-omens', 'Good Omens', 'Terry Pratchett', '9783492285056', 1990, 'fantasy', null, 'An obsessive angel and a laid-back demon team up to misplace the Antichrist and keep Earth''s apocalypse from ruining their weekend.', 'https://covers.openlibrary.org/b/id/10482258-L.jpg', true),
  ('american-gods', 'American Gods', 'Neil Gaiman', '9780755322817', 2001, 'fantasy', null, 'Fresh out of prison, Shadow Moon becomes bodyguard to the mysterious Mr. Wednesday in a brewing war between old myths and new gods.', 'https://covers.openlibrary.org/b/id/8494659-L.jpg', true),
  ('night-circus', 'The Night Circus', 'Erin Morgenstern', '9788466414579', 2011, 'fantasy', 'romance', 'Behind black-and-white tents that open only at dusk, two young illusionists duel unknowingly in a competition bound by love and fate.', 'https://covers.openlibrary.org/b/id/8773134-L.jpg', true),
  ('daughter-moon-goddess', 'Daughter of the Moon Goddess', 'Sue Lynn Tan', '9780008479312', 2022, 'fantasy', 'romance', 'Xingyin flees the Moon in secret and disguises herself in the Celestial Kingdom to win freedom for her imprisoned mother.', 'https://covers.openlibrary.org/b/id/12547572-L.jpg', true),
  ('belladonna', 'Belladonna', 'Adalyn Grace', '9780316153621', 2022, 'fantasy', 'romance', 'Orphaned Signa enters gothic Thorn Grove to uncover a poisoning—with only Death himself helping her see the killer''s trail.', 'https://covers.openlibrary.org/b/id/12905843-L.jpg', true),
  ('it-ends-with-us', 'It Ends With Us', 'Colleen Hoover', '8408258362', 2012, 'romance', null, 'Lily Bloom builds a life in Boston and falls for neurosurgeon Ryle, until echoes of her past force a heart-wrenching choice.', 'https://covers.openlibrary.org/b/id/10473609-L.jpg', true),
  ('duke-and-i', 'The Duke and I', 'Julia Quinn', '0061155578', 2000, 'romance', 'historical-fiction', 'Daphne Bridgerton and the reluctant Duke of Hastings stage a fake courtship for Regency society—only for real feelings to complicate the pact.', 'https://covers.openlibrary.org/b/id/6492549-L.jpg', true),
  ('romancing-mr-bridgerton', 'Romancing Mister Bridgerton', 'Julia Quinn', '0060753056', 2002, 'romance', 'historical-fiction', 'Penelope Featherington has quietly loved Colin Bridgerton for years, until his return to London turns longtime friendship into romance.', 'https://covers.openlibrary.org/b/id/237493-L.jpg', true),
  ('love-theoretically', 'Love Theoretically', 'Ali Hazelwood', '9780593641293', 2023, 'romance', null, 'People-pleasing physicist Elsie fakes dates to pay the bills—until cold, brilliant experimentalist Jack Smith blocks her dream job.', 'https://covers.openlibrary.org/b/id/13264824-L.jpg', true),
  ('things-we-never-got-over', 'Things We Never Got Over', 'Lucy Score', '1399713744', 2022, 'romance', null, 'Stranded in small-town Knockemout by her twin sister, Naomi clashes with gruff barber Knox while cleaning up everyone else''s chaos.', 'https://covers.openlibrary.org/b/id/14418599-L.jpg', true),
  ('twisted-love', 'Twisted Love', 'Ana Huang', '9781728274867', 2021, 'romance', null, 'Cold, calculating billionaire Alex Volkov agrees to watch over his best friend''s sister Ava, unleashing secrets neither planned to confront.', 'https://covers.openlibrary.org/b/id/12940491-L.jpg', true),
  ('chloe-brown', 'Get a Life, Chloe Brown', 'Talia Hibbert', '0062941208', 2019, 'romance', null, 'After a near-death wake-up call, chronically ill Chloe Brown recruits artist Redford Morgan to help her check off a rebellious bucket list.', 'https://covers.openlibrary.org/b/id/9089816-L.jpg', true),
  ('sense-and-sensibility', 'Sense and Sensibility', 'Jane Austen', '8417477446', 1811, 'romance', 'literary-fiction', 'After losing their fortune, sisters Elinor and Marianne Dashwood navigate heartbreak, fortune hunters, and quiet devotion in Regency England.', 'https://covers.openlibrary.org/b/id/9278292-L.jpg', true),
  ('normal-people', 'Normal People', 'Sally Rooney', '0571334652', 2018, 'romance', 'literary-fiction', 'Connell and Marianne orbit each other from an Irish school town to Trinity College, drawn together and pulled apart by class and vulnerability.', 'https://covers.openlibrary.org/b/id/8794265-L.jpg', true),
  ('dune-messiah', 'Dune Messiah', 'Frank Herbert', '5237041485', 1969, 'science-fiction', null, 'Twelve years into his imperial reign, Paul Atreides faces conspiracies from guilds, Bene Gesserit, and the bloody jihad launched in his name.', 'https://covers.openlibrary.org/b/id/980253-L.jpg', true),
  ('hitchhikers-guide', 'The Hitchhiker''s Guide to the Galaxy', 'Douglas Adams', '2070437434', 1979, 'science-fiction', null, 'Moments before Earth is demolished for a hyperspace bypass, Arthur Dent is whisked across a wildly absurd galaxy with a towel and a guidebook.', 'https://covers.openlibrary.org/b/id/12986869-L.jpg', true),
  ('handmaids-tale', 'The Handmaid''s Tale', 'Margaret Atwood', '081614172X', 1985, 'science-fiction', 'literary-fiction', 'Under the totalitarian regime of Gilead, Offred survives as a Handmaid while clinging to memories of her lost daughter and forbidden freedom.', 'https://covers.openlibrary.org/b/id/8231851-L.jpg', true),
  ('station-eleven', 'Station Eleven', 'Emily St. John Mandel', '9781489458506', 2014, 'science-fiction', 'literary-fiction', 'Years after a flu pandemic erases modern civilization, a traveling Shakespeare troupe discovers how a comic book links survivors'' pasts.', 'https://covers.openlibrary.org/b/id/7369961-L.jpg', true),
  ('ready-player-one', 'Ready Player One', 'Ernest Cline', '0553459384', 2008, 'science-fiction', 'technology', 'In 2045, teenager Wade Watts hunts hidden pop-culture Easter eggs inside the OASIS virtual universe for a founder''s fortune.', 'https://covers.openlibrary.org/b/id/8737626-L.jpg', true),
  ('wool-silo', 'Wool', 'Hugh Howey', '9780358447832', 2011, 'science-fiction', null, 'Generations live stacked inside a toxic-earth subterranean silo where asking to go outside is a fatal sentence.', 'https://covers.openlibrary.org/b/id/14369537-L.jpg', true),
  ('the-giver', 'The Giver', 'Lois Lowry', '9782211021661', 1993, 'science-fiction', null, 'In a seemingly painless Sameness society, twelve-year-old Jonas becomes Receiver of Memory and discovers the truth behind his community''s peace.', 'https://covers.openlibrary.org/b/id/8352502-L.jpg', true),
  ('shatter-me', 'Shatter Me', 'Tahereh Mafi', '9781742378206', 2011, 'science-fiction', 'romance', 'Locked away for her lethal touch, Juliette Ferrars becomes a pawn between the Reestablishment and those fighting to survive.', 'https://covers.openlibrary.org/b/id/6974992-L.jpg', true),
  ('cinder', 'Cinder', 'Marissa Meyer', '9781432875862', 2011, 'science-fiction', 'romance', 'Teen cyborg mechanic Cinder lives in New Beijing during a deadly plague—until Prince Kai visits her booth and hidden royal secrets surface.', 'https://covers.openlibrary.org/b/id/6998634-L.jpg', true),
  ('speaker-for-the-dead', 'Speaker for the Dead', 'Orson Scott Card', '9781593974763', 1986, 'science-fiction', null, 'Centuries after the Formic war, Andrew Wiggin travels to Lusitania to speak uncomfortable truths among colonists and alien Pequeninos.', 'https://covers.openlibrary.org/b/id/9315123-L.jpg', true),
  ('hound-of-baskervilles', 'The Hound of the Baskervilles', 'Arthur Conan Doyle', '0881420050', 1900, 'mystery-thriller', null, 'Sherlock Holmes and Dr. Watson investigate a cursed phantom hound stalking Dartmoor after Sir Charles Baskerville dies in terror.', 'https://covers.openlibrary.org/b/id/8063264-L.jpg', true),
  ('death-on-the-nile', 'Death on the Nile', 'Agatha Christie', '9781405867795', 1937, 'mystery-thriller', null, 'A glamorous honeymoon aboard a Nile river steamer turns deadly, leaving Hercule Poirot to untangle jealousy and alibis on board.', 'https://covers.openlibrary.org/b/id/14066646-L.jpg', true),
  ('big-little-lies', 'Big Little Lies', 'Liane Moriarty', '9781405916370', 2014, 'mystery-thriller', 'literary-fiction', 'Three mothers in a coastal Australian town hide quiet cracks beneath polished school-gate lives until trivia night ends in a fatal fall.', 'https://covers.openlibrary.org/b/id/7352410-L.jpg', true),
  ('guest-list', 'The Guest List', 'Lucy Foley', '006297873X', 2020, 'mystery-thriller', null, 'A glamorous wedding on a remote storm-swept Irish island turns sinister when old grudges surface and a body is found.', 'https://covers.openlibrary.org/b/id/10096112-L.jpg', true),
  ('ninth-house', 'Ninth House', 'Leigh Bardugo', '9669821835', 2019, 'mystery-thriller', 'fantasy', 'Survivor Alex Stern is recruited to Yale to monitor secret occult societies after a murder shakes New Haven''s elite.', 'https://covers.openlibrary.org/b/id/12667414-L.jpg', true),
  ('if-we-were-villains', 'If We Were Villains', 'M. L. Rio', '9781250095282', 2017, 'mystery-thriller', 'literary-fiction', 'Seven intense Shakespearean conservatory students blur stage tragedy and real-life obsession until one classmate ends up dead.', 'https://covers.openlibrary.org/b/id/8835640-L.jpg', true),
  ('atlas-six', 'The Atlas Six', 'Olivie Blake', '9788416517817', 2020, 'fantasy', 'mystery-thriller', 'Six gifted magicians are invited to compete for a lifetime inside the secret Alexandrian Society—knowing only five will survive.', 'https://covers.openlibrary.org/b/id/10862205-L.jpg', true),
  ('catcher-in-the-rye', 'The Catcher in the Rye', 'J. D. Salinger', '8587575015', 1945, 'literary-fiction', null, 'Expelled from prep school, disillusioned teen Holden Caulfield wanders New York City for three days grappling with phoniness and growing up.', 'https://covers.openlibrary.org/b/id/9273490-L.jpg', true),
  ('animal-farm', 'Animal Farm', 'George Orwell', '1804250392', 1945, 'literary-fiction', 'philosophy', 'Rebelling barnyard animals overthrow their farmer to build an equal society—only to watch their pigs quietly recreate tyranny.', 'https://covers.openlibrary.org/b/id/11261770-L.jpg', true),
  ('frankenstein', 'Frankenstein; or, The Modern Prometheus', 'Mary Shelley', '9781694758446', 1818, 'literary-fiction', 'science-fiction', 'Obsessed scientist Victor Frankenstein animates a living creature from assembled flesh, setting off tragedy across Europe and the Arctic.', 'https://covers.openlibrary.org/b/id/12356249-L.jpg', true),
  ('dracula', 'Dracula', 'Bram Stoker', '107091116X', 1897, 'literary-fiction', 'mystery-thriller', 'Solicitor Jonathan Harker travels to Transylvania''s eerie castle, unleashing Count Dracula''s vampiric hunt toward Victorian London.', 'https://covers.openlibrary.org/b/id/12216503-L.jpg', true),
  ('dorian-gray', 'The Picture of Dorian Gray', 'Oscar Wilde', '9798568692966', 1890, 'literary-fiction', 'philosophy', 'Handsome Dorian Gray keeps his eternal youth while a hidden portrait in his attic rots with every cruelty and secret he commits.', 'https://covers.openlibrary.org/b/id/14314858-L.jpg', true),
  ('count-of-monte-cristo', 'The Count of Monte Cristo', 'Alexandre Dumas', '9785553667023', 1844, 'literary-fiction', 'historical-fiction', 'Wrongfully imprisoned for fourteen years in the Chateau d''If, Edmond Dantes escapes with a hidden fortune to exact patient, surgical revenge.', 'https://covers.openlibrary.org/b/id/14566393-L.jpg', true),
  ('the-odyssey', 'The Odyssey', 'Homer', '1584723793', -800, 'literary-fiction', 'fantasy', 'Wily king Odysseus spends ten grueling years braving Cyclopes, Sirens, and vengeful gods to return home to Ithaca and Penelope.', 'https://covers.openlibrary.org/b/id/9045853-L.jpg', true),
  ('the-alchemist', 'The Alchemist', 'Paulo Coelho', '595500064X', 1988, 'literary-fiction', 'philosophy', 'Andalusian shepherd Santiago follows a recurring dream from Spain to the Egyptian pyramids, learning to read life''s omens along the way.', 'https://covers.openlibrary.org/b/id/7414780-L.jpg', true),
  ('norwegian-wood', 'Norwegian Wood', 'Haruki Murakami', '1860468098', 1987, 'literary-fiction', 'romance', 'In 1960s Tokyo, quiet student Toru Watanabe recalls first love, student unrest, and heartbreak when he hears a Beatles song years later.', 'https://covers.openlibrary.org/b/id/2237620-L.jpg', true),
  ('before-coffee-gets-cold', 'Before the Coffee Gets Cold', 'Toshikazu Kawaguchi', '9784763135070', 2015, 'literary-fiction', 'fantasy', 'Inside a tucked-away Tokyo cafe, patrons can travel briefly to the past—provided they return before their coffee grows cold.', 'https://covers.openlibrary.org/b/id/9334159-L.jpg', true),
  ('guns-germs-steel', 'Guns, Germs, and Steel', 'Jared Diamond', '9781586638634', 1997, 'history', 'science', 'Jared Diamond traces how geography, crops, livestock, germs, and steel shaped why human societies developed at vastly different paces.', 'https://covers.openlibrary.org/b/id/7884018-L.jpg', true),
  ('team-of-rivals', 'Team of Rivals', 'Doris Kearns Goodwin', '8950911779', 2003, 'history', 'biography-memoir', 'Doris Kearns Goodwin chronicles how Abraham Lincoln brought his fiercest political opponents into one cabinet to save the Union.', 'https://covers.openlibrary.org/b/id/9286949-L.jpg', true),
  ('anne-frank-diary', 'The Diary of a Young Girl', 'Anne Frank', '9780553296983', 1947, 'biography-memoir', 'history', 'Hidden for two years inside a secret Amsterdam annex during Nazi occupation, teenage Anne Frank records hope, fear, and fierce clarity.', 'https://covers.openlibrary.org/b/id/8584021-L.jpg', true),
  ('long-walk-to-freedom', 'Long Walk to Freedom', 'Nelson Mandela', '9780030565816', 1994, 'biography-memoir', 'history', 'Nelson Mandela recounts his rural childhood, twenty-seven years in apartheid prisons, and the patient struggle toward a free South Africa.', 'https://covers.openlibrary.org/b/id/12702407-L.jpg', true),
  ('im-glad-my-mom-died', 'I''m Glad My Mom Died', 'Jennette McCurdy', '9788382952704', 2022, 'biography-memoir', null, 'Former child star Jennette McCurdy candidly unpacks eating disorders, toxic stage-mother control, and reclaiming her own voice.', 'https://covers.openlibrary.org/b/id/12855985-L.jpg', true),
  ('outliers', 'Outliers', 'Malcolm Gladwell', '0316056286', 2008, 'psychology', 'business', 'Malcolm Gladwell examines birthdates, cultural legacies, and ten thousand hours of practice behind extraordinary success stories.', 'https://covers.openlibrary.org/b/id/10021591-L.jpg', true),
  ('homo-deus', 'Homo Deus: A Brief History of Tomorrow', 'Yuval Noah Harari', '9789389143133', 2015, 'history', 'technology', 'Yuval Noah Harari explores how biotechnology, algorithms, and dataism could reshape humanity''s next ambitions and inequalities.', 'https://covers.openlibrary.org/b/id/7914168-L.jpg', true),
  ('demon-haunted-world', 'The Demon-Haunted World', 'Carl Sagan', '9780345409461', 1995, 'science', 'philosophy', 'Astronomer Carl Sagan champions scientific skepticism and wonder as a vital candle against superstition in a noisy world.', 'https://covers.openlibrary.org/b/id/13129044-L.jpg', true),
  ('pragmatic-7-habits', 'The 7 Habits of Highly Effective People', 'Stephen R. Covey', '1471195201', 1989, 'self-development', 'leadership', 'Stephen R. Covey outlines a principle-centered framework moving from personal responsibility to empathetic leadership and renewal.', 'https://covers.openlibrary.org/b/id/10079937-L.jpg', true),
  ('win-friends', 'How to Win Friends and Influence People', 'Dale Carnegie', '7547702430', 1936, 'self-development', 'psychology', 'Dale Carnegie''s classic guide to warm listening, honest appreciation, and persuading people without creating resentment.', 'https://covers.openlibrary.org/b/id/13314878-L.jpg', true),
  ('clean-architecture', 'Clean Architecture', 'Robert C. Martin', '9788441540842', 2017, 'technology', null, 'Robert C. Martin lays out enduring dependency rules and component boundaries that keep software systems flexible across decades.', 'https://covers.openlibrary.org/b/id/8065615-L.jpg', true),
  ('mythical-man-month', 'The Mythical Man-Month', 'Frederick P. Brooks', '0132119161', 1974, 'technology', 'leadership', 'Frederick P. Brooks distills hard-won lessons from OS/360 on why adding engineers late makes software projects even later.', 'https://covers.openlibrary.org/b/id/6915361-L.jpg', true),
  ('courage-to-be-disliked', 'The Courage to Be Disliked', 'Ichiro Kishimi & Fumitake Koga', '1760638269', 2013, 'philosophy', 'psychology', 'Framed as a five-night dialogue, a philosopher and a frustrated youth explore Adlerian ideas on freedom, approval, and living now.', 'https://covers.openlibrary.org/b/id/10873626-L.jpg', true),
  ('the-republic', 'The Republic', 'Plato', '9780199248490', -375, 'philosophy', null, 'Plato''s foundational dialogue asks what justice truly means by imagining an ideal city, philosopher-kings, and the allegory of the cave.', 'https://covers.openlibrary.org/b/id/14418448-L.jpg', true)
on conflict (id) do update
  set title = excluded.title,
      author = excluded.author,
      isbn = excluded.isbn,
      publication_year = excluded.publication_year,
      genre_id = excluded.genre_id,
      secondary_genre_id = excluded.secondary_genre_id,
      description = excluded.description,
      cover_url = excluded.cover_url,
      published = excluded.published;

with pairs(book_id, tag_name) as (
  values
    ('acosf', 'Romantasy'),
    ('acosf', 'Slow Burn'),
    ('acosf', 'High Fantasy'),
    ('crown-of-midnight', 'Romantasy'),
    ('crown-of-midnight', 'High Fantasy'),
    ('crown-of-midnight', 'Young Adult'),
    ('heir-of-fire', 'Romantasy'),
    ('heir-of-fire', 'High Fantasy'),
    ('heir-of-fire', 'Young Adult'),
    ('wicked-king', 'Romantasy'),
    ('wicked-king', 'Enemies to Lovers'),
    ('wicked-king', 'Dark Fantasy'),
    ('queen-of-nothing', 'Romantasy'),
    ('queen-of-nothing', 'Enemies to Lovers'),
    ('queen-of-nothing', 'Dark Fantasy'),
    ('ruthless-vows', 'Romantasy'),
    ('ruthless-vows', 'Slow Burn'),
    ('ruthless-vows', 'Enemies to Lovers'),
    ('two-towers', 'High Fantasy'),
    ('two-towers', 'Quest'),
    ('two-towers', 'Classic'),
    ('return-of-the-king', 'High Fantasy'),
    ('return-of-the-king', 'Quest'),
    ('return-of-the-king', 'Classic'),
    ('oathbringer', 'High Fantasy'),
    ('oathbringer', 'Found Family'),
    ('oathbringer', 'Fantasy'),
    ('game-of-thrones', 'Dark Fantasy'),
    ('game-of-thrones', 'High Fantasy'),
    ('clash-of-kings', 'Dark Fantasy'),
    ('clash-of-kings', 'High Fantasy'),
    ('storm-of-swords', 'Dark Fantasy'),
    ('storm-of-swords', 'High Fantasy'),
    ('eragon', 'Young Adult'),
    ('eragon', 'High Fantasy'),
    ('eragon', 'Chosen One'),
    ('golden-compass', 'Young Adult'),
    ('golden-compass', 'Adventure'),
    ('golden-compass', 'Fantasy'),
    ('stardust', 'Cozy Fantasy'),
    ('stardust', 'Adventure'),
    ('stardust', 'Romantasy'),
    ('good-omens', 'Cozy Fantasy'),
    ('good-omens', 'Mythology'),
    ('good-omens', 'Fiction'),
    ('american-gods', 'Dark Fantasy'),
    ('american-gods', 'Mythology'),
    ('night-circus', 'Magical Realism'),
    ('night-circus', 'Slow Burn'),
    ('night-circus', 'Romantasy'),
    ('daughter-moon-goddess', 'Romantasy'),
    ('daughter-moon-goddess', 'Mythology'),
    ('daughter-moon-goddess', 'High Fantasy'),
    ('belladonna', 'Romantasy'),
    ('belladonna', 'Gothic'),
    ('belladonna', 'Dark Academia'),
    ('it-ends-with-us', 'Contemporary Romance'),
    ('it-ends-with-us', 'Second Chance'),
    ('duke-and-i', 'Historical Romance'),
    ('duke-and-i', 'Slow Burn'),
    ('romancing-mr-bridgerton', 'Historical Romance'),
    ('romancing-mr-bridgerton', 'Slow Burn'),
    ('love-theoretically', 'Enemies to Lovers'),
    ('love-theoretically', 'Contemporary Romance'),
    ('love-theoretically', 'Dark Academia'),
    ('things-we-never-got-over', 'Slow Burn'),
    ('things-we-never-got-over', 'Contemporary Romance'),
    ('twisted-love', 'Contemporary Romance'),
    ('twisted-love', 'Slow Burn'),
    ('chloe-brown', 'Contemporary Romance'),
    ('chloe-brown', 'Slow Burn'),
    ('sense-and-sensibility', 'Classic'),
    ('sense-and-sensibility', 'Historical Romance'),
    ('normal-people', 'Contemporary Romance'),
    ('normal-people', 'Second Chance'),
    ('normal-people', 'Dark Academia'),
    ('dune-messiah', 'Space Opera'),
    ('dune-messiah', 'Classic'),
    ('dune-messiah', 'Philosophy'),
    ('hitchhikers-guide', 'Space Opera'),
    ('hitchhikers-guide', 'Classic'),
    ('hitchhikers-guide', 'Adventure'),
    ('handmaids-tale', 'Dystopian'),
    ('handmaids-tale', 'Classic'),
    ('station-eleven', 'Dystopian'),
    ('station-eleven', 'Fiction'),
    ('ready-player-one', 'Cyberpunk'),
    ('ready-player-one', 'Young Adult'),
    ('ready-player-one', 'Adventure'),
    ('wool-silo', 'Dystopian'),
    ('wool-silo', 'Hard Sci-Fi'),
    ('the-giver', 'Dystopian'),
    ('the-giver', 'Middle Grade'),
    ('the-giver', 'Classic'),
    ('shatter-me', 'Dystopian'),
    ('shatter-me', 'Enemies to Lovers'),
    ('shatter-me', 'Young Adult'),
    ('cinder', 'Young Adult'),
    ('cinder', 'Cyberpunk'),
    ('cinder', 'Dystopian'),
    ('speaker-for-the-dead', 'Space Opera'),
    ('speaker-for-the-dead', 'Philosophy'),
    ('hound-of-baskervilles', 'Whodunit'),
    ('hound-of-baskervilles', 'Classic'),
    ('hound-of-baskervilles', 'Gothic'),
    ('death-on-the-nile', 'Whodunit'),
    ('death-on-the-nile', 'Classic'),
    ('death-on-the-nile', 'Historical Mystery'),
    ('big-little-lies', 'Psychological Thriller'),
    ('big-little-lies', 'Fiction'),
    ('guest-list', 'Whodunit'),
    ('guest-list', 'Psychological Thriller'),
    ('ninth-house', 'Dark Academia'),
    ('ninth-house', 'Dark Fantasy'),
    ('ninth-house', 'Mystery'),
    ('if-we-were-villains', 'Dark Academia'),
    ('if-we-were-villains', 'Psychological Thriller'),
    ('atlas-six', 'Dark Academia'),
    ('atlas-six', 'Dark Fantasy'),
    ('catcher-in-the-rye', 'Classic'),
    ('catcher-in-the-rye', 'Young Adult'),
    ('animal-farm', 'Classic'),
    ('animal-farm', 'Dystopian'),
    ('animal-farm', 'Philosophy'),
    ('frankenstein', 'Gothic'),
    ('frankenstein', 'Classic'),
    ('frankenstein', 'Science'),
    ('dracula', 'Gothic'),
    ('dracula', 'Classic'),
    ('dorian-gray', 'Gothic'),
    ('dorian-gray', 'Classic'),
    ('dorian-gray', 'Philosophy'),
    ('count-of-monte-cristo', 'Classic'),
    ('count-of-monte-cristo', 'Adventure'),
    ('count-of-monte-cristo', 'Historical Fiction'),
    ('the-odyssey', 'Classic'),
    ('the-odyssey', 'Greek Mythology'),
    ('the-odyssey', 'Quest'),
    ('the-alchemist', 'Quest'),
    ('the-alchemist', 'Philosophy'),
    ('the-alchemist', 'Magical Realism'),
    ('norwegian-wood', 'Classic'),
    ('norwegian-wood', 'Fiction'),
    ('before-coffee-gets-cold', 'Magical Realism'),
    ('before-coffee-gets-cold', 'Time Travel'),
    ('before-coffee-gets-cold', 'Cozy Fantasy'),
    ('guns-germs-steel', 'History'),
    ('guns-germs-steel', 'Science'),
    ('team-of-rivals', 'History'),
    ('team-of-rivals', 'Biography'),
    ('team-of-rivals', 'Leadership'),
    ('anne-frank-diary', 'Memoir'),
    ('anne-frank-diary', 'World War II'),
    ('anne-frank-diary', 'Classic'),
    ('long-walk-to-freedom', 'Memoir'),
    ('long-walk-to-freedom', 'Biography'),
    ('long-walk-to-freedom', 'Leadership'),
    ('im-glad-my-mom-died', 'Memoir'),
    ('im-glad-my-mom-died', 'Biography'),
    ('outliers', 'Psychology'),
    ('outliers', 'Behavioral Economics'),
    ('homo-deus', 'History'),
    ('homo-deus', 'AI & Computing'),
    ('homo-deus', 'Philosophy'),
    ('demon-haunted-world', 'Science'),
    ('demon-haunted-world', 'Philosophy'),
    ('pragmatic-7-habits', 'Habit & Mindset'),
    ('pragmatic-7-habits', 'Leadership'),
    ('pragmatic-7-habits', 'Productivity'),
    ('win-friends', 'Psychology'),
    ('win-friends', 'Leadership'),
    ('win-friends', 'Habit & Mindset'),
    ('clean-architecture', 'Technology'),
    ('clean-architecture', 'Productivity'),
    ('mythical-man-month', 'Technology'),
    ('mythical-man-month', 'Leadership'),
    ('courage-to-be-disliked', 'Philosophy'),
    ('courage-to-be-disliked', 'Psychology'),
    ('courage-to-be-disliked', 'Habit & Mindset'),
    ('the-republic', 'Classic'),
    ('the-republic', 'Philosophy'),
    ('the-republic', 'Ancient History')
)
insert into public.catalogue_book_tags (book_id, tag_id)
select p.book_id, t.id
from pairs p
join public.tags t on t.created_by is null and lower(t.name) = lower(p.tag_name)
on conflict do nothing;
-- >>> END 007_seed_250_books.sql <<<

-- >>> BEGIN 008_open_library_import.sql <<<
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
-- >>> END 008_open_library_import.sql <<<

-- >>> BEGIN 009_production_rls_polish.sql <<<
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
-- >>> END 009_production_rls_polish.sql <<<
