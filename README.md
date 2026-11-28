# ReadScape

ReadScape is a personal digital library and reading journal built around real book covers, warm parchment surfaces, and a clean separation between the master ReadScape book catalogue and each reader's personal library.

## Running Locally

Start any static HTTP server from the repository root (ES modules require HTTP rather than `file://`):

```bash
python3 -m http.server 8080
```

Then open [http://localhost:8080](http://localhost:8080).

Without Supabase configured, ReadScape automatically uses its `localStorage` adapter (`js/adapters/localAdapter.js`) so you can test the full journey immediately in your browser.

---

## Connecting the Production Supabase Backend

ReadScape includes a complete PostgreSQL schema, Row Level Security (RLS) policies, and master catalogue seed data under `supabase/migrations/`.

### 1. Create a Supabase Project
1. Sign up or log in at [https://supabase.com](https://supabase.com) and create a new project.
2. Open **SQL Editor** in your Supabase dashboard.
3. Paste and run [`supabase/migrations/001_initial_schema.sql`](supabase/migrations/001_initial_schema.sql) to create all tables, auth profile triggers, and RLS policies.
4. Paste and run [`supabase/migrations/002_seed_catalogue.sql`](supabase/migrations/002_seed_catalogue.sql) to seed the 15 genres and initial catalogue books.
5. Paste and run [`supabase/migrations/003_social_and_subgenres.sql`](supabase/migrations/003_social_and_subgenres.sql) to enable read-only catalogue tags, mutual Friendships, and Reading Rooms (book clubs) with RLS.
6. Paste and run [`supabase/migrations/004_seed_expanded_catalogue.sql`](supabase/migrations/004_seed_expanded_catalogue.sql), [`supabase/migrations/005_seed_series_and_subgenres.sql`](supabase/migrations/005_seed_series_and_subgenres.sql), [`supabase/migrations/006_seed_more_books_and_blurbs.sql`](supabase/migrations/006_seed_more_books_and_blurbs.sql), and [`supabase/migrations/007_seed_250_books.sql`](supabase/migrations/007_seed_250_books.sql) to seed the full 254-book catalogue with series (Harry Potter, Percy Jackson, Rick Riordan), sub-genres, tropes, 1–2 line blurbs, and secondary genres (e.g. Romantasy).
7. Paste and run [`supabase/migrations/008_open_library_import.sql`](supabase/migrations/008_open_library_import.sql) to allow searching and importing any book worldwide via the Open Library API while keeping catalogue tags read-only.

### 2. Configure Public Client Credentials
1. In your Supabase dashboard, go to **Project Settings → API**.
2. Copy your **Project URL** and your **`anon` `public`** key.
3. Copy [`js/config.local.example.js`](js/config.local.example.js) to `js/config.local.js` (which is gitignored) and fill in those two public values:

```js
window.READSCAPE_CONFIG = {
  SUPABASE_URL: 'https://your-project-ref.supabase.co',
  SUPABASE_ANON_KEY: 'your-public-anon-key'
};
```

> **Security note:** Never put your `service_role` key in frontend files, and never commit `.env` or `js/config.local.js` to Git.

### 3. Optional: Authentication Settings
- In Supabase **Authentication → Providers**, Email/Password is enabled by default. You can optionally configure Google OAuth and add your site URL (e.g. `http://localhost:8080`) under **Authentication → URL Configuration**.

---

## Project Structure

- `index.html` — Entry router based on authentication & onboarding state
- `login/Login.html` — Sign up, log in, Google OAuth, and password reset
- `genre-onboarding/GenreOnboarding.html` — First-time genre selection (minimum 3 genres, no skip)
- `recommendations/RecommendedForYou.html` — Deterministic genre-based initial recommendations
- `my-library/MyLibrary.html` — Personal bookshelf with search, status/favourites filters, and read-only catalogue tag filtering
- `book-detail/BookDetail.html` — Status, rating, favourite, dates, read-only tags, notes, quotes, Wordle-style Copy Review, and on-demand similar-book recommendations (plus read-only friend view)
- `add-book/AddBook.html` — Master catalogue search with sub-genre/trope filter and add-to-library
- `friends/Friends.html` & `friends/FriendLibrary.html` — Mutual friend requests and read-only friend library browsing
- `reading-rooms/ReadingRooms.html` & `reading-rooms/ReadingRoomDetail.html` — Shared book clubs with time frames and spoiler-locked reviews until Finished or end date
- `js/dataService.js`, `js/adapters/supabaseAdapter.js`, `js/adapters/localAdapter.js` — Unified backend/storage adapter layer
- `supabase/migrations/` — PostgreSQL schema, RLS policies, and seed data
- `docs/readscape_design_system.md` — Approved ReadScape design system specification
