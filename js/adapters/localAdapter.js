import { CANONICAL_GENRES, CANONICAL_TAGS, CATALOGUE_BOOKS } from '../catalogueSeed.js';

const STORAGE_KEY = 'readscape_v1_state';
const SESSION_KEY = 'readscape_v1_session';

const VALID_STATUSES = new Set(['Want to Read', 'Reading', 'Finished', 'Abandoned']);

function createEmptyState() {
  return {
    users: [], // { id, email, display_name, password_salt, password_hash, created_at }
    profiles: {}, // [userId]: { id, display_name, onboarding_completed, created_at, updated_at }
    userGenres: {}, // [userId]: string[]
    userLibrary: {}, // [userId]: { [bookId]: { book_id, status, rating, is_favourite, started_at, finished_at, created_at, updated_at } }
    userTags: {}, // [userId]: string[]
    userBookTags: {}, // [userId]: { [bookId]: string[] }
    bookNotes: {}, // [userId]: { [bookId]: string }
    bookQuotes: {}, // [userId]: { [bookId]: [{ id, quote_text, page_number, created_at }] }
    dismissedRecs: {} // [userId]: { [sourceBookId]: string[] }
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

async function hashPassword(password, salt) {
  const input = `${salt}:${password}`;
  if (globalThis.crypto?.subtle) {
    const encoded = new TextEncoder().encode(input);
    const digest = await crypto.subtle.digest('SHA-256', encoded);
    return Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, '0')).join('');
  }
  // Minimal deterministic non-plaintext fallback if SubtleCrypto is unavailable on non-HTTPS LAN origins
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
  return CANONICAL_GENRES.find(g => g.id === genreId)?.name || genreId;
}

function getPublishedCatalogue() {
  return CATALOGUE_BOOKS.filter(b => b.published).map(b => ({
    ...b,
    genre_name: genreNameById(b.genre_id)
  }));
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
  return user;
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
      const profile = state.profiles[user.id] || {
        id: user.id,
        display_name: user.display_name,
        onboarding_completed: false
      };
      return {
        user: { id: user.id, email: user.email, display_name: user.display_name },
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

      const user = {
        id,
        email: normalizedEmail,
        display_name: cleanName,
        password_salt: salt,
        password_hash: passwordHash,
        created_at: now
      };
      const profile = {
        id,
        display_name: cleanName,
        onboarding_completed: false,
        created_at: now,
        updated_at: now
      };

      state.users.push(user);
      state.profiles[id] = profile;
      state.userGenres[id] = [];
      state.userLibrary[id] = {};
      state.userTags[id] = [...CANONICAL_TAGS];
      writeState(state);
      writeSession({ userId: id, created_at: now });

      return {
        user: { id, email: normalizedEmail, display_name: cleanName },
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

      const profile = state.profiles[user.id] || {
        id: user.id,
        display_name: user.display_name,
        onboarding_completed: false
      };
      writeSession({ userId: user.id, created_at: new Date().toISOString() });

      return {
        user: { id: user.id, email: user.email, display_name: user.display_name },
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

      // Strictly deterministic: ONLY books whose genre matches user's selected genres
      return getPublishedCatalogue()
        .filter(book => selectedGenres.has(book.genre_id))
        .map(book => ({
          ...book,
          in_library: Boolean(userLib[book.id]),
          library_status: userLib[book.id]?.status || null
        }));
    },

    async searchCatalogue(query) {
      const state = readState();
      const user = requireUser(state);
      const userLib = state.userLibrary[user.id] || {};
      const q = (query || '').trim().toLowerCase();

      return getPublishedCatalogue()
        .filter(book => {
          if (!q) return true;
          return (
            book.title.toLowerCase().includes(q) ||
            book.author.toLowerCase().includes(q) ||
            (book.isbn || '').toLowerCase().includes(q) ||
            book.genre_name.toLowerCase().includes(q) ||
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
      const userBookTags = state.userBookTags[user.id] || {};
      const catalogueMap = new Map(getPublishedCatalogue().map(b => [b.id, b]));

      return Object.values(userLib)
        .map(entry => {
          const book = catalogueMap.get(entry.book_id);
          if (!book) return null;
          const tags = userBookTags[entry.book_id] ?? book.tags;
          return {
            ...book,
            status: entry.status,
            rating: entry.rating,
            is_favourite: Boolean(entry.is_favourite),
            started_at: entry.started_at || '',
            finished_at: entry.finished_at || '',
            tags: [...tags],
            created_at: entry.created_at
          };
        })
        .filter(Boolean)
        .sort((a, b) => (b.created_at || '').localeCompare(a.created_at || ''));
    },

    async listAllTags() {
      const state = readState();
      const user = requireUser(state);
      const custom = state.userTags[user.id] || [];
      return Array.from(new Set([...CANONICAL_TAGS, ...custom]));
    },

    async createUserTag(name) {
      const clean = (name || '').trim();
      if (!clean) return null;
      const state = readState();
      const user = requireUser(state);
      const existing = state.userTags[user.id] || [...CANONICAL_TAGS];
      const match = existing.find(t => t.toLowerCase() === clean.toLowerCase());
      if (match) return match;
      existing.push(clean);
      state.userTags[user.id] = existing;
      writeState(state);
      return clean;
    },

    async addBookToLibrary(bookId, status = 'Want to Read') {
      const cleanStatus = VALID_STATUSES.has(status) ? status : 'Want to Read';
      const state = readState();
      const user = requireUser(state);
      const book = getPublishedCatalogue().find(b => b.id === bookId);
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

      if (!state.userBookTags[user.id]) state.userBookTags[user.id] = {};
      if (!state.userBookTags[user.id][bookId]) {
        state.userBookTags[user.id][bookId] = [...book.tags];
      }

      writeState(state);
      return state.userLibrary[user.id][bookId];
    },

    async getBookDetail(bookId) {
      const state = readState();
      const user = requireUser(state);
      const book = getPublishedCatalogue().find(b => b.id === bookId);
      if (!book) return null;

      const userLib = state.userLibrary[user.id] || {};
      const libraryEntry = userLib[bookId] || null;
      const tags = (state.userBookTags[user.id]?.[bookId]) ?? [...book.tags];
      const notes = state.bookNotes[user.id]?.[bookId] ?? '';
      const quotes = state.bookQuotes[user.id]?.[bookId] ?? [];

      return {
        book,
        libraryEntry,
        tags: [...tags],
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

    async setUserBookTags(bookId, tagNames) {
      const state = readState();
      const user = requireUser(state);
      if (!state.userBookTags[user.id]) state.userBookTags[user.id] = {};
      const cleaned = Array.from(new Set(tagNames.map(t => t.trim()).filter(Boolean)));
      state.userBookTags[user.id][bookId] = cleaned;
      writeState(state);
      return cleaned;
    },

    async saveBookNotes(bookId, content) {
      const state = readState();
      const user = requireUser(state);
      if (!state.bookNotes[user.id]) state.bookNotes[user.id] = {};
      state.bookNotes[user.id][bookId] = content ?? '';
      writeState(state);
      return content ?? '';
    },

    async addBookQuote(bookId, { quote_text, page_number }) {
      const txt = (quote_text || '').trim();
      if (!txt) throw new Error('Quote text cannot be empty.');
      const state = readState();
      const user = requireUser(state);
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

      const userTags = new Set(state.userBookTags[user.id]?.[bookId] ?? source.tags);
      const dismissed = new Set(state.dismissedRecs[user.id]?.[bookId] || []);
      const userLib = state.userLibrary[user.id] || {};

      // Deterministic V1 scoring: same genre (+5) + common tag count (+1 each)
      return catalogue
        .filter(candidate => candidate.id !== bookId && !dismissed.has(candidate.id))
        .map(candidate => {
          const genreWeight = candidate.genre_id === source.genre_id ? 5 : 0;
          const matchingTags = candidate.tags.filter(t => userTags.has(t)).length;
          const score = genreWeight + matchingTags;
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
    }
  };
}
