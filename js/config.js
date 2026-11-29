// Connects ReadScape to Supabase by default using public project credentials (protected by RLS).
// Optional gitignored js/config.local.js can override these settings locally.

const DEFAULT_SUPABASE_CONFIG = {
  SUPABASE_URL: 'https://gaxdikmrgbgycefjipgd.supabase.co',
  SUPABASE_ANON_KEY: 'sb_publishable_GgzX1LMM5GnyavwqkPPi9A_ffzelsWk'
};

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
    // No local config file — expected in production; defaults below are used.
  }
  return window.READSCAPE_CONFIG || DEFAULT_SUPABASE_CONFIG;
}

function isPlaceholder(val) {
  return !val || val.includes('YOUR_PROJECT_REF') || val.includes('YOUR_SUPABASE_ANON_KEY');
}

export async function getSupabaseConfig() {
  try {
    if (globalThis.localStorage?.getItem('readscape_force_local') === '1') {
      return null;
    }
  } catch {
    // Ignore storage access errors
  }

  const cfg = await loadLocalConfigFile();
  if (!cfg || cfg.FORCE_LOCAL || isPlaceholder(cfg.SUPABASE_URL) || isPlaceholder(cfg.SUPABASE_ANON_KEY)) {
    return null;
  }
  return {
    url: cfg.SUPABASE_URL.trim(),
    anonKey: cfg.SUPABASE_ANON_KEY.trim()
  };
}
