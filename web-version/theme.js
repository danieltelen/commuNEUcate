const THEME_KEY = 'communeucate-theme';

export function getTheme() {
  const attr = document.documentElement.getAttribute('data-theme');
  if (attr === 'dark' || attr === 'light') return attr;
  try {
    const saved = localStorage.getItem(THEME_KEY);
    if (saved === 'dark' || saved === 'light') return saved;
  } catch (_) {}
  return window.matchMedia?.('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
}

export function applyTheme(theme, persist = true) {
  const next = theme === 'dark' ? 'dark' : 'light';
  document.documentElement.setAttribute('data-theme', next);
  const meta = document.querySelector('meta[name="theme-color"]');
  if (meta) meta.setAttribute('content', next === 'dark' ? '#0b0d12' : '#f6f7f9');
  if (persist) {
    try {
      localStorage.setItem(THEME_KEY, next);
    } catch (_) {}
  }
  document.querySelectorAll('[data-theme-set]').forEach(button => {
    const active = button.dataset.themeSet === next;
    button.classList.toggle('active', active);
    button.setAttribute('aria-pressed', String(active));
  });
}

export function initThemeSwitcher() {
  applyTheme(getTheme(), false);
  document.addEventListener('click', event => {
    const setButton = event.target.closest('[data-theme-set]');
    if (setButton) {
      applyTheme(setButton.dataset.themeSet);
      return;
    }
    const toggleButton = event.target.closest('[data-theme-toggle]');
    if (toggleButton) {
      applyTheme(getTheme() === 'dark' ? 'light' : 'dark');
    }
  });
  window.addEventListener('storage', event => {
    if (event.key === THEME_KEY && (event.newValue === 'dark' || event.newValue === 'light')) {
      applyTheme(event.newValue, false);
    }
  });
}

initThemeSwitcher();
