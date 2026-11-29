// Explicit fallback ONLY when a real book cover URL is missing or fails to load.
export function escapeHtml(str) {
  return String(str ?? '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

export function renderBookCoverHtml(book, { imgClass = 'w-full h-full object-cover', loading = 'lazy' } = {}) {
  const title = escapeHtml(book.title || 'Untitled');
  const author = escapeHtml(book.author || '');
  const coverUrl = (book.cover_url || book.cover || '').trim();

  const fallbackHtml = `
    <div class="cover-fallback ${coverUrl ? 'hidden' : ''} w-full h-full flex flex-col justify-between p-sm bg-light-surface-container border border-light-outline-variant text-left">
      <span class="font-title text-title-lg text-light-on-surface leading-snug line-clamp-3">${title}</span>
      <span class="font-body text-body-sm text-light-on-surface-variant line-clamp-2">${author}</span>
    </div>
  `;

  if (!coverUrl) {
    return fallbackHtml;
  }

  return `
    <img
      src="${escapeHtml(coverUrl)}"
      alt="Cover of ${title}${author ? ` by ${author}` : ''}"
      class="${imgClass}"
      loading="${loading}"
      onload="if (this.naturalWidth <= 2 && this.naturalHeight <= 2) { this.classList.add('hidden'); const fb = this.nextElementSibling; if (fb) fb.classList.remove('hidden'); }"
      onerror="this.classList.add('hidden'); const fb = this.nextElementSibling; if (fb) fb.classList.remove('hidden');"
    >
    ${fallbackHtml}
  `;
}
