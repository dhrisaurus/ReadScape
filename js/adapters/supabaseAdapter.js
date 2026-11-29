import { createClient } from 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm';
import { CANONICAL_GENRES, CANONICAL_TAGS, GENRE_COMBOS } from '../catalogueSeed.js';
import {
  enrichWorldBookDetails,
  fetchWorldBookById,
  sanitizeExternalBookId,
  searchWorldCatalogue
} from '../openLibrarySearch.js';

const VALID_STATUSES = new Set(['Want to Read', 'Reading', 'Finished', 'Abandoned']);

function mapCatalogueBook(row, genreMap = null) {
  const tags = (row.catalogue_book_tags || [])
    .map(item => item.tags?.name)
    .filter(Boolean);
  const secName =
    row.secondary_genre_id && genreMap
      ? genreMap.get(row.secondary_genre_id) || row.secondary_genre_id
      : '';
  return {
    id: row.id,
    title: row.title,
    author: row.author,
    isbn: row.isbn || '',
    description: row.description || '',
    publication_year: row.publication_year,
    cover_url: row.cover_url || '',
    genre_id: row.genre_id,
    secondary_genre_id: row.secondary_genre_id || null,
    genre_name: row.genres?.name || (genreMap?.get(row.genre_id)) || row.genre_id,
    secondary_genre_name: secName,
    tags,
    published: Boolean(row.published)
  };
}

function todayIsoDate() {
  return new Date().toISOString().slice(0, 10);
}

export function createSupabaseAdapter({ url, anonKey }) {
  const supabase = createClient(url, anonKey, {
    auth: {
      persistSession: true,
      autoRefreshToken: true,
      detectSessionInUrl: true
    }
  });

  async function requireAuthUser() {
    const { data, error } = await supabase.auth.getUser();
    if (error || !data?.user) {
      throw new Error('Authentication required.');
    }
    return data.user;
  }

  async function getGenreMap() {
    const { data } = await supabase.from('genres').select('id, name');
    return new Map((data || []).map(g => [g.id, g.name]));
  }

  async function fetchAllPublishedCatalogue(orderByTitle = false) {
    const pageSize = 1000;
    const allRows = [];
    for (let from = 0; ; from += pageSize) {
      let query = supabase
        .from('catalogue_books')
        .select('*, genres!catalogue_books_genre_id_fkey(name), catalogue_book_tags(tags(name))')
        .eq('published', true);
      if (orderByTitle) {
        query = query.order('title', { ascending: true });
      }
      const { data, error } = await query.range(from, from + pageSize - 1);
      if (error) throw error;
      if (!data || data.length === 0) break;
      allRows.push(...data);
      if (data.length < pageSize) break;
    }
    return allRows;
  }

  async function ensureProfile(user) {
    const { data: existing, error } = await supabase
      .from('profiles')
      .select('id, display_name, email, reader_code, onboarding_completed, created_at')
      .eq('id', user.id)
      .maybeSingle();

    if (error) throw error;
    if (existing) return existing;

    const fallbackName =
      user.user_metadata?.display_name ||
      user.user_metadata?.full_name ||
      (user.email ? user.email.split('@')[0] : 'Reader');
    const fallbackCode = `RS-${crypto.randomUUID().replace(/-/g, '').slice(0, 6).toUpperCase()}`;

    const { data: created, error: insertError } = await supabase
      .from('profiles')
      .insert({
        id: user.id,
        display_name: fallbackName,
        email: user.email?.toLowerCase(),
        reader_code: fallbackCode,
        onboarding_completed: false
      })
      .select('id, display_name, email, reader_code, onboarding_completed, created_at')
      .single();

    if (insertError) throw insertError;
    return created;
  }

  return {
    mode: 'supabase',

    async getSession() {
      const { data: sessionData, error } = await supabase.auth.getSession();
      if (error || !sessionData?.session?.user) return null;
      const user = sessionData.session.user;
      const profile = await ensureProfile(user);
      return {
        user: {
          id: user.id,
          email: user.email,
          display_name: profile.display_name,
          reader_code: profile.reader_code || ''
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
      const cleanName = displayName.trim();
      const cleanEmail = email.trim().toLowerCase();
      if (!cleanName || !cleanEmail || !password) {
        throw new Error('Please complete all fields to create your account.');
      }
      if (password.length < 6) {
        throw new Error('Password must be at least 6 characters.');
      }

      const { data, error } = await supabase.auth.signUp({
        email: cleanEmail,
        password,
        options: { data: { display_name: cleanName } }
      });
      if (error) throw new Error(error.message);

      if (!data.session) {
        return { user: data.user, profile: null, emailConfirmationRequired: true };
      }

      const profile = await ensureProfile(data.user);
      return {
        user: {
          id: data.user.id,
          email: data.user.email,
          display_name: profile.display_name,
          reader_code: profile.reader_code || ''
        },
        profile,
        emailConfirmationRequired: false
      };
    },

    async signIn({ email, password }) {
      const cleanEmail = email.trim().toLowerCase();
      if (!cleanEmail || !password) {
        throw new Error('Please enter your email and password.');
      }
      const { data, error } = await supabase.auth.signInWithPassword({ email: cleanEmail, password });
      if (error) throw new Error(error.message);
      const profile = await ensureProfile(data.user);
      return {
        user: {
          id: data.user.id,
          email: data.user.email,
          display_name: profile.display_name,
          reader_code: profile.reader_code || ''
        },
        profile
      };
    },

    async signInWithGoogle() {
      const redirectTo = new URL('../index.html', window.location.href).href;
      const { error } = await supabase.auth.signInWithOAuth({
        provider: 'google',
        options: { redirectTo }
      });
      if (error) throw new Error(error.message);
    },

    async sendPasswordReset(email) {
      const cleanEmail = email.trim().toLowerCase();
      if (!cleanEmail) throw new Error('Please enter your email address.');
      const redirectTo = new URL('../login/Login.html', window.location.href).href;
      const { error } = await supabase.auth.resetPasswordForEmail(cleanEmail, { redirectTo });
      if (error) throw new Error(error.message);
      return `If an account exists for ${cleanEmail}, a reset link has been sent.`;
    },

    async signOut() {
      const { error } = await supabase.auth.signOut();
      if (error) throw new Error(error.message);
    },

    async listGenres() {
      const { data, error } = await supabase
        .from('genres')
        .select('id, name, sort_order')
        .order('sort_order', { ascending: true });
      if (error) throw error;
      return data || [];
    },

    async getUserGenres() {
      const user = await requireAuthUser();
      const { data, error } = await supabase
        .from('user_genres')
        .select('genre_id')
        .eq('user_id', user.id);
      if (error) throw error;
      return (data || []).map(r => r.genre_id);
    },

    async saveOnboardingGenres(genreIds) {
      const uniqueIds = Array.from(new Set(genreIds));
      if (uniqueIds.length < 3) throw new Error('Please select at least 3 genres.');
      const user = await requireAuthUser();

      const { error: delError } = await supabase.from('user_genres').delete().eq('user_id', user.id);
      if (delError) throw delError;

      const { error: insError } = await supabase
        .from('user_genres')
        .insert(uniqueIds.map(genre_id => ({ user_id: user.id, genre_id })));
      if (insError) throw insError;

      const { error: profError } = await supabase
        .from('profiles')
        .update({ onboarding_completed: true })
        .eq('id', user.id);
      if (profError) throw profError;

      return uniqueIds;
    },

    async getInitialGenreRecommendations() {
      const user = await requireAuthUser();
      const selectedList = await this.getUserGenres();
      if (selectedList.length === 0) return [];
      const selectedGenres = new Set(selectedList);

      const activeCombos = GENRE_COMBOS.filter(c =>
        c.genres.every(g => selectedGenres.has(g))
      );
      const activeComboTags = new Set(activeCombos.map(c => c.tag));

      const [genreMap, catalogueRows, libRes] = await Promise.all([
        getGenreMap(),
        fetchAllPublishedCatalogue(false),
        supabase
          .from('user_library_books')
          .select('book_id, status')
          .eq('user_id', user.id)
      ]);
      if (libRes.error) throw libRes.error;

      const libMap = new Map((libRes.data || []).map(r => [r.book_id, r.status]));
      return catalogueRows
        .map(row => mapCatalogueBook(row, genreMap))
        .map(book => {
          const matchesPrimary = selectedGenres.has(book.genre_id);
          const matchesSecondary = Boolean(book.secondary_genre_id && selectedGenres.has(book.secondary_genre_id));
          const matchedCombos = activeCombos.filter(
            c =>
              book.tags.includes(c.tag) ||
              (c.genres.includes(book.genre_id) && book.secondary_genre_id && c.genres.includes(book.secondary_genre_id))
          );
          const comboTagMatch = book.tags.some(t => activeComboTags.has(t));
          if (!matchesPrimary && !matchesSecondary && !comboTagMatch) return null;

          const score =
            (matchesPrimary ? 10 : 0) +
            (matchesSecondary ? 8 : 0) +
            matchedCombos.length * 6;

          return {
            ...book,
            score,
            combo_label: matchedCombos.map(c => c.label).join(' · '),
            in_library: libMap.has(book.id),
            library_status: libMap.get(book.id) || null
          };
        })
        .filter(Boolean)
        .sort((a, b) => b.score - a.score || a.title.localeCompare(b.title));
    },

    async searchCatalogue(query, { subgenre = '' } = {}) {
      const user = await requireAuthUser();
      const [genreMap, catalogueRows, libRes] = await Promise.all([
        getGenreMap(),
        fetchAllPublishedCatalogue(true),
        supabase
          .from('user_library_books')
          .select('book_id, status')
          .eq('user_id', user.id)
      ]);
      if (libRes.error) throw libRes.error;

      const libMap = new Map((libRes.data || []).map(r => [r.book_id, r.status]));
      const q = (query || '').trim().toLowerCase();
      const sg = (subgenre || '').trim().toLowerCase();

      return catalogueRows
        .map(row => mapCatalogueBook(row, genreMap))
        .filter(book => {
          if (sg && !book.tags.some(t => t.toLowerCase() === sg)) return false;
          if (!q) return true;
          return (
            book.title.toLowerCase().includes(q) ||
            book.author.toLowerCase().includes(q) ||
            book.isbn.toLowerCase().includes(q) ||
            book.genre_name.toLowerCase().includes(q) ||
            book.secondary_genre_name.toLowerCase().includes(q) ||
            book.tags.some(t => t.toLowerCase().includes(q))
          );
        })
        .map(book => ({
          ...book,
          in_library: libMap.has(book.id),
          library_status: libMap.get(book.id) || null
        }));
    },

    async searchWorld(query, { subgenre = '', limit = 15, signal } = {}) {
      const user = await requireAuthUser();
      const [existingRes, libRes] = await Promise.all([
        supabase.from('catalogue_books').select('id, title, author').eq('published', true),
        supabase.from('user_library_books').select('book_id, status').eq('user_id', user.id)
      ]);
      const excludeBooks = existingRes.data || [];
      const libMap = new Map((libRes.data || []).map(r => [r.book_id, r.status]));
      const books = await searchWorldCatalogue(query, {
        limit,
        excludeBooks,
        subgenre,
        signal
      });
      return books.map(book => ({
        ...book,
        in_library: libMap.has(book.id),
        library_status: libMap.get(book.id) || null
      }));
    },

    async ensureCatalogueBook(bookInput) {
      await requireAuthUser();
      const targetId = bookInput?.id || sanitizeExternalBookId(bookInput?.openlibrary_key);
      if (!targetId) throw new Error('Invalid book metadata.');

      const { data: existing } = await supabase
        .from('catalogue_books')
        .select('*, genres!catalogue_books_genre_id_fkey(name), catalogue_book_tags(tags(name))')
        .eq('id', targetId)
        .maybeSingle();

      if (existing) {
        const genreMap = await getGenreMap();
        return mapCatalogueBook(existing, genreMap);
      }

      const enriched = await enrichWorldBookDetails({ ...bookInput, id: targetId });
      const canonicalTagSet = new Set(CANONICAL_TAGS.map(t => t.toLowerCase()));
      const validTags = (enriched.tags || []).filter(t => canonicalTagSet.has(String(t).toLowerCase()));
      const genreId = CANONICAL_GENRES.some(g => g.id === enriched.genre_id) ? enriched.genre_id : 'fiction';
      const secGenreId =
        enriched.secondary_genre_id &&
        enriched.secondary_genre_id !== genreId &&
        CANONICAL_GENRES.some(g => g.id === enriched.secondary_genre_id)
          ? enriched.secondary_genre_id
          : null;

      const { error } = await supabase.rpc('import_catalogue_book', {
        p_id: targetId,
        p_title: (enriched.title || 'Untitled Book').trim(),
        p_author: (enriched.author || 'Unknown Author').trim(),
        p_isbn: (enriched.isbn || '').trim(),
        p_publication_year: enriched.publication_year ?? null,
        p_genre_id: genreId,
        p_secondary_genre_id: secGenreId,
        p_description: enriched.description || '',
        p_cover_url: enriched.cover_url || '',
        p_tags: validTags.length ? validTags : ['Fiction']
      });
      if (error) throw new Error(error.message);

      const { data: savedRow } = await supabase
        .from('catalogue_books')
        .select('*, genres!catalogue_books_genre_id_fkey(name), catalogue_book_tags(tags(name))')
        .eq('id', targetId)
        .maybeSingle();
      if (savedRow) {
        const genreMap = await getGenreMap();
        return mapCatalogueBook(savedRow, genreMap);
      }
      return {
        ...enriched,
        id: targetId,
        genre_id: genreId,
        secondary_genre_id: secGenreId,
        tags: validTags.length ? validTags : ['Fiction']
      };
    },

    async listLibraryBooks() {
      const user = await requireAuthUser();
      const [genreMap, libRes] = await Promise.all([
        getGenreMap(),
        supabase
          .from('user_library_books')
          .select('book_id, status, rating, is_favourite, started_at, finished_at, created_at, catalogue_books(*, genres!catalogue_books_genre_id_fkey(name), catalogue_book_tags(tags(name)))')
          .eq('user_id', user.id)
          .order('created_at', { ascending: false })
      ]);
      if (libRes.error) throw libRes.error;

      return (libRes.data || [])
        .filter(r => r.catalogue_books)
        .map(r => {
          const book = mapCatalogueBook(r.catalogue_books, genreMap);
          return {
            ...book,
            status: r.status,
            rating: r.rating,
            is_favourite: Boolean(r.is_favourite),
            started_at: r.started_at || '',
            finished_at: r.finished_at || '',
            tags: [...book.tags],
            created_at: r.created_at
          };
        });
    },

    async listAllTags() {
      const { data, error } = await supabase
        .from('tags')
        .select('name')
        .is('created_by', null)
        .order('name', { ascending: true });
      if (error) throw error;
      return Array.from(new Set((data || []).map(r => r.name)));
    },

    async addBookToLibrary(bookId, status = 'Want to Read', bookData = null) {
      const cleanStatus = VALID_STATUSES.has(status) ? status : 'Want to Read';
      const user = await requireAuthUser();
      if (bookData || String(bookId).startsWith('ol-')) {
        const source = bookData || await fetchWorldBookById(bookId);
        if (source) {
          await this.ensureCatalogueBook(source);
        }
      }

      const { data: existing, error: fetchErr } = await supabase
        .from('user_library_books')
        .select('*')
        .eq('user_id', user.id)
        .eq('book_id', bookId)
        .maybeSingle();
      if (fetchErr) throw fetchErr;

      if (existing) {
        const { data: updated, error: updErr } = await supabase
          .from('user_library_books')
          .update({ status: cleanStatus })
          .eq('id', existing.id)
          .select('*')
          .single();
        if (updErr) throw updErr;
        return updated;
      }

      const { data: inserted, error: insErr } = await supabase
        .from('user_library_books')
        .insert({
          user_id: user.id,
          book_id: bookId,
          status: cleanStatus,
          rating: null,
          is_favourite: false
        })
        .select('*')
        .single();
      if (insErr) throw insErr;
      return inserted;
    },

    async getBookDetail(bookId) {
      const user = await requireAuthUser();
      const [genreMap, bookRes, libRes, noteRes, quoteRes] = await Promise.all([
        getGenreMap(),
        supabase
          .from('catalogue_books')
          .select('*, genres!catalogue_books_genre_id_fkey(name), catalogue_book_tags(tags(name))')
          .eq('id', bookId)
          .eq('published', true)
          .maybeSingle(),
        supabase
          .from('user_library_books')
          .select('*')
          .eq('user_id', user.id)
          .eq('book_id', bookId)
          .maybeSingle(),
        supabase
          .from('book_notes')
          .select('content')
          .eq('user_id', user.id)
          .eq('book_id', bookId)
          .maybeSingle(),
        supabase
          .from('book_quotes')
          .select('id, quote_text, page_number, created_at')
          .eq('user_id', user.id)
          .eq('book_id', bookId)
          .order('created_at', { ascending: true })
      ]);

      if (bookRes.error) throw bookRes.error;
      if (!bookRes.data && String(bookId).startsWith('ol-')) {
        const externalBook = await fetchWorldBookById(bookId);
        if (!externalBook) return null;
        return {
          book: externalBook,
          libraryEntry: null,
          tags: [...externalBook.tags],
          notes: '',
          quotes: []
        };
      }
      if (!bookRes.data) return null;
      if (libRes.error) throw libRes.error;
      if (noteRes.error) throw noteRes.error;
      if (quoteRes.error) throw quoteRes.error;

      const book = mapCatalogueBook(bookRes.data, genreMap);
      return {
        book,
        libraryEntry: libRes.data || null,
        tags: [...book.tags],
        notes: noteRes.data?.content || '',
        quotes: quoteRes.data || []
      };
    },

    async updateLibraryBook(bookId, patch) {
      const user = await requireAuthUser();
      const { data: existing } = await supabase
        .from('user_library_books')
        .select('id')
        .eq('user_id', user.id)
        .eq('book_id', bookId)
        .maybeSingle();

      if (!existing) {
        await this.addBookToLibrary(bookId, patch.status || 'Want to Read');
      }

      const safePatch = {};
      if (patch.status && VALID_STATUSES.has(patch.status)) safePatch.status = patch.status;
      if ('rating' in patch) safePatch.rating = patch.rating || null;
      if ('is_favourite' in patch) safePatch.is_favourite = Boolean(patch.is_favourite);
      if ('started_at' in patch) safePatch.started_at = patch.started_at || null;
      if ('finished_at' in patch) safePatch.finished_at = patch.finished_at || null;

      const { data, error } = await supabase
        .from('user_library_books')
        .update(safePatch)
        .eq('user_id', user.id)
        .eq('book_id', bookId)
        .select('*')
        .single();
      if (error) throw error;
      return data;
    },

    async saveBookNotes(bookId, content) {
      const user = await requireAuthUser();
      if (String(bookId).startsWith('ol-')) {
        const externalBook = await fetchWorldBookById(bookId);
        if (externalBook) await this.ensureCatalogueBook(externalBook);
      }
      const { error } = await supabase
        .from('book_notes')
        .upsert(
          { user_id: user.id, book_id: bookId, content: content ?? '' },
          { onConflict: 'user_id,book_id' }
        );
      if (error) throw error;
      return content ?? '';
    },

    async addBookQuote(bookId, { quote_text, page_number }) {
      const txt = (quote_text || '').trim();
      if (!txt) throw new Error('Quote text cannot be empty.');
      const user = await requireAuthUser();
      if (String(bookId).startsWith('ol-')) {
        const externalBook = await fetchWorldBookById(bookId);
        if (externalBook) await this.ensureCatalogueBook(externalBook);
      }
      const { data, error } = await supabase
        .from('book_quotes')
        .insert({
          user_id: user.id,
          book_id: bookId,
          quote_text: txt,
          page_number: (page_number || '').trim() || null
        })
        .select('id, quote_text, page_number, created_at')
        .single();
      if (error) throw error;
      return data;
    },

    async deleteBookQuote(_bookId, quoteId) {
      const user = await requireAuthUser();
      const { error } = await supabase
        .from('book_quotes')
        .delete()
        .eq('id', quoteId)
        .eq('user_id', user.id);
      if (error) throw error;
    },

    async getSimilarBooks(bookId) {
      const user = await requireAuthUser();
      const [genreMap, catalogueRows, dismissedRes, libRes] = await Promise.all([
        getGenreMap(),
        fetchAllPublishedCatalogue(false),
        supabase
          .from('dismissed_recommendations')
          .select('recommended_book_id')
          .eq('user_id', user.id)
          .eq('source_book_id', bookId),
        supabase
          .from('user_library_books')
          .select('book_id, status')
          .eq('user_id', user.id)
      ]);

      if (dismissedRes.error) throw dismissedRes.error;
      if (libRes.error) throw libRes.error;

      const catalogue = catalogueRows.map(row => mapCatalogueBook(row, genreMap));
      const source = catalogue.find(b => b.id === bookId);
      if (!source) return [];

      const sourceTagSet = new Set(source.tags);
      const dismissed = new Set((dismissedRes.data || []).map(r => r.recommended_book_id));
      const libMap = new Map((libRes.data || []).map(r => [r.book_id, r.status]));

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
          const matchingTags = candidate.tags.filter(t => sourceTagSet.has(t)).length;
          const score = samePrimary + sameSecondary + matchingTags;
          return {
            ...candidate,
            score,
            in_library: libMap.has(candidate.id),
            library_status: libMap.get(candidate.id) || null
          };
        })
        .filter(item => item.score > 0)
        .sort((a, b) => b.score - a.score || a.title.localeCompare(b.title))
        .slice(0, 8);
    },

    async dismissSimilarBook(sourceBookId, recommendedBookId) {
      const user = await requireAuthUser();
      const { error } = await supabase
        .from('dismissed_recommendations')
        .upsert(
          { user_id: user.id, source_book_id: sourceBookId, recommended_book_id: recommendedBookId },
          { onConflict: 'user_id,source_book_id,recommended_book_id' }
        );
      if (error) throw error;
    },

    // =================================================================
    // Friends (Mutual Request & Read-Only Library Access)
    // =================================================================
    async listFriendships() {
      const user = await requireAuthUser();
      const { data: rows, error } = await supabase
        .from('friendships')
        .select('id, requester_id, addressee_id, status, created_at');
      if (error) throw error;

      const otherIds = Array.from(
        new Set(
          (rows || []).map(r => (r.requester_id === user.id ? r.addressee_id : r.requester_id))
        )
      );
      let profileMap = new Map();
      if (otherIds.length > 0) {
        const { data: profs } = await supabase
          .from('profiles')
          .select('id, display_name, reader_code')
          .in('id', otherIds);
        profileMap = new Map((profs || []).map(p => [p.id, p]));
      }

      const friends = [];
      const incoming = [];
      const outgoing = [];

      for (const f of rows || []) {
        const otherId = f.requester_id === user.id ? f.addressee_id : f.requester_id;
        const other = profileMap.get(otherId) || { id: otherId, display_name: 'Reader', reader_code: '' };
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
      const { data, error } = await supabase.rpc('send_friend_request', {
        identifier: (identifier || '').trim()
      });
      if (error) throw new Error(error.message);
      return data;
    },

    async respondFriendRequest(friendshipId, action) {
      const { data, error } = await supabase
        .from('friendships')
        .update({ status: action })
        .eq('id', friendshipId)
        .select('*')
        .single();
      if (error) throw new Error(error.message);
      return data;
    },

    async removeFriendship(friendshipId) {
      const { error } = await supabase.from('friendships').delete().eq('id', friendshipId);
      if (error) throw new Error(error.message);
    },

    async getFriendLibrary(friendUserId) {
      await requireAuthUser();
      const [genreMap, profRes, libRes] = await Promise.all([
        getGenreMap(),
        supabase.from('profiles').select('id, display_name, reader_code').eq('id', friendUserId).single(),
        supabase
          .from('user_library_books')
          .select('book_id, status, rating, is_favourite, started_at, finished_at, created_at, catalogue_books(*, genres!catalogue_books_genre_id_fkey(name), catalogue_book_tags(tags(name)))')
          .eq('user_id', friendUserId)
          .order('created_at', { ascending: false })
      ]);
      if (profRes.error) throw profRes.error;
      if (libRes.error) throw libRes.error;

      return {
        friend: profRes.data,
        books: (libRes.data || [])
          .filter(r => r.catalogue_books)
          .map(r => ({
            ...mapCatalogueBook(r.catalogue_books, genreMap),
            status: r.status,
            rating: r.rating,
            is_favourite: Boolean(r.is_favourite),
            started_at: r.started_at || '',
            finished_at: r.finished_at || '',
            tags: mapCatalogueBook(r.catalogue_books, genreMap).tags,
            created_at: r.created_at
          }))
      };
    },

    async getFriendBookDetail(friendUserId, bookId) {
      const user = await requireAuthUser();
      const [genreMap, profRes, bookRes, libRes, noteRes, quoteRes, myLibRes] = await Promise.all([
        getGenreMap(),
        supabase.from('profiles').select('id, display_name').eq('id', friendUserId).single(),
        supabase
          .from('catalogue_books')
          .select('*, genres!catalogue_books_genre_id_fkey(name), catalogue_book_tags(tags(name))')
          .eq('id', bookId)
          .eq('published', true)
          .maybeSingle(),
        supabase
          .from('user_library_books')
          .select('*')
          .eq('user_id', friendUserId)
          .eq('book_id', bookId)
          .maybeSingle(),
        supabase
          .from('book_notes')
          .select('content')
          .eq('user_id', friendUserId)
          .eq('book_id', bookId)
          .maybeSingle(),
        supabase
          .from('book_quotes')
          .select('id, quote_text, page_number, created_at')
          .eq('user_id', friendUserId)
          .eq('book_id', bookId)
          .order('created_at', { ascending: true }),
        supabase
          .from('user_library_books')
          .select('book_id')
          .eq('user_id', user.id)
          .eq('book_id', bookId)
          .maybeSingle()
      ]);

      if (profRes.error || !bookRes.data) return null;
      const book = mapCatalogueBook(bookRes.data, genreMap);
      return {
        friend: profRes.data,
        book,
        libraryEntry: libRes.data || null,
        tags: [...book.tags],
        notes: noteRes.data?.content || '',
        quotes: quoteRes.data || [],
        inMyLibrary: Boolean(myLibRes.data)
      };
    },

    // =================================================================
    // Reading Rooms (Book Clubs)
    // =================================================================
    async listReadingRooms() {
      const user = await requireAuthUser();
      const [genreMap, roomsRes] = await Promise.all([
        getGenreMap(),
        supabase
          .from('reading_rooms')
          .select('*, catalogue_books(*, genres!catalogue_books_genre_id_fkey(name), catalogue_book_tags(tags(name))), reading_room_members(user_id, invite_status, reading_status)')
          .order('created_at', { ascending: false })
      ]);
      if (roomsRes.error) throw roomsRes.error;

      return (roomsRes.data || [])
        .filter(r => {
          const mine = (r.reading_room_members || []).find(m => m.user_id === user.id);
          return r.creator_id === user.id || (mine && mine.invite_status !== 'declined');
        })
        .map(r => {
          const members = (r.reading_room_members || []).filter(m => m.invite_status !== 'declined');
          const mine = members.find(m => m.user_id === user.id);
          return {
            ...r,
            book: r.catalogue_books ? mapCatalogueBook(r.catalogue_books, genreMap) : null,
            my_invite_status: mine?.invite_status || 'accepted',
            my_reading_status: mine?.reading_status || 'Want to Read',
            member_count: members.filter(m => m.invite_status === 'accepted').length
          };
        });
    },

    async createReadingRoom({ name, bookId, startDate, endDate, invitedFriendIds = [], bookData = null }) {
      const user = await requireAuthUser();
      if (bookData || String(bookId).startsWith('ol-')) {
        const source = bookData || await fetchWorldBookById(bookId);
        if (source) {
          await this.ensureCatalogueBook(source);
        }
      }
      const { data: room, error } = await supabase
        .from('reading_rooms')
        .insert({
          name: name.trim(),
          book_id: bookId,
          creator_id: user.id,
          start_date: startDate,
          end_date: endDate
        })
        .select('*')
        .single();
      if (error) throw new Error(error.message);

      const members = [{ room_id: room.id, user_id: user.id, invite_status: 'accepted', reading_status: 'Want to Read' }];
      for (const fid of Array.from(new Set(invitedFriendIds))) {
        if (fid !== user.id) {
          members.push({ room_id: room.id, user_id: fid, invite_status: 'invited', reading_status: 'Want to Read' });
        }
      }
      const { error: memErr } = await supabase.from('reading_room_members').insert(members);
      if (memErr) throw new Error(memErr.message);

      return room;
    },

    async getReadingRoomDetail(roomId) {
      const user = await requireAuthUser();
      const [genreMap, roomRes, membersRes, reviewsRes] = await Promise.all([
        getGenreMap(),
        supabase
          .from('reading_rooms')
          .select('*, catalogue_books(*, genres!catalogue_books_genre_id_fkey(name), catalogue_book_tags(tags(name)))')
          .eq('id', roomId)
          .maybeSingle(),
        supabase
          .from('reading_room_members')
          .select('room_id, user_id, invite_status, reading_status, joined_at')
          .eq('room_id', roomId),
        supabase
          .from('reading_room_reviews')
          .select('*')
          .eq('room_id', roomId)
          .order('updated_at', { ascending: false })
      ]);

      if (roomRes.error) throw roomRes.error;
      if (!roomRes.data) return null;
      if (membersRes.error) throw membersRes.error;
      if (reviewsRes.error) throw reviewsRes.error;

      const room = roomRes.data;
      const memberIds = Array.from(new Set([room.creator_id, ...(membersRes.data || []).map(m => m.user_id)]));
      const { data: profs } = await supabase.from('profiles').select('id, display_name').in('id', memberIds);
      const profMap = new Map((profs || []).map(p => [p.id, p.display_name]));

      const members = (membersRes.data || [])
        .filter(m => m.invite_status !== 'declined')
        .map(m => ({
          ...m,
          display_name: profMap.get(m.user_id) || 'Reader',
          is_creator: m.user_id === room.creator_id
        }));
      const myMember = members.find(m => m.user_id === user.id) || null;
      const timeEnded = todayIsoDate() > room.end_date;
      const userFinished = myMember?.invite_status === 'accepted' && myMember?.reading_status === 'Finished';
      const reviewsUnlocked = Boolean(userFinished || (myMember?.invite_status === 'accepted' && timeEnded));
      const unlockReason = userFinished
        ? 'Unlocked because you finished the book.'
        : timeEnded
          ? 'Unlocked because the reading window has ended.'
          : 'Finish the book (or wait until the end date) to unlock and share Reading Room reviews.';

      const reviews = (reviewsRes.data || []).map(r => ({
        ...r,
        author_name: profMap.get(r.user_id) || 'Reader'
      }));
      const myReview = reviews.find(r => r.user_id === user.id) || null;

      const [myNoteRes, myLibRes] = await Promise.all([
        supabase.from('book_notes').select('content').eq('user_id', user.id).eq('book_id', room.book_id).maybeSingle(),
        supabase.from('user_library_books').select('rating').eq('user_id', user.id).eq('book_id', room.book_id).maybeSingle()
      ]);

      return {
        room: { ...room, creator_name: profMap.get(room.creator_id) || 'Reader', is_creator: room.creator_id === user.id },
        book: room.catalogue_books ? mapCatalogueBook(room.catalogue_books, genreMap) : null,
        members,
        myMember,
        reviewsUnlocked,
        unlockReason,
        totalReviewCount: reviews.length,
        reviews,
        myReview,
        myBookNotes: myNoteRes.data?.content || '',
        myBookRating: myLibRes.data?.rating || null
      };
    },

    async respondRoomInvite(roomId, inviteStatus) {
      const user = await requireAuthUser();
      const { data, error } = await supabase
        .from('reading_room_members')
        .update({ invite_status: inviteStatus })
        .eq('room_id', roomId)
        .eq('user_id', user.id)
        .select('*')
        .single();
      if (error) throw new Error(error.message);
      return data;
    },

    async updateRoomReadingStatus(roomId, readingStatus) {
      const user = await requireAuthUser();
      const { data, error } = await supabase
        .from('reading_room_members')
        .update({ reading_status: readingStatus, invite_status: 'accepted' })
        .eq('room_id', roomId)
        .eq('user_id', user.id)
        .select('*')
        .single();
      if (error) throw new Error(error.message);
      return data;
    },

    async inviteFriendToRoom(roomId, friendUserId) {
      const { error } = await supabase
        .from('reading_room_members')
        .upsert(
          { room_id: roomId, user_id: friendUserId, invite_status: 'invited', reading_status: 'Want to Read' },
          { onConflict: 'room_id,user_id' }
        );
      if (error) throw new Error(error.message);
    },

    async saveRoomReview(roomId, { rating, review_text }) {
      const user = await requireAuthUser();
      const { data, error } = await supabase
        .from('reading_room_reviews')
        .upsert(
          { room_id: roomId, user_id: user.id, rating: rating || null, review_text: review_text.trim() },
          { onConflict: 'room_id,user_id' }
        )
        .select('*')
        .single();
      if (error) throw new Error(error.message);
      return data;
    }
  };
}
