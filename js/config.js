// Loads optional gitignored js/config.local.js when present.
// When unconfigured, ReadScape uses the localStorage prototype adapter automatically.

async function loadLocalConfigFile() {
  if (window.READSCAPE_CONFIG?.SUPABASE_URL && window.READSCAPE_CONFIG?.SUPABASE_ANON_KEY) {
    return window.READSCAPE_CONFIG;
  }
  try {
    const localCfgUrl = new URL('./config.local.js', import.meta.url).href;
    const res = await fetch(localCfgUrl, { cache: 'no-store' });
    if (res.ok) {
      const code = await res.text();
      // Execute the local config assignment safely via Function only if it sets READSCAPE_CONFIG
      const fn = new Function(code);
      fn();
    }
  } catch {
    // No local config file — expected before Supabase is connected.
  }
  return window.READSCAPE_CONFIG || null;
}

function isPlaceholder(val) {
  return !val || val.includes('YOUR_PROJECT_REF') || val.includes('YOUR_SUPABASE_ANON_KEY');
}

export async function getSupabaseConfig() {
  const cfg = await loadLocalConfigFile();
  if (!cfg || isPlaceholder(cfg.SUPABASE_URL) || isPlaceholder(cfg.SUPABASE_ANON_KEY)) {
    return null;
  }
  return {
    url: cfg.SUPABASE_URL.trim(),
    anonKey: cfg.SUPABASE_ANON_KEY.trim()
  };
}
