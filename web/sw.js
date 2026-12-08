// Custom offline-first Service Worker for Ambient App PWA on GitHub Pages.
// Caches the app shell, Flutter's precache_manifest.json (if present),
// and any bundled audio assets under assets/audio/ for reliable offline playback.

const CACHE_VERSION = 'ambient-app-v1';
const CORE_SHELL_ASSETS = [
  './',
  './index.html',
  './manifest.json',
  './favicon.png',
  './flutter_bootstrap.js',
  './icons/Icon-192.png',
  './icons/Icon-512.png',
  './icons/Icon-maskable-192.png',
  './icons/Icon-maskable-512.png',
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    (async () => {
      const cache = await caches.open(CACHE_VERSION);
      await Promise.allSettled(
        CORE_SHELL_ASSETS.map((url) => cache.add(url)),
      );

      // Flutter 3.50+ emits precache_manifest.json when built with --web-content-hash.
      try {
        const manifestResponse = await fetch('./precache_manifest.json');
        if (manifestResponse.ok) {
          const entries = await manifestResponse.json();
          if (Array.isArray(entries)) {
            const urls = entries
              .map((entry) => (typeof entry === 'string' ? entry : entry.url))
              .filter(Boolean);
            await Promise.allSettled(urls.map((url) => cache.add(url)));
          }
        }
      } catch (_) {
        // Ignore if precache_manifest.json is unavailable in dev mode.
      }

      await self.skipWaiting();
    })(),
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      const keys = await caches.keys();
      await Promise.all(
        keys
          .filter((key) => key !== CACHE_VERSION)
          .map((key) => caches.delete(key)),
      );
      await self.clients.claim();
    })(),
  );
});

self.addEventListener('fetch', (event) => {
  const { request } = event;
  if (request.method !== 'GET') return;

  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;

  // Navigation requests: network-first with cached index.html offline fallback.
  if (request.mode === 'navigate') {
    event.respondWith(
      fetch(request)
        .then((response) => {
          const copy = response.clone();
          caches.open(CACHE_VERSION).then((cache) => cache.put('./index.html', copy));
          return response;
        })
        .catch(() => caches.match('./index.html')),
    );
    return;
  }

  // Static & audio assets: cache-first with background refresh.
  event.respondWith(
    caches.match(request).then((cached) => {
      const networkFetch = fetch(request)
        .then((response) => {
          if (response && response.ok && response.status === 200) {
            const copy = response.clone();
            caches.open(CACHE_VERSION).then((cache) => cache.put(request, copy));
          }
          return response;
        })
        .catch(() => cached);

      return cached || networkFetch;
    }),
  );
});
