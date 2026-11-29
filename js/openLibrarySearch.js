import { CANONICAL_GENRES, CANONICAL_TAGS } from './catalogueSeed.js';

const GENRE_NAME_MAP = new Map(CANONICAL_GENRES.map(g => [g.id, g.name]));
const PREVIEW_CACHE_PREFIX = 'readscape_ol_preview_';

const GENRE_KEYWORD_RULES = [
  { id: 'fantasy', keywords: ['fantasy', 'magic', 'wizard', 'witch', 'dragon', 'fae', 'mythology', 'sorcery', 'fairy', 'sword'] },
  { id: 'romance', keywords: ['romance', 'love stories', 'romantic', 'courtship', 'chick lit', 'marriage'] },
  { id: 'sci-fi', keywords: ['science fiction', 'sci-fi', 'space opera', 'cyberpunk', 'dystopia', 'dystopian', 'time travel', 'alien', 'robots'] },
  { id: 'mystery-thriller', keywords: ['mystery', 'thriller', 'detective', 'crime', 'suspense', 'murder', 'noir', 'espionage', 'whodunit'] },
  { id: 'historical-fiction', keywords: ['historical fiction', 'world war', 'victorian', 'tudor', 'regency', 'antiquity', '19th century', '18th century'] },
  { id: 'young-adult', keywords: ['young adult', 'teenage', 'ya fiction', 'juvenile', 'coming of age', 'middle grade', 'children'] },
  { id: 'horror', keywords: ['horror', 'ghost', 'vampire', 'gothic', 'haunted', 'supernatural', 'occult'] },
  { id: 'biography', keywords: ['biography', 'autobiography', 'memoir', 'diaries', 'letters', 'personal narratives'] },
  { id: 'history', keywords: ['history', 'civilization', 'ancient', 'warfare', 'empire', 'revolution', 'politics'] },
  { id: 'science', keywords: ['science', 'physics', 'biology', 'astronomy', 'neuroscience', 'mathematics', 'medicine', 'nature'] },
  { id: 'psychology', keywords: ['psychology', 'mental health', 'cognitive', 'behavior', 'counseling'] },
  { id: 'philosophy', keywords: ['philosophy', 'ethics', 'stoicism', 'logic', 'metaphysics', 'existentialism'] },
  { id: 'business', keywords: ['business', 'economics', 'finance', 'management', 'leadership', 'entrepreneurship', 'investing'] },
  { id: 'self-help', keywords: ['self-help', 'self help', 'productivity', 'habits', 'mindfulness', 'personal growth', 'success'] },
  { id: 'technology', keywords: ['computers', 'software', 'programming', 'technology', 'artificial intelligence', 'engineering', 'internet'] },
  { id: 'fiction', keywords: ['fiction', 'novel', 'literature', 'classics', 'contemporary', 'drama', 'literary'] }
];

const TAG_KEYWORD_RULES = [
  ['Romantasy', ['romantasy', 'fantasy romance', 'fae', 'romantic fantasy']],
  ['Enemies to Lovers', ['enemies to lovers', 'enemies-to-lovers', 'rivals']],
  ['Slow Burn', ['slow burn']],
  ['Arranged Marriage', ['arranged marriage', 'marriage of convenience']],
  ['Found Family', ['found family']],
  ['Chosen One', ['chosen one', 'prophecy']],
  ['High Fantasy', ['high fantasy', 'epic fantasy']],
  ['Dark Fantasy', ['dark fantasy', 'grimdark']],
  ['Cozy Fantasy', ['cozy fantasy']],
  ['Urban Fantasy', ['urban fantasy']],
  ['Dark Academia', ['dark academia', 'boarding school', 'university', 'oxford']],
  ['Gothic', ['gothic']],
  ['Mythology', ['mythology', 'olympus', 'norse', 'folklore']],
  ['Greek Mythology', ['greek mythology', 'olympian', 'odyssey', 'iliad']],
  ['Egyptian Mythology', ['egyptian mythology', 'egypt']],
  ['Norse Mythology', ['norse mythology', 'valhalla', 'asgard']],
  ['Magic School', ['magic school', 'wizard school', 'hogwarts', 'alchemy']],
  ['Historical Romance', ['regency', 'historical romance']],
  ['Contemporary Romance', ['contemporary romance', 'rom-com']],
  ['Dystopian', ['dystopia', 'dystopian', 'post-apocalyptic']],
  ['Space Opera', ['space opera', 'interstellar', 'space']],
  ['Cyberpunk', ['cyberpunk', 'virtual reality', 'hacker']],
  ['Hard Sci-Fi', ['hard science fiction', 'astrophysics', 'astronaut']],
  ['Time Travel', ['time travel']],
  ['Whodunit', ['detective', 'whodunit', 'sleuth', 'mystery']],
  ['Psychological Thriller', ['psychological thriller', 'suspense', 'psychological fiction']],
  ['Classic', ['classic', 'classics', '19th century', 'literature']],
  ['Magical Realism', ['magical realism']],
  ['Young Adult', ['young adult', 'teen', 'juvenile']],
  ['Middle Grade', ['middle grade', 'children']],
  ['Historical Fiction', ['historical fiction']],
  ['Adventure', ['adventure', 'quest', 'expedition']],
  ['Quest', ['quest', 'odyssey']],
  ['Memoir', ['memoir', 'autobiography', 'diary']],
  ['Biography', ['biography']],
  ['History', ['history', 'historical']],
  ['World War II', ['world war, 1939-1945', 'world war ii']],
  ['Philosophy', ['philosophy', 'ethics']],
  ['Psychology', ['psychology']],
  ['Science', ['science', 'physics', 'biology', 'astronomy']],
  ['Technology', ['technology', 'computers', 'programming', 'software']],
  ['AI & Computing', ['artificial intelligence', 'machine learning', 'computer science']],
  ['Leadership', ['leadership', 'management']],
  ['Behavioral Economics', ['behavioral economics', 'economics', 'finance']],
  ['Habit & Mindset', ['habits', 'self-help', 'mindset']],
  ['Productivity', ['productivity']]
];

const CANONICAL_TAG_LOOKUP = new Map(CANONICAL_TAGS.map(t => [t.toLowerCase(), t]));

export function normalizeBookKey(title, author) {
  const cleanTitle = (title || '').toLowerCase().replace(/[^a-z0-9]/g, '');
  const cleanAuthor = (author || '').toLowerCase().replace(/[^a-z0-9]/g, '');
  return `${cleanTitle}|${cleanAuthor}`;
}

export function cleanBlurbText(rawText) {
  if (!rawText) return '';
  const str = typeof rawText === 'string' ? rawText : (rawText.value || '');
  if (!str) return '';

  const stripped = str
    .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
    .replace(/\(\[source\][^)]*\)/gi, '')
    .replace(/----------[\s\S]*$/g, '')
    .replace(/\s+/g, ' ')
    .trim();

  if (!stripped) return '';
  if (stripped.length <= 220) return stripped;

  const sentences = stripped.match(/[^.!?]+[.!?]+/g);
  if (sentences && sentences.length > 0) {
    let picked = sentences[0].trim();
    if (sentences.length > 1 && picked.length + sentences[1].length + 1 <= 240) {
      picked = `${picked} ${sentences[1].trim()}`;
    }
    if (picked.length <= 240) return picked;
  }

  return `${stripped.slice(0, 217).replace(/\s+\S*$/, '')}...`;
}

export function inferGenresAndTags(subjects = []) {
  const haystack = subjects.map(s => String(s).toLowerCase()).join(' | ');
  const matchedGenres = [];

  for (const rule of GENRE_KEYWORD_RULES) {
    if (rule.keywords.some(kw => haystack.includes(kw))) {
      matchedGenres.push(rule.id);
      if (matchedGenres.length === 2) break;
    }
  }

  const genre_id = matchedGenres[0] || 'fiction';
  const secondary_genre_id =
    matchedGenres[1] && matchedGenres[1] !== genre_id ? matchedGenres[1] : null;

  const tagSet = new Set();
  for (const [tagName, kws] of TAG_KEYWORD_RULES) {
    if (CANONICAL_TAG_LOOKUP.has(tagName.toLowerCase()) && kws.some(kw => haystack.includes(kw))) {
      tagSet.add(CANONICAL_TAG_LOOKUP.get(tagName.toLowerCase()));
      if (tagSet.size >= 4) break;
    }
  }

  if (genre_id === 'fantasy' && secondary_genre_id === 'romance') {
    tagSet.add('Romantasy');
  }
  if (tagSet.size === 0) {
    const genreLabel = GENRE_NAME_MAP.get(genre_id);
    if (genreLabel && CANONICAL_TAG_LOOKUP.has(genreLabel.toLowerCase())) {
      tagSet.add(CANONICAL_TAG_LOOKUP.get(genreLabel.toLowerCase()));
    } else {
      tagSet.add('Fiction');
    }
  }

  return {
    genre_id,
    secondary_genre_id,
    genre_name: GENRE_NAME_MAP.get(genre_id) || 'Fiction',
    secondary_genre_name: secondary_genre_id ? (GENRE_NAME_MAP.get(secondary_genre_id) || '') : '',
    tags: Array.from(tagSet)
  };
}

export function sanitizeExternalBookId(workKey) {
  const slug = String(workKey || '')
    .replace(/^\/works\//i, '')
    .replace(/^ol-/i, '')
    .toLowerCase()
    .replace(/[^a-z0-9_-]/g, '');
  return slug ? `ol-${slug}` : '';
}

function cachePreview(book) {
  try {
    if (book?.id && globalThis.sessionStorage) {
      sessionStorage.setItem(`${PREVIEW_CACHE_PREFIX}${book.id}`, JSON.stringify(book));
    }
  } catch {
    // Ignore storage quota errors cleanly
  }
}

function readCachedPreview(bookId) {
  try {
    if (!globalThis.sessionStorage) return null;
    const raw = sessionStorage.getItem(`${PREVIEW_CACHE_PREFIX}${bookId}`);
    return raw ? JSON.parse(raw) : null;
  } catch {
    return null;
  }
}

function docToBook(doc) {
  const id = sanitizeExternalBookId(doc.key);
  const title = (doc.title || '').trim();
  const author = Array.isArray(doc.author_name) && doc.author_name.length > 0
    ? String(doc.author_name[0]).trim()
    : 'Unknown Author';
  if (!id || !title) return null;

  const isbn = Array.isArray(doc.isbn) && doc.isbn.length > 0 ? String(doc.isbn[0]).trim() : '';
  const coverUrl = doc.cover_i
    ? `https://covers.openlibrary.org/b/id/${doc.cover_i}-L.jpg?default=false`
    : (isbn ? `https://covers.openlibrary.org/b/isbn/${encodeURIComponent(isbn)}-L.jpg?default=false` : '');

  const rawFirst = Array.isArray(doc.first_sentence)
    ? doc.first_sentence[0]
    : (typeof doc.first_sentence === 'string' ? doc.first_sentence : '');

  const classified = inferGenresAndTags(doc.subject || []);
  const book = {
    id,
    title,
    author,
    isbn,
    publication_year: Number.isFinite(doc.first_publish_year) ? doc.first_publish_year : null,
    genre_id: classified.genre_id,
    secondary_genre_id: classified.secondary_genre_id,
    genre_name: classified.genre_name,
    secondary_genre_name: classified.secondary_genre_name,
    tags: classified.tags,
    description: cleanBlurbText(rawFirst),
    cover_url: coverUrl,
    published: true,
    external_source: 'openlibrary',
    openlibrary_key: doc.key
  };
  cachePreview(book);
  return book;
}

export async function searchWorldCatalogue(query, { limit = 15, excludeBooks = [], subgenre = '', signal } = {}) {
  const q = (query || '').trim();
  if (q.length < 2) return [];

  const fields = 'key,title,author_name,first_publish_year,isbn,cover_i,subject,first_sentence';
  const url = `https://openlibrary.org/search.json?q=${encodeURIComponent(q)}&limit=${Math.min(limit + 8, 30)}&fields=${fields}`;

  const res = await fetch(url, { signal });
  if (!res.ok) {
    throw new Error(`Open Library search failed (${res.status}).`);
  }
  const data = await res.json();
  const docs = Array.isArray(data?.docs) ? data.docs : [];

  const seenIds = new Set(excludeBooks.map(b => b.id));
  const seenKeys = new Set(excludeBooks.map(b => normalizeBookKey(b.title, b.author)));
  const sgLower = (subgenre || '').trim().toLowerCase();

  const results = [];
  for (const doc of docs) {
    const book = docToBook(doc);
    if (!book) continue;
    const normKey = normalizeBookKey(book.title, book.author);
    if (seenIds.has(book.id) || seenKeys.has(normKey)) continue;
    if (sgLower && !book.tags.some(t => t.toLowerCase() === sgLower)) continue;

    seenIds.add(book.id);
    seenKeys.add(normKey);
    results.push(book);
    if (results.length >= limit) break;
  }
  return results;
}

export async function enrichWorldBookDetails(book) {
  if (!book || !book.id) return book;
  if (book.description && book.cover_url) return book;
  if (!String(book.id).startsWith('ol-')) return book;

  const workId = String(book.id).slice(3).toUpperCase();
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 3500);

  try {
    const res = await fetch(`https://openlibrary.org/works/${encodeURIComponent(workId)}.json`, {
      signal: controller.signal
    });
    if (!res.ok) return book;
    const work = await res.json();
    const cleanedDesc = cleanBlurbText(work.description);
    const enrichedCover =
      book.cover_url ||
      (Array.isArray(work.covers) && work.covers[0] > 0
        ? `https://covers.openlibrary.org/b/id/${work.covers[0]}-L.jpg`
        : '');

    const updated = {
      ...book,
      description: cleanedDesc || book.description || `${book.genre_name} work by ${book.author}.`,
      cover_url: enrichedCover
    };
    cachePreview(updated);
    return updated;
  } catch {
    return {
      ...book,
      description: book.description || `${book.genre_name} work by ${book.author}.`
    };
  } finally {
    clearTimeout(timer);
  }
}

export async function fetchWorldBookById(bookId) {
  if (!String(bookId || '').startsWith('ol-')) return null;

  const cached = readCachedPreview(bookId);
  if (cached?.description) return cached;

  const workId = String(bookId).slice(3).toUpperCase();
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 4500);

  try {
    const res = await fetch(`https://openlibrary.org/works/${encodeURIComponent(workId)}.json`, {
      signal: controller.signal
    });
    if (!res.ok) return cached || null;
    const work = await res.json();

    let authorName = cached?.author || 'Unknown Author';
    const firstAuthorKey = work.authors?.[0]?.author?.key;
    if (!cached?.author && firstAuthorKey) {
      try {
        const aRes = await fetch(`https://openlibrary.org${firstAuthorKey}.json`, { signal: controller.signal });
        if (aRes.ok) {
          const aJson = await aRes.json();
          if (aJson?.name) authorName = aJson.name;
        }
      } catch {
        // Fallback cleanly to Unknown Author
      }
    }

    const classified = inferGenresAndTags(work.subjects || []);
    const coverId = Array.isArray(work.covers) ? work.covers.find(c => Number.isFinite(c) && c > 0) : null;
    const pubYearMatch = String(work.first_publish_date || '').match(/\d{4}/);

    const book = {
      id: bookId,
      title: (work.title || cached?.title || 'Untitled Book').trim(),
      author: authorName,
      isbn: cached?.isbn || '',
      publication_year: cached?.publication_year || (pubYearMatch ? Number(pubYearMatch[0]) : null),
      genre_id: cached?.genre_id || classified.genre_id,
      secondary_genre_id: cached?.secondary_genre_id ?? classified.secondary_genre_id,
      genre_name: cached?.genre_name || classified.genre_name,
      secondary_genre_name: cached?.secondary_genre_name ?? classified.secondary_genre_name,
      tags: cached?.tags?.length ? cached.tags : classified.tags,
      description: cleanBlurbText(work.description) || cached?.description || `${classified.genre_name} work by ${authorName}.`,
      cover_url: cached?.cover_url || (coverId ? `https://covers.openlibrary.org/b/id/${coverId}-L.jpg` : ''),
      published: true,
      external_source: 'openlibrary',
      openlibrary_key: `/works/${workId}`
    };
    cachePreview(book);
    return book;
  } catch {
    return cached || null;
  } finally {
    clearTimeout(timer);
  }
}
