import { CANONICAL_GENRES, CANONICAL_TAGS, CATALOGUE_BOOKS, GENRE_COMBOS } from '../catalogueSeed.js';
import {
  enrichWorldBookDetails,
  fetchWorldBookById,
  sanitizeExternalBookId,
  searchWorldCatalogue
} from '../openLibrarySearch.js';

const STORAGE_KEY = 'readscape_v1_state';
const SESSION_KEY = 'readscape_v1_session';

const VALID_STATUSES = new Set(['Want to Read', 'Reading', 'Finished', 'Abandoned']);

function createEmptyState() {
  return {
    users: [], // { id, email, display_name, reader_code, password_salt, password_hash, created_at }
    profiles: {}, // [userId]: { id, display_name, email, reader_code, onboarding_completed, created_at, updated_at }
    userGenres: {}, // [userId]: string[]
    userLibrary: {}, // [userId]: { [bookId]: { book_id, status, rating, is_favourite, started_at, finished_at, created_at, updated_at } }
    bookNotes: {}, // [userId]: { [bookId]: string }
    bookQuotes: {}, // [userId]: { [bookId]: [{ id, quote_text, page_number, created_at }] }
    dismissedRecs: {}, // [userId]: { [sourceBookId]: string[] }
    friendships: [], // { id, requester_id, addressee_id, status, created_at, updated_at }
    readingRooms: [], // { id, name, book_id, creator_id, start_date, end_date, created_at, updated_at }
    readingRoomMembers: [], // { room_id, user_id, invite_status, reading_status, joined_at }
    readingRoomReviews: [], // { id, room_id, user_id, rating, review_text, created_at, updated_at }
    customCatalogueBooks: [] // Imported Open Library books persisted in local mode
  };
}

function readState() {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return createEmptyState();
    const parsed = JSON.parse(raw);
    return { ...createEmptyState(), ...parsed };
  } catch {
    return createEmptyState();
  }
}

function writeState(state) {
  localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
}

function readSession() {
  try {
    const raw = localStorage.getItem(SESSION_KEY);
    return raw ? JSON.parse(raw) : null;
  } catch {
    return null;
  }
}

function writeSession(session) {
  if (!session) {
    localStorage.removeItem(SESSION_KEY);
  } else {
    localStorage.setItem(SESSION_KEY, JSON.stringify(session));
  }
}

function randomHex(bytesLen = 16) {
  const bytes = new Uint8Array(bytesLen);
  crypto.getRandomValues(bytes);
  return Array.from(bytes, b => b.toString(16).padStart(2, '0')).join('');
}

function generateReaderCode() {
  return `RS-${randomHex(3).toUpperCase()}`;
}

async function hashPassword(password, salt) {
  const input = `${salt}:${password}`;
  if (globalThis.crypto?.subtle) {
    const encoded = new TextEncoder().encode(input);
    const digest = await crypto.subtle.digest('SHA-256', encoded);
    return Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, '0')).join('');
  }
  let h1 = 0x811c9dc5;
  let h2 = 0x9e3779b9;
  for (let i = 0; i < input.length; i++) {
    const ch = input.charCodeAt(i);
    h1 = Math.imul(h1 ^ ch, 0x01000193) >>> 0;
    h2 = Math.imul(h2 ^ ch, 0x85ebca6b) >>> 0;
  }
  return `${h1.toString(16).padStart(8, '0')}${h2.toString(16).padStart(8, '0')}`;
}

function genreNameById(genreId) {
  if (!genreId) return '';
  return CANONICAL_GENRES.find(g => g.id === genreId)?.name || genreId;
}

function getPublishedCatalogue(state = readState()) {
  const combined = [...CATALOGUE_BOOKS, ...(state.customCatalogueBooks || [])];
  return combined.filter(b => b.published).map(b => ({
    ...b,
    genre_name: genreNameById(b.genre_id),
    secondary_genre_name: b.secondary_genre_id ? genreNameById(b.secondary_genre_id) : ''
  }));
}

function ensureUserReaderCode(state, user) {
  if (!user.reader_code) {
    user.reader_code = generateReaderCode();
  }
  if (!state.profiles[user.id]) {
    state.profiles[user.id] = {
      id: user.id,
      display_name: user.display_name,
      email: user.email,
      reader_code: user.reader_code,
      onboarding_completed: false,
      created_at: user.created_at
    };
  } else if (!state.profiles[user.id].reader_code) {
    state.profiles[user.id].reader_code = user.reader_code;
    state.profiles[user.id].email = user.email;
  }
}

function requireUser(state) {
  const session = readSession();
  if (!session?.userId) {
    throw new Error('Authentication required.');
  }
  const user = state.users.find(u => u.id === session.userId);
  if (!user) {
    writeSession(null);
    throw new Error('Session expired. Please log in again.');
  }
  ensureUserReaderCode(state, user);
  return user;
}

function areFriends(state, userA, userB) {
  return state.friendships.some(
    f =>
      f.status === 'accepted' &&
      ((f.requester_id === userA && f.addressee_id === userB) ||
        (f.requester_id === userB && f.addressee_id === userA))
  );
}

function todayIsoDate() {
  return new Date().toISOString().slice(0, 10);
}

export function createLocalAdapter() {
  return {
    mode: 'local',

    async getSession() {
      const state = readState();
      const session = readSession();
      if (!session?.userId) return null;
      const user = state.users.find(u => u.id === session.userId);
      if (!user) {
        writeSession(null);
        return null;
      }
      ensureUserReaderCode(state, user);
      writeState(state);
      const profile = state.profiles[user.id];
      return {
        user: {
          id: user.id,
          email: user.email,
          display_name: user.display_name,
          reader_code: profile.reader_code
        },
        profile
      };
    },

    async requireAuth({ requireOnboardingComplete = true } = {}) {
      const current = await this.getSession();
      if (!current) {
        window.location.replace('../login/Login.html');
        return null;
      }
      if (requireOnboardingComplete && !current.profile.onboarding_completed) {
        window.location.replace('../genre-onboarding/GenreOnboarding.html');
        return null;
      }
      return current;
    },

    async signUp({ displayName, email, password }) {
      const normalizedEmail = email.trim().toLowerCase();
      const cleanName = displayName.trim();
      if (!cleanName || !normalizedEmail || !password) {
        throw new Error('Please complete all fields to create your account.');
      }
      if (password.length < 6) {
        throw new Error('Password must be at least 6 characters.');
      }
      const state = readState();
      if (state.users.some(u => u.email === normalizedEmail)) {
        throw new Error('An account with that email already exists. Please log in.');
      }

      const id = `usr_${randomHex(8)}`;
      const salt = randomHex(16);
      const passwordHash = await hashPassword(password, salt);
      const now = new Date().toISOString();
      const readerCode = generateReaderCode();

      const user = {
        id,
        email: normalizedEmail,
        display_name: cleanName,
        reader_code: readerCode,
        password_salt: salt,
        password_hash: passwordHash,
        created_at: now
      };
      const profile = {
        id,
        display_name: cleanName,
        email: normalizedEmail,
        reader_code: readerCode,
        onboarding_completed: false,
        created_at: now,
        updated_at: now
      };

      state.users.push(user);
      state.profiles[id] = profile;
      state.userGenres[id] = [];
      state.userLibrary[id] = {};
      writeState(state);
      writeSession({ userId: id, created_at: now });

      return {
        user: { id, email: normalizedEmail, display_name: cleanName, reader_code: readerCode },
        profile,
        emailConfirmationRequired: false
      };
    },

    async signIn({ email, password }) {
      const normalizedEmail = email.trim().toLowerCase();
      if (!normalizedEmail || !password) {
        throw new Error('Please enter your email and password.');
      }
      const state = readState();
      const user = state.users.find(u => u.email === normalizedEmail);
      if (!user) {
        throw new Error('Invalid email or password.');
      }
      const attemptHash = await hashPassword(password, user.password_salt);
      if (attemptHash !== user.password_hash) {
        throw new Error('Invalid email or password.');
      }

      ensureUserReaderCode(state, user);
      writeState(state);
      const profile = state.profiles[user.id];
      writeSession({ userId: user.id, created_at: new Date().toISOString() });

      return {
        user: { id: user.id, email: user.email, display_name: user.display_name, reader_code: profile.reader_code },
        profile
      };
    },

    async signInWithGoogle() {
      throw new Error('Google sign-in requires Supabase configuration. Use email and password in local mode, or connect Supabase.');
    },

    async sendPasswordReset(email) {
      const normalizedEmail = email.trim().toLowerCase();
      if (!normalizedEmail) {
        throw new Error('Please enter your email address.');
      }
      return `If an account exists for ${normalizedEmail}, password reset instructions will be sent once Supabase Auth is connected.`;
    },

    async signOut() {
      writeSession(null);
    },

    async listGenres() {
      return CANONICAL_GENRES;
    },

    async getUserGenres() {
      const state = readState();
      const user = requireUser(state);
      return state.userGenres[user.id] || [];
    },

    async saveOnboardingGenres(genreIds) {
      const uniqueIds = Array.from(new Set(genreIds));
      if (uniqueIds.length < 3) {
        throw new Error('Please select at least 3 genres.');
      }
      const state = readState();
      const user = requireUser(state);
      state.userGenres[user.id] = uniqueIds;
      state.profiles[user.id] = {
        ...(state.profiles[user.id] || { id: user.id, display_name: user.display_name }),
        onboarding_completed: true,
        updated_at: new Date().toISOString()
      };
      writeState(state);
      return uniqueIds;
    },

    async getInitialGenreRecommendations() {
      const state = readState();
      const user = requireUser(state);
      const selectedGenres = new Set(state.userGenres[user.id] || []);
      const userLib = state.userLibrary[user.id] || {};

      if (selectedGenres.size === 0) return [];

      const activeCombos = GENRE_COMBOS.filter(c =>
        c.genres.every(g => selectedGenres.has(g))
      );
      const activeComboTags = new Set(activeCombos.map(c => c.tag));

      return getPublishedCatalogue()
        .map(book => {
          const matchesPrimary = selectedGenres.has(book.genre_id);
          const matchesSecondary = Boolean(book.secondary_genre_id && selectedGenres.has(book.secondary_genre_id));
          const matchedCombos = activeCombos.filter(
            c =>
              book.tags.includes(c.tag) ||
              (c.genres.includes(book.genre_id) && book.secondary_genre_id && c.genres.includes(book.secondary_genre_id))
          );
          const comboTagMatch = book.tags.some(t => activeComboTags.has(t));

          if (!matchesPrimary && !matchesSecondary && !comboTagMatch) {
            return null;
          }

          const score =
            (matchesPrimary ? 10 : 0) +
            (matchesSecondary ? 8 : 0) +
            matchedCombos.length * 6;

          const comboLabel = matchedCombos.length
            ? matchedCombos.map(c => c.label).join(' · ')
            : '';

          return {
            ...book,
            score,
            combo_label: comboLabel,
            in_library: Boolean(userLib[book.id]),
            library_status: userLib[book.id]?.status || null
          };
        })
        .filter(Boolean)
        .sort((a, b) => b.score - a.score || a.title.localeCompare(b.title));
    },

    async searchCatalogue(query, { subgenre = '' } = {}) {
      const state = readState();
      const user = requireUser(state);
      const userLib = state.userLibrary[user.id] || {};
      const q = (query || '').trim().toLowerCase();
      const sg = (subgenre || '').trim().toLowerCase();

      return getPublishedCatalogue()
        .filter(book => {
          if (sg && !book.tags.some(t => t.toLowerCase() === sg)) return false;
          if (!q) return true;
          return (
            book.title.toLowerCase().includes(q) ||
            book.author.toLowerCase().includes(q) ||
            (book.isbn || '').toLowerCase().includes(q) ||
            book.genre_name.toLowerCase().includes(q) ||
            (book.secondary_genre_name || '').toLowerCase().includes(q) ||
            book.tags.some(t => t.toLowerCase().includes(q))
          );
        })
        .map(book => ({
          ...book,
          in_library: Boolean(userLib[book.id]),
          library_status: userLib[book.id]?.status || null
        }));
    },

    async listLibraryBooks() {
      const state = readState();
      const user = requireUser(state);
      const userLib = state.userLibrary[user.id] || {};
      const catalogueMap = new Map(getPublishedCatalogue().map(b => [b.id, b]));

      return Object.values(userLib)
        .map(entry => {
          const book = catalogueMap.get(entry.book_id);
          if (!book) return null;
          return {
            ...book,
            status: entry.status,
            rating: entry.rating,
            is_favourite: Boolean(entry.is_favourite),
            started_at: entry.started_at || '',
            finished_at: entry.finished_at || '',
            tags: [...book.tags],
            created_at: entry.created_at
          };
        })
        .filter(Boolean)
        .sort((a, b) => (b.created_at || '').localeCompare(a.created_at || ''));
    },

    async listAllTags() {
      const tagSet = new Set(CANONICAL_TAGS);
      for (const b of getPublishedCatalogue()) {
        for (const t of b.tags) tagSet.add(t);
      }
      return Array.from(tagSet).sort((a, b) => a.localeCompare(b));
    },

    async searchWorld(query, { subgenre = '', limit = 15, signal } = {}) {
      const state = readState();
      const user = requireUser(state);
      const userLib = state.userLibrary[user.id] || {};
      const existing = getPublishedCatalogue(state);
      const books = await searchWorldCatalogue(query, {
        limit,
        excludeBooks: existing,
        subgenre,
        signal
      });
      return books.map(book => ({
        ...book,
        in_library: Boolean(userLib[book.id]),
        library_status: userLib[book.id]?.status || null
      }));
    },

    async ensureCatalogueBook(bookInput) {
      const state = readState();
      requireUser(state);
      const targetId = bookInput?.id || sanitizeExternalBookId(bookInput?.openlibrary_key);
      if (!targetId) throw new Error('Invalid book metadata.');

      const existing = getPublishedCatalogue(state).find(b => b.id === targetId);
      if (existing) return existing;

      const enriched = await enrichWorldBookDetails({ ...bookInput, id: targetId });
      const canonicalTagSet = new Set(CANONICAL_TAGS.map(t => t.toLowerCase()));
      const validTags = (enriched.tags || []).filter(t => canonicalTagSet.has(String(t).toLowerCase()));
      const genreExists = CANONICAL_GENRES.some(g => g.id === enriched.genre_id);
      const secGenreExists =
        enriched.secondary_genre_id &&
        enriched.secondary_genre_id !== enriched.genre_id &&
        CANONICAL_GENRES.some(g => g.id === enriched.secondary_genre_id);

      const saved = {
        id: targetId,
        title: (enriched.title || 'Untitled Book').trim(),
        author: (enriched.author || 'Unknown Author').trim(),
        isbn: (enriched.isbn || '').trim(),
        publication_year: enriched.publication_year ?? null,
        genre_id: genreExists ? enriched.genre_id : 'fiction',
        secondary_genre_id: secGenreExists ? enriched.secondary_genre_id : null,
        tags: validTags.length ? validTags : ['Fiction'],
        description: enriched.description || '',
        cover_url: enriched.cover_url || '',
        published: true
      };

      if (!Array.isArray(state.customCatalogueBooks)) {
        state.customCatalogueBooks = [];
      }
      if (!state.customCatalogueBooks.some(b => b.id === saved.id)) {
        state.customCatalogueBooks.push(saved);
        writeState(state);
      }

      return {
        ...saved,
        genre_name: genreNameById(saved.genre_id),
        secondary_genre_name: saved.secondary_genre_id ? genreNameById(saved.secondary_genre_id) : ''
      };
    },

    async addBookToLibrary(bookId, status = 'Want to Read', bookData = null) {
      const cleanStatus = VALID_STATUSES.has(status) ? status : 'Want to Read';
      let state = readState();
      const user = requireUser(state);
      let book = getPublishedCatalogue(state).find(b => b.id === bookId);
      if (!book && (bookData || String(bookId).startsWith('ol-'))) {
        const source = bookData || await fetchWorldBookById(bookId);
        if (source) {
          await this.ensureCatalogueBook(source);
          state = readState();
          book = getPublishedCatalogue(state).find(b => b.id === bookId);
        }
      }
      if (!book) throw new Error('Book not found in ReadScape catalogue.');

      if (!state.userLibrary[user.id]) state.userLibrary[user.id] = {};
      const now = new Date().toISOString();
      const existing = state.userLibrary[user.id][bookId];

      state.userLibrary[user.id][bookId] = existing
        ? { ...existing, status: cleanStatus, updated_at: now }
        : {
            book_id: bookId,
            status: cleanStatus,
            rating: null,
            is_favourite: false,
            started_at: null,
            finished_at: null,
            created_at: now,
            updated_at: now
          };

      writeState(state);
      return state.userLibrary[user.id][bookId];
    },

    async getBookDetail(bookId) {
      const state = readState();
      const user = requireUser(state);
      let book = getPublishedCatalogue(state).find(b => b.id === bookId);
      if (!book && String(bookId).startsWith('ol-')) {
        book = await fetchWorldBookById(bookId);
      }
      if (!book) return null;

      const userLib = state.userLibrary[user.id] || {};
      const libraryEntry = userLib[bookId] || null;
      const notes = state.bookNotes[user.id]?.[bookId] ?? '';
      const quotes = state.bookQuotes[user.id]?.[bookId] ?? [];

      return {
        book,
        libraryEntry,
        tags: [...book.tags],
        notes,
        quotes: [...quotes]
      };
    },

    async updateLibraryBook(bookId, patch) {
      const state = readState();
      const user = requireUser(state);
      if (!state.userLibrary[user.id]?.[bookId]) {
        await this.addBookToLibrary(bookId, patch.status || 'Want to Read');
      }
      const nextState = readState();
      const current = nextState.userLibrary[user.id][bookId];
      const updated = {
        ...current,
        ...patch,
        updated_at: new Date().toISOString()
      };
      if (updated.status && !VALID_STATUSES.has(updated.status)) {
        updated.status = current.status;
      }
      nextState.userLibrary[user.id][bookId] = updated;
      writeState(nextState);
      return updated;
    },

    async saveBookNotes(bookId, content) {
      let state = readState();
      const user = requireUser(state);
      if (String(bookId).startsWith('ol-') && !getPublishedCatalogue(state).some(b => b.id === bookId)) {
        const externalBook = await fetchWorldBookById(bookId);
        if (externalBook) {
          await this.ensureCatalogueBook(externalBook);
          state = readState();
        }
      }
      if (!state.bookNotes[user.id]) state.bookNotes[user.id] = {};
      state.bookNotes[user.id][bookId] = content ?? '';
      writeState(state);
      return content ?? '';
    },

    async addBookQuote(bookId, { quote_text, page_number }) {
      const txt = (quote_text || '').trim();
      if (!txt) throw new Error('Quote text cannot be empty.');
      let state = readState();
      const user = requireUser(state);
      if (String(bookId).startsWith('ol-') && !getPublishedCatalogue(state).some(b => b.id === bookId)) {
        const externalBook = await fetchWorldBookById(bookId);
        if (externalBook) {
          await this.ensureCatalogueBook(externalBook);
          state = readState();
        }
      }
      if (!state.bookQuotes[user.id]) state.bookQuotes[user.id] = {};
      if (!state.bookQuotes[user.id][bookId]) state.bookQuotes[user.id][bookId] = [];
      const entry = {
        id: `q_${randomHex(6)}`,
        quote_text: txt,
        page_number: (page_number || '').trim() || null,
        created_at: new Date().toISOString()
      };
      state.bookQuotes[user.id][bookId].push(entry);
      writeState(state);
      return entry;
    },

    async deleteBookQuote(bookId, quoteId) {
      const state = readState();
      const user = requireUser(state);
      const list = state.bookQuotes[user.id]?.[bookId] || [];
      state.bookQuotes[user.id][bookId] = list.filter(q => q.id !== quoteId);
      writeState(state);
    },

    async getSimilarBooks(bookId) {
      const state = readState();
      const user = requireUser(state);
      const catalogue = getPublishedCatalogue();
      const source = catalogue.find(b => b.id === bookId);
      if (!source) return [];

      const sourceTags = new Set(source.tags);
      const dismissed = new Set(state.dismissedRecs[user.id]?.[bookId] || []);
      const userLib = state.userLibrary[user.id] || {};

      return catalogue
        .filter(candidate => candidate.id !== bookId && !dismissed.has(candidate.id))
        .map(candidate => {
          const samePrimary = candidate.genre_id === source.genre_id ? 5 : 0;
          const sameSecondary =
            source.secondary_genre_id &&
            (candidate.genre_id === source.secondary_genre_id ||
              candidate.secondary_genre_id === source.secondary_genre_id ||
              candidate.secondary_genre_id === source.genre_id)
              ? 3
              : 0;
          const matchingTags = candidate.tags.filter(t => sourceTags.has(t)).length;
          const score = samePrimary + sameSecondary + matchingTags;
          return {
            ...candidate,
            score,
            in_library: Boolean(userLib[candidate.id]),
            library_status: userLib[candidate.id]?.status || null
          };
        })
        .filter(item => item.score > 0)
        .sort((a, b) => b.score - a.score || a.title.localeCompare(b.title))
        .slice(0, 8);
    },

    async dismissSimilarBook(sourceBookId, recommendedBookId) {
      const state = readState();
      const user = requireUser(state);
      if (!state.dismissedRecs[user.id]) state.dismissedRecs[user.id] = {};
      if (!state.dismissedRecs[user.id][sourceBookId]) {
        state.dismissedRecs[user.id][sourceBookId] = [];
      }
      if (!state.dismissedRecs[user.id][sourceBookId].includes(recommendedBookId)) {
        state.dismissedRecs[user.id][sourceBookId].push(recommendedBookId);
      }
      writeState(state);
    },

    // =================================================================
    // Friends (Mutual Request & Read-Only Library Access)
    // =================================================================
    async listFriendships() {
      const state = readState();
      const user = requireUser(state);
      const profileById = new Map(
        Object.values(state.profiles).map(p => [p.id, p])
      );

      const friends = [];
      const incoming = [];
      const outgoing = [];

      for (const f of state.friendships) {
        if (f.requester_id !== user.id && f.addressee_id !== user.id) continue;
        const otherId = f.requester_id === user.id ? f.addressee_id : f.requester_id;
        const other = profileById.get(otherId) || { id: otherId, display_name: 'Reader', reader_code: '' };
        const record = {
          id: f.id,
          status: f.status,
          friend: {
            id: other.id,
            display_name: other.display_name,
            reader_code: other.reader_code || ''
          },
          created_at: f.created_at
        };

        if (f.status === 'accepted') friends.push(record);
        else if (f.status === 'pending' && f.addressee_id === user.id) incoming.push(record);
        else if (f.status === 'pending' && f.requester_id === user.id) outgoing.push(record);
      }

      return { friends, incoming, outgoing };
    },

    async sendFriendRequest(identifier) {
      const clean = (identifier || '').trim();
      if (!clean) throw new Error('Please enter an email or Reader Code.');
      const state = readState();
      const user = requireUser(state);

      const target = state.users.find(
        u =>
          u.email.toLowerCase() === clean.toLowerCase() ||
          (u.reader_code || '').toUpperCase() === clean.toUpperCase()
      );
      if (!target) {
        throw new Error('No reader found with that email or Reader Code.');
      }
      if (target.id === user.id) {
        throw new Error('You cannot send a friend request to yourself.');
      }

      const existing = state.friendships.find(
        f =>
          (f.requester_id === user.id && f.addressee_id === target.id) ||
          (f.requester_id === target.id && f.addressee_id === user.id)
      );
      if (existing && (existing.status === 'pending' || existing.status === 'accepted')) {
        throw new Error('A friend request or connection already exists.');
      }
      if (existing && existing.status === 'declined') {
        state.friendships = state.friendships.filter(f => f.id !== existing.id);
      }

      const now = new Date().toISOString();
      const row = {
        id: `fr_${randomHex(6)}`,
        requester_id: user.id,
        addressee_id: target.id,
        status: 'pending',
        created_at: now,
        updated_at: now
      };
      state.friendships.push(row);
      writeState(state);
      return row;
    },

    async respondFriendRequest(friendshipId, action) {
      if (!['accepted', 'declined'].includes(action)) {
        throw new Error('Invalid friend response.');
      }
      const state = readState();
      const user = requireUser(state);
      const row = state.friendships.find(f => f.id === friendshipId);
      if (!row || row.addressee_id !== user.id) {
        throw new Error('Friend request not found.');
      }
      row.status = action;
      row.updated_at = new Date().toISOString();
      writeState(state);
      return row;
    },

    async removeFriendship(friendshipId) {
      const state = readState();
      const user = requireUser(state);
      state.friendships = state.friendships.filter(
        f => !(f.id === friendshipId && (f.requester_id === user.id || f.addressee_id === user.id))
      );
      writeState(state);
    },

    async getFriendLibrary(friendUserId) {
      const state = readState();
      const user = requireUser(state);
      if (!areFriends(state, user.id, friendUserId)) {
        throw new Error('You can only view libraries of accepted friends.');
      }
      const friendProfile = state.profiles[friendUserId];
      if (!friendProfile) throw new Error('Friend profile not found.');

      const userLib = state.userLibrary[friendUserId] || {};
      const catalogueMap = new Map(getPublishedCatalogue().map(b => [b.id, b]));
      const books = Object.values(userLib)
        .map(entry => {
          const book = catalogueMap.get(entry.book_id);
          if (!book) return null;
          return {
            ...book,
            status: entry.status,
            rating: entry.rating,
            is_favourite: Boolean(entry.is_favourite),
            started_at: entry.started_at || '',
            finished_at: entry.finished_at || '',
            tags: [...book.tags],
            created_at: entry.created_at
          };
        })
        .filter(Boolean)
        .sort((a, b) => (b.created_at || '').localeCompare(a.created_at || ''));

      return {
        friend: {
          id: friendProfile.id,
          display_name: friendProfile.display_name,
          reader_code: friendProfile.reader_code || ''
        },
        books
      };
    },

    async getFriendBookDetail(friendUserId, bookId) {
      const state = readState();
      const user = requireUser(state);
      if (!areFriends(state, user.id, friendUserId)) {
        throw new Error('You can only view books of accepted friends.');
      }
      const friendProfile = state.profiles[friendUserId];
      const book = getPublishedCatalogue().find(b => b.id === bookId);
      if (!friendProfile || !book) return null;

      const libraryEntry = state.userLibrary[friendUserId]?.[bookId] || null;
      const notes = state.bookNotes[friendUserId]?.[bookId] ?? '';
      const quotes = state.bookQuotes[friendUserId]?.[bookId] ?? [];
      const inMyLibrary = Boolean(state.userLibrary[user.id]?.[bookId]);

      return {
        friend: {
          id: friendProfile.id,
          display_name: friendProfile.display_name
        },
        book,
        libraryEntry,
        tags: [...book.tags],
        notes,
        quotes: [...quotes],
        inMyLibrary
      };
    },

    // =================================================================
    // Reading Rooms (Book Clubs)
    // =================================================================
    async listReadingRooms() {
      const state = readState();
      const user = requireUser(state);
      const catalogueMap = new Map(getPublishedCatalogue().map(b => [b.id, b]));
      const profileMap = new Map(Object.values(state.profiles).map(p => [p.id, p]));

      return state.readingRooms
        .filter(room => {
          if (room.creator_id === user.id) return true;
          return state.readingRoomMembers.some(
            m => m.room_id === room.id && m.user_id === user.id && m.invite_status !== 'declined'
          );
        })
        .map(room => {
          const book = catalogueMap.get(room.book_id);
          const members = state.readingRoomMembers.filter(m => m.room_id === room.id && m.invite_status !== 'declined');
          const myMember = members.find(m => m.user_id === user.id) || null;
          const reviewCount = state.readingRoomReviews.filter(r => r.room_id === room.id).length;
          const creator = profileMap.get(room.creator_id);
          return {
            ...room,
            book,
            creator_name: creator?.display_name || 'Reader',
            my_invite_status: myMember?.invite_status || 'accepted',
            my_reading_status: myMember?.reading_status || 'Want to Read',
            member_count: members.filter(m => m.invite_status === 'accepted').length,
            review_count: reviewCount
          };
        })
        .sort((a, b) => (b.created_at || '').localeCompare(a.created_at || ''));
    },

    async createReadingRoom({ name, bookId, startDate, endDate, invitedFriendIds = [], bookData = null }) {
      const cleanName = (name || '').trim();
      if (!cleanName || !bookId || !startDate || !endDate) {
        throw new Error('Please enter a club name, book, start date, and target finish date.');
      }
      if (endDate < startDate) {
        throw new Error('End date cannot be earlier than start date.');
      }
      let state = readState();
      const user = requireUser(state);
      let book = getPublishedCatalogue(state).find(b => b.id === bookId);
      if (!book && (bookData || String(bookId).startsWith('ol-'))) {
        const source = bookData || await fetchWorldBookById(bookId);
        if (source) {
          await this.ensureCatalogueBook(source);
          state = readState();
          book = getPublishedCatalogue(state).find(b => b.id === bookId);
        }
      }
      if (!book) throw new Error('Selected book was not found in the ReadScape catalogue.');

      const now = new Date().toISOString();
      const room = {
        id: `room_${randomHex(6)}`,
        name: cleanName,
        book_id: bookId,
        creator_id: user.id,
        start_date: startDate,
        end_date: endDate,
        created_at: now,
        updated_at: now
      };
      state.readingRooms.push(room);

      const myLibStatus = state.userLibrary[user.id]?.[bookId]?.status || 'Want to Read';
      state.readingRoomMembers.push({
        room_id: room.id,
        user_id: user.id,
        invite_status: 'accepted',
        reading_status: myLibStatus,
        joined_at: now
      });

      for (const fid of Array.from(new Set(invitedFriendIds))) {
        if (fid !== user.id && areFriends(state, user.id, fid)) {
          state.readingRoomMembers.push({
            room_id: room.id,
            user_id: fid,
            invite_status: 'invited',
            reading_status: 'Want to Read',
            joined_at: now
          });
        }
      }

      writeState(state);
      return room;
    },

    async getReadingRoomDetail(roomId) {
      const state = readState();
      const user = requireUser(state);
      const room = state.readingRooms.find(r => r.id === roomId);
      if (!room) return null;

      const membersRaw = state.readingRoomMembers.filter(m => m.room_id === roomId);
      const myMember = membersRaw.find(m => m.user_id === user.id);
      if (room.creator_id !== user.id && (!myMember || myMember.invite_status === 'declined')) {
        throw new Error('You do not have access to this Reading Room.');
      }

      const book = getPublishedCatalogue().find(b => b.id === room.book_id);
      const profileMap = new Map(Object.values(state.profiles).map(p => [p.id, p]));
      const members = membersRaw
        .filter(m => m.invite_status !== 'declined')
        .map(m => ({
          ...m,
          display_name: profileMap.get(m.user_id)?.display_name || 'Reader',
          is_creator: m.user_id === room.creator_id
        }));

      const timeEnded = todayIsoDate() > room.end_date;
      const userFinished = myMember?.invite_status === 'accepted' && myMember?.reading_status === 'Finished';
      const reviewsUnlocked = Boolean(userFinished || (myMember?.invite_status === 'accepted' && timeEnded));
      const unlockReason = userFinished
        ? 'Unlocked because you finished the book.'
        : timeEnded
          ? 'Unlocked because the reading window has ended.'
          : 'Finish the book (or wait until the end date) to unlock and share Reading Room reviews.';

      const allRoomReviews = state.readingRoomReviews
        .filter(r => r.room_id === roomId)
        .map(r => ({
          ...r,
          author_name: profileMap.get(r.user_id)?.display_name || 'Reader'
        }))
        .sort((a, b) => (b.updated_at || '').localeCompare(a.updated_at || ''));

      const myReview = allRoomReviews.find(r => r.user_id === user.id) || null;
      const visibleReviews = reviewsUnlocked ? allRoomReviews : (myReview ? [myReview] : []);
      const myBookNotes = state.bookNotes[user.id]?.[room.book_id] || '';
      const myBookRating = state.userLibrary[user.id]?.[room.book_id]?.rating || null;

      return {
        room: {
          ...room,
          creator_name: profileMap.get(room.creator_id)?.display_name || 'Reader',
          is_creator: room.creator_id === user.id
        },
        book,
        members,
        myMember,
        reviewsUnlocked,
        unlockReason,
        totalReviewCount: allRoomReviews.length,
        reviews: visibleReviews,
        myReview,
        myBookNotes,
        myBookRating
      };
    },

    async respondRoomInvite(roomId, inviteStatus) {
      if (!['accepted', 'declined'].includes(inviteStatus)) throw new Error('Invalid status.');
      const state = readState();
      const user = requireUser(state);
      const member = state.readingRoomMembers.find(m => m.room_id === roomId && m.user_id === user.id);
      if (!member) throw new Error('Invitation not found.');
      member.invite_status = inviteStatus;
      writeState(state);
      return member;
    },

    async updateRoomReadingStatus(roomId, readingStatus) {
      if (!VALID_STATUSES.has(readingStatus)) throw new Error('Invalid reading status.');
      const state = readState();
      const user = requireUser(state);
      const member = state.readingRoomMembers.find(m => m.room_id === roomId && m.user_id === user.id);
      if (!member) throw new Error('Membership not found.');
      member.reading_status = readingStatus;
      member.invite_status = 'accepted';
      writeState(state);
      return member;
    },

    async inviteFriendToRoom(roomId, friendUserId) {
      const state = readState();
      const user = requireUser(state);
      const room = state.readingRooms.find(r => r.id === roomId);
      if (!room || room.creator_id !== user.id) {
        throw new Error('Only the room creator can invite friends.');
      }
      if (!areFriends(state, user.id, friendUserId)) {
        throw new Error('You can only invite accepted friends.');
      }
      const existing = state.readingRoomMembers.find(m => m.room_id === roomId && m.user_id === friendUserId);
      if (existing) {
        if (existing.invite_status === 'declined') existing.invite_status = 'invited';
      } else {
        state.readingRoomMembers.push({
          room_id: roomId,
          user_id: friendUserId,
          invite_status: 'invited',
          reading_status: 'Want to Read',
          joined_at: new Date().toISOString()
        });
      }
      writeState(state);
    },

    async saveRoomReview(roomId, { rating, review_text }) {
      const text = (review_text || '').trim();
      if (!text) throw new Error('Please write your review before sharing.');
      const state = readState();
      const user = requireUser(state);
      const room = state.readingRooms.find(r => r.id === roomId);
      const member = state.readingRoomMembers.find(m => m.room_id === roomId && m.user_id === user.id);
      if (!room || !member || member.invite_status !== 'accepted') {
        throw new Error('You must join this Reading Room first.');
      }
      const unlocked = member.reading_status === 'Finished' || todayIsoDate() > room.end_date;
      if (!unlocked) {
        throw new Error('Finish the book (or wait until the time frame ends) to share your Reading Room review.');
      }

      const now = new Date().toISOString();
      const existing = state.readingRoomReviews.find(r => r.room_id === roomId && r.user_id === user.id);
      if (existing) {
        existing.rating = rating || null;
        existing.review_text = text;
        existing.updated_at = now;
        writeState(state);
        return existing;
      }

      const entry = {
        id: `rev_${randomHex(6)}`,
        room_id: roomId,
        user_id: user.id,
        rating: rating || null,
        review_text: text,
        created_at: now,
        updated_at: now
      };
      state.readingRoomReviews.push(entry);
      writeState(state);
      return entry;
    }
  };
}
