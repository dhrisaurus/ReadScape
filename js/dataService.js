import { getSupabaseConfig } from './config.js';

let adapterPromise = null;

export async function getDataService() {
  if (!adapterPromise) {
    adapterPromise = (async () => {
      const supaCfg = await getSupabaseConfig();
      if (supaCfg) {
        const { createSupabaseAdapter } = await import('./adapters/supabaseAdapter.js');
        return createSupabaseAdapter(supaCfg);
      }
      const { createLocalAdapter } = await import('./adapters/localAdapter.js');
      return createLocalAdapter();
    })();
  }
  return adapterPromise;
}

export function getBookDetailUrl(bookId) {
  return `../book-detail/BookDetail.html?book=${encodeURIComponent(bookId)}`;
}
