# ReadScape

A tactile, cover-first personal digital library, reading journal, and social book club web app built with warm parchment surfaces, strict Row Level Security, and access to both a curated 254-book shelf and millions of titles worldwide via Open Library.

**Live App:** [https://dhrisaurus.github.io/ReadScape/](https://dhrisaurus.github.io/ReadScape/)

---

## Features

- **Personal Library & Reading Journal (`my-library/`, `book-detail/`):** Shelf books by reading status (`Want to Read`, `Reading`, `Finished`, `Abandoned`), track 5-star ratings, favourites, start/finish dates, private reading notes, and memorable quotes with page numbers.
- **Genres, Cross-Genre Combos & Tropes (`genre-onboarding/`, `recommendations/`):** Pick at least 3 genres on onboarding to unlock ranked recommendations—including cross-genre matches such as **Romance + Fantasy → Romantasy** and sub-genre/trope filters (*Enemies to Lovers*, *Arranged Marriage*, *Slow Burn*, *Dark Academia*, *Cozy Fantasy*, *Mythology*, and more). Tags are master-curated and strictly read-only for readers.
- **254-Book Curated Catalogue + Worldwide Open Library Search (`add-book/`):** Instant search and trope filtering across the 254 seeded books (including full series like *Harry Potter*, *Percy Jackson*, and *Rick Riordan* collections), plus live worldwide search powered by the [Open Library API](https://openlibrary.org/developers/api) whenever you type 2+ characters. Any discovered book can be added cleanly with real covers and 1–2 line blurbs.
- **Wordle-Style Review Sharing (`book-detail/`):** Copy a formatted reading card (title, star bar, rating, status, tropes, and review snippet) to your clipboard in one click to share with friends.
- **Mutual Friends — Strictly Read-Only (`friends/`):** Connect via email or unique `RS-XXXXXX` Reader Codes and browse accepted friends' bookshelves, ratings, notes, and quotes in read-only mode.
- **Spoiler-Locked Reading Rooms (`reading-rooms/`):** Create a book club with a live book search bar (including Open Library books), a target date window, and friend invites. Club reviews stay locked until you mark the book `Finished` or the reading window ends.

---

## Architecture & Tech Stack

- **Frontend:** Vanilla HTML5, ES Modules (`type="module"`), Tailwind CSS, Google Fonts (`Cormorant`, `Lato`, `Spline Sans Mono`), Material Symbols, and local SVG assets (`assets/`). No build step required.
- **Adapter Pattern (`js/dataService.js`):** Routes all data calls cleanly between:
  - [`js/adapters/supabaseAdapter.js`](js/adapters/supabaseAdapter.js) — Production PostgreSQL backend with Supabase Auth, RLS policies, and `security definer` RPCs (`send_friend_request`, `import_catalogue_book`).
  - [`js/adapters/localAdapter.js`](js/adapters/localAdapter.js) — Zero-setup `localStorage` fallback for offline/local prototyping.
- **Book Metadata (`js/openLibrarySearch.js`, `js/coverFallback.js`):** Deduplicates live Open Library lookups against the ReadScape catalogue, normalizes subjects into canonical genres/tags, trims 1–2 line blurbs, and falls back gracefully to typography book covers when artwork is unavailable.

---

## Project Structure

```text
ReadScape/
├── index.html                        # Auth & onboarding entry router
├── assets/                           # Self-hosted forest backdrop & favicon
├── login/Login.html                  # Sign up, log in, Google OAuth, password reset
├── genre-onboarding/                 # First-time genre selection (min 3 genres)
├── recommendations/                  # Genre & combo-based initial recommendations
├── my-library/                       # Personal bookshelf & filterable shelves
├── add-book/                         # Curated search, sub-genre filter & Open Library search
├── book-detail/                      # Journal, quotes, Wordle-style share & similar books
├── friends/                          # Reader code, requests & read-only friend libraries
├── reading-rooms/                    # Book clubs with time frames & spoiler-locked reviews
├── js/
│   ├── config.js                     # Public Supabase client config + local override loader
│   ├── dataService.js                # Adapter selector
│   ├── catalogueSeed.js              # 254 curated books, canonical genres & tropes
│   ├── openLibrarySearch.js          # Live Open Library search, blurb & genre mapper
│   ├── coverFallback.js              # Safe cover rendering + typography fallback
│   └── adapters/
│       ├── supabaseAdapter.js        # Live PostgreSQL + RLS adapter
│       └── localAdapter.js           # Offline/localStorage prototype adapter
├── supabase/
│   ├── ALL_IN_ONE_SETUP.sql          # Single-paste database setup (001–009)
│   └── migrations/                   # Versioned SQL schema, RLS & seed files (001–009)
├── docs/readscape_design_system.md   # Design tokens & layout specification
├── tests/
│   ├── check_catalogue_parity.py     # JS/SQL catalogue consistency check
│   └── e2e_firefox.py                # Automated headless Firefox Marionette E2E suite
└── LICENSE
```

---

## Running Locally

Start any static HTTP server from the repository root (ES modules require HTTP rather than `file://`):

```bash
python3 -m http.server 8080
```

Then open **`http://localhost:8080`**.

- By default, [`js/config.js`](js/config.js) connects to the configured public Supabase project.
- To run completely offline against `localStorage` without writing to Supabase, create a gitignored `js/config.local.js` (copied from [`js/config.local.example.js`](js/config.local.example.js)) with:

```js
window.READSCAPE_CONFIG = { FORCE_LOCAL: true };
```

---

## Supabase & Deployment Setup

### 1. Database Setup
1. Create a free project at [supabase.com](https://supabase.com).
2. Open **SQL Editor**, paste [`supabase/ALL_IN_ONE_SETUP.sql`](supabase/ALL_IN_ONE_SETUP.sql), and click **Run** (creates all tables, RLS policies, mutual friend & Reading Room helpers, 254 seeded books, and `import_catalogue_book`).
3. Copy your **Project URL** and **`anon` / `publishable` key** into [`js/config.js`](js/config.js) (or gitignored `js/config.local.js`).

> **Security:** Never place `service_role` or `sb_secret_...` keys in frontend files, and never commit `.env` or `js/config.local.js`.

### 2. Authentication Settings
- Under **Authentication → URL Configuration**, add your live site URL (for example `https://<user>.github.io/ReadScape/`) to **Site URL** and **Redirect URLs**.
- On Supabase's free built-in mailer, confirmation emails are strictly rate-limited. For instant public signups without a custom SMTP server, toggle **Confirm email** OFF under **Authentication → Sign In / Providers → Email** (or configure custom SMTP such as Resend or Postmark under **Authentication → SMTP Settings**).

### 3. Free Static Hosting
ReadScape uses only static files and relative links, so it deploys cleanly with zero build configuration on:
- **GitHub Pages:** Repo **Settings → Pages → Deploy from a branch (`main`, `/ (root)`)** (includes `.nojekyll`).
- **Vercel / Netlify / Cloudflare Pages:** Import this repository with no build command and `.` as the publish directory.

---

## Running Tests

Verify JS/SQL catalogue parity (254 books, descriptions, cover URLs):

```bash
python3 tests/check_catalogue_parity.py
```

Run the headless Firefox Marionette E2E suite (requires `firefox`):

```bash
python3 tests/e2e_firefox.py
python3 tests/e2e_firefox.py --world   # Also verifies live Open Library & Supabase adapter initialization
```

---

## License

[MIT](LICENSE)
