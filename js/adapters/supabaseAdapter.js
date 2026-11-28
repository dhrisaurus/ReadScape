import { createClient } from 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm';

const VALID_STATUSES = new Set(['Want to Read', 'Reading', 'Finished', 'Abandoned']);

function mapCatalogueBook(row) {
  const tags = (row.catalogue_book_tags || [])
    .map(item => item.tags?.name)
    .filter(Boolean);
  return {
    id: row.id,
    title: row.title,
    author: row.author,
    isbn: row.isbn || '',
    description: row.description || '',
    publication_year: row.publication_year,
    cover_url: row.cover_url || '',
    genre_id: row.genre_id,
    genre_name: row.genres?.name || row.genre_id,
    tags,
    published: Boolean(row.published)
  };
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

  async function ensureProfile(user) {
    const { data: existing, error } = await supabase
      .from('profiles')
      .select('id, display_name, onboarding_completed, created_at')
      .eq('id', user.id)
      .maybeSingle();

    if (error) throw error;
    if (existing) return existing;

    const fallbackName =
      user.user_metadata?.display_name ||
      user.user_metadata?.full_name ||
      (user.email ? user.email.split('@')[0] : 'Reader');

    const { data: created, error: insertError } = await supabase
      .from('profiles')
      .insert({ id: user.id, display_name: fallbackName, onboarding_completed: false })
      .select('id, display_name, onboarding_completed, created_at')
      .single();

    if (insertError) throw insertError;
    return created;
  }

  async function ensureTagIdsByName(userId, tagNames) {
    const cleanNames = Array.from(new Set(tagNames.map(t => t.trim()).filter(Boolean)));
    if (cleanNames.length === 0) return [];

    const { data: existingTags, error } = await supabase
      .from('tags')
      .select('id, name, created_by');
    if (error) throw error;

    const byLower = new Map();
    for (const row of existingTags || []) {
      const key = row.name.toLowerCase();
      if (!byLower.has(key) || row.created_by === null) {
        byLower.set(key, row);
      }
    }

    const resultIds = [];
    for (const name of cleanNames) {
      const found = byLower.get(name.toLowerCase());
      if (found) {
        resultIds.push(found.id);
      } else {
        const { data: inserted, error: insErr } = await supabase
          .from('tags')
          .insert({ name, created_by: userId })
          .select('id, name')
          .single();
        if (insErr) throw insErr;
        resultIds.push(inserted.id);
      }
    }
    return resultIds;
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
          display_name: profile.display_name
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
        options: {
          data: { display_name: cleanName }
        }
      });
      if (error) throw new Error(error.message);

      if (!data.session) {
        return {
          user: data.user,
          profile: null,
          emailConfirmationRequired: true
        };
      }

      const profile = await ensureProfile(data.user);
      return {
        user: { id: data.user.id, email: data.user.email, display_name: profile.display_name },
        profile,
        emailConfirmationRequired: false
      };
    },

    async signIn({ email, password }) {
      const cleanEmail = email.trim().toLowerCase();
      if (!cleanEmail || !password) {
        throw new Error('Please enter your email and password.');
      }
      const { data, error } = await supabase.auth.signInWithPassword({
        email: cleanEmail,
        password
      });
      if (error) throw new Error(error.message);
      const profile = await ensureProfile(data.user);
      return {
        user: { id: data.user.id, email: data.user.email, display_name: profile.display_name },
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
      if (uniqueIds.length < 3) {
        throw new Error('Please select at least 3 genres.');
      }
      const user = await requireAuthUser();

      const { error: delError } = await supabase
        .from('user_genres')
        .delete()
        .eq('user_id', user.id);
      if (delError) throw delError;

      const rows = uniqueIds.map(genre_id => ({ user_id: user.id, genre_id }));
      const { error: insError } = await supabase.from('user_genres').insert(rows);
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
      const selectedGenres = await this.getUserGenres();
      if (selectedGenres.length === 0) return [];

      const [{ data: books, error: booksErr }, { data: libRows, error: libErr }] = await Promise.all([
        supabase
          .from('catalogue_books')
          .select('*, genres(name), catalogue_book_tags(tags(name))')
          .eq('published', true)
          .in('genre_id', selectedGenres)
          .order('title', { ascending: true }),
        supabase
          .from('user_library_books')
          .select('book_id, status')
          .eq('user_id', user.id)
      ]);
      if (booksErr) throw booksErr;
      if (libErr) throw libErr;

      const libMap = new Map((libRows || []).map(r => [r.book_id, r.status]));
      return (books || []).map(row => {
        const mapped = mapCatalogueBook(row);
        return {
          ...mapped,
          in_library: libMap.has(mapped.id),
          library_status: libMap.get(mapped.id) || null
        };
      });
    },

    async searchCatalogue(query) {
      const user = await requireAuthUser();
      const [{ data: books, error: booksErr }, { data: libRows, error: libErr }] = await Promise.all([
        supabase
          .from('catalogue_books')
          .select('*, genres(name), catalogue_book_tags(tags(name))')
          .eq('published', true)
          .order('title', { ascending: true }),
        supabase
          .from('user_library_books')
          .select('book_id, status')
          .eq('user_id', user.id)
      ]);
      if (booksErr) throw booksErr;
      if (libErr) throw libErr;

      const libMap = new Map((libRows || []).map(r => [r.book_id, r.status]));
      const q = (query || '').trim().toLowerCase();

      return (books || [])
        .map(mapCatalogueBook)
        .filter(book => {
          if (!q) return true;
          return (
            book.title.toLowerCase().includes(q) ||
            book.author.toLowerCase().includes(q) ||
            book.isbn.toLowerCase().includes(q) ||
            book.genre_name.toLowerCase().includes(q) ||
            book.tags.some(t => t.toLowerCase().includes(q))
          );
        })
        .map(book => ({
          ...book,
          in_library: libMap.has(book.id),
          library_status: libMap.get(book.id) || null
        }));
    },

    async listLibraryBooks() {
      const user = await requireAuthUser();
      const [{ data: libRows, error: libErr }, { data: tagRows, error: tagErr }] = await Promise.all([
        supabase
          .from('user_library_books')
          .select('book_id, status, rating, is_favourite, started_at, finished_at, created_at, catalogue_books(*, genres(name), catalogue_book_tags(tags(name)))')
          .eq('user_id', user.id)
          .order('created_at', { ascending: false }),
        supabase
          .from('user_book_tags')
          .select('book_id, tags(name)')
          .eq('user_id', user.id)
      ]);
      if (libErr) throw libErr;
      if (tagErr) throw tagErr;

      const tagsByBook = new Map();
      for (const row of tagRows || []) {
        const name = row.tags?.name;
        if (!name) continue;
        if (!tagsByBook.has(row.book_id)) tagsByBook.set(row.book_id, []);
        tagsByBook.get(row.book_id).push(name);
      }

      return (libRows || [])
        .filter(r => r.catalogue_books)
        .map(r => {
          const book = mapCatalogueBook(r.catalogue_books);
          const userTags = tagsByBook.get(r.book_id);
          return {
            ...book,
            status: r.status,
            rating: r.rating,
            is_favourite: Boolean(r.is_favourite),
            started_at: r.started_at || '',
            finished_at: r.finished_at || '',
            tags: userTags ? [...userTags] : [...book.tags],
            created_at: r.created_at
          };
        });
    },

    async listAllTags() {
      const { data, error } = await supabase
        .from('tags')
        .select('name')
        .order('name', { ascending: true });
      if (error) throw error;
      return Array.from(new Set((data || []).map(r => r.name)));
    },

    async createUserTag(name) {
      const clean = (name || '').trim();
      if (!clean) return null;
      const user = await requireAuthUser();
      await ensureTagIdsByName(user.id, [clean]);
      return clean;
    },

    async addBookToLibrary(bookId, status = 'Want to Read') {
      const cleanStatus = VALID_STATUSES.has(status) ? status : 'Want to Read';
      const user = await requireAuthUser();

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

      // Seed personal tags from catalogue book tags once when first added
      const { data: catTags } = await supabase
        .from('catalogue_book_tags')
        .select('tag_id')
        .eq('book_id', bookId);
      if (catTags?.length) {
        await supabase.from('user_book_tags').upsert(
          catTags.map(t => ({ user_id: user.id, book_id: bookId, tag_id: t.tag_id })),
          { onConflict: 'user_id,book_id,tag_id' }
        );
      }

      return inserted;
    },

    async getBookDetail(bookId) {
      const user = await requireAuthUser();
      const [bookRes, libRes, tagRes, noteRes, quoteRes] = await Promise.all([
        supabase
          .from('catalogue_books')
          .select('*, genres(name), catalogue_book_tags(tags(name))')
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
          .from('user_book_tags')
          .select('tags(name)')
          .eq('user_id', user.id)
          .eq('book_id', bookId),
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
      if (!bookRes.data) return null;
      if (libRes.error) throw libRes.error;
      if (tagRes.error) throw tagRes.error;
      if (noteRes.error) throw noteRes.error;
      if (quoteRes.error) throw quoteRes.error;

      const book = mapCatalogueBook(bookRes.data);
      const userTags = (tagRes.data || []).map(r => r.tags?.name).filter(Boolean);

      return {
        book,
        libraryEntry: libRes.data || null,
        tags: libRes.data ? userTags : [...book.tags],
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

    async setUserBookTags(bookId, tagNames) {
      const user = await requireAuthUser();
      const tagIds = await ensureTagIdsByName(user.id, tagNames);

      const { error: delErr } = await supabase
        .from('user_book_tags')
        .delete()
        .eq('user_id', user.id)
        .eq('book_id', bookId);
      if (delErr) throw delErr;

      if (tagIds.length > 0) {
        const { error: insErr } = await supabase
          .from('user_book_tags')
          .insert(tagIds.map(tag_id => ({ user_id: user.id, book_id: bookId, tag_id })));
        if (insErr) throw insErr;
      }

      return Array.from(new Set(tagNames.map(t => t.trim()).filter(Boolean)));
    },

    async saveBookNotes(bookId, content) {
      const user = await requireAuthUser();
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
      const [booksRes, userTagRes, dismissedRes, libRes] = await Promise.all([
        supabase
          .from('catalogue_books')
          .select('*, genres(name), catalogue_book_tags(tags(name))')
          .eq('published', true),
        supabase
          .from('user_book_tags')
          .select('tags(name)')
          .eq('user_id', user.id)
          .eq('book_id', bookId),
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

      if (booksRes.error) throw booksRes.error;
      if (userTagRes.error) throw userTagRes.error;
      if (dismissedRes.error) throw dismissedRes.error;
      if (libRes.error) throw libRes.error;

      const catalogue = (booksRes.data || []).map(mapCatalogueBook);
      const source = catalogue.find(b => b.id === bookId);
      if (!source) return [];

      const activeUserTags = (userTagRes.data || []).map(r => r.tags?.name).filter(Boolean);
      const sourceTagSet = new Set(activeUserTags.length > 0 ? activeUserTags : source.tags);
      const dismissed = new Set((dismissedRes.data || []).map(r => r.recommended_book_id));
      const libMap = new Map((libRes.data || []).map(r => [r.book_id, r.status]));

      // Deterministic V1 scoring: same genre (+5) + common tag count (+1 each)
      return catalogue
        .filter(candidate => candidate.id !== bookId && !dismissed.has(candidate.id))
        .map(candidate => {
          const genreWeight = candidate.genre_id === source.genre_id ? 5 : 0;
          const matchingTags = candidate.tags.filter(t => sourceTagSet.has(t)).length;
          const score = genreWeight + matchingTags;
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
    }
  };
}
