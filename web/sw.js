// Offline-first Service Worker for Ambient App PWA (GitHub Pages).
//
// Works with Flutter 3.50+ `--no-web-resources-cdn --web-content-hash` builds:
// - Reads `precache_manifest.json` (`{ version, entries: [...] }`)
// - Precaches the full app shell, hashed Dart entrypoint, manifests, bundled
//   fonts (MaterialIcons + local Roboto fallback), shaders, icons, and the
//   browser's local CanvasKit WASM/JS runtime (no external CDN required)
// - Versioned cache stamped per deploy via `tool/stamp_sw.dart` so installed
//   PWAs pick up updates cleanly while staying 100% functional offline.

const BUILD_HASH = '__AMBIENT_BUILD_HASH__';
const CACHE_PREFIX = 'ambient-app-';
const CACHE_NAME = `${CACHE_PREFIX}${BUILD_HASH}`;
const NAV_NETWORK_TIMEOUT_MS = 2500;

const FALLBACK_SHELL_URLS = [
  './',
  './index.html',
  './manifest.json',
  './favicon.png',
  './flutter.js',
  './flutter_bootstrap.js',
  './icons/Icon-192.png',
  './icons/Icon-512.png',
  './icons/Icon-maskable-192.png',
  './icons/Icon-maskable-512.png',
];

function isChromiumEngine() {
  const ua = (self.navigator && self.navigator.userAgent) || '';
  // Chrome, Edge, ChromeOS, Android Chrome (exclude Firefox & Safari-only).
  return /Chrome|Chromium|Edg|CriOS/i.test(ua) && !/Firefox/i.test(ua);
}

/**
 * Selects only the manifest entries required to boot & run offline on this
 * browser, avoiding ~20 MB of unused Skwasm/Wimp/non-matching CanvasKit WASM
 * binaries while keeping every needed runtime file precached.
 */
function shouldPrecacheEntry(url) {
  if (!url || typeof url !== 'string') return false;
  const normalized = url.replace(/^\.\//, '');

  // Never precache the service worker script itself or unused license dump.
  if (normalized === 'sw.js') return false;
  if (normalized.startsWith('assets/NOTICES')) return false;

  // Unused WasmGC / Skwasm / Wimp binaries (JS CanvasKit build).
  if (
    normalized.startsWith('canvaskit/skwasm') ||
    normalized.startsWith('canvaskit/wimp') ||
    normalized.startsWith('canvaskit/webparagraph/')
  ) {
    return false;
  }

  // Pick the CanvasKit variant that matches this browser engine.
  if (normalized.startsWith('canvaskit/')) {
    const chromium = isChromiumEngine();
    if (chromium) {
      return normalized.startsWith('canvaskit/chromium/');
    }
    return !normalized.startsWith('canvaskit/chromium/');
  }

  return true;
}

function toRelativeUrl(entryUrl) {
  return entryUrl.startsWith('./') || entryUrl.startsWith('/')
    ? entryUrl
    : `./${entryUrl}`;
}

async function fetchWithTimeout(request, timeoutMs) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetch(request, { signal: controller.signal });
  } finally {
    clearTimeout(timer);
  }
}

async function precacheFromManifest(cache) {
  const urlsToCache = new Set(FALLBACK_SHELL_URLS);

  try {
    const manifestResponse = await fetch('./precache_manifest.json', {
      cache: 'no-store',
    });
    if (manifestResponse.ok) {
      await cache.put('./precache_manifest.json', manifestResponse.clone());
      const manifest = await manifestResponse.json();
      const rawEntries = Array.isArray(manifest)
        ? manifest
        : Array.isArray(manifest && manifest.entries)
          ? manifest.entries
          : [];

      for (const entry of rawEntries) {
        const rawUrl = typeof entry === 'string' ? entry : entry && entry.url;
        if (shouldPrecacheEntry(rawUrl)) {
          urlsToCache.add(toRelativeUrl(rawUrl));
        }
      }
    }
  } catch (_) {
    // Fall back to core shell list in dev mode where precache_manifest.json is absent.
  }

  // Precache all selected files. Reuse immutable content-hashed assets from
  // previous caches when available so deploys update quickly.
  await Promise.all(
    Array.from(urlsToCache).map(async (url) => {
      try {
        const isContentHashed = /\.[0-9a-f]{8}\.[^/]+$/i.test(url);
        if (isContentHashed) {
          const existing = await caches.match(url);
          if (existing && existing.ok) {
            await cache.put(url, existing.clone());
            return;
          }
        }
        const response = await fetch(url, { cache: 'no-cache' });
        if (response && response.ok) {
          await cache.put(url, response);
        }
      } catch (_) {
        // Never fail the entire install if one optional file is missing in dev.
      }
    }),
  );
}

self.addEventListener('install', (event) => {
  event.waitUntil(
    (async () => {
      const cache = await caches.open(CACHE_NAME);
      await precacheFromManifest(cache);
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
          .filter((key) => key.startsWith(CACHE_PREFIX) && key !== CACHE_NAME)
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

  // Never serve the service worker script from our runtime cache.
  if (url.pathname.endsWith('/sw.js') || url.pathname === '/sw.js') return;

  // 1. Page navigations: network-first (with quick timeout) -> cached index.html offline.
  if (request.mode === 'navigate') {
    event.respondWith(
      (async () => {
        try {
          const networkResponse = await fetchWithTimeout(
            request,
            NAV_NETWORK_TIMEOUT_MS,
          );
          if (networkResponse && networkResponse.ok) {
            const cache = await caches.open(CACHE_NAME);
            cache.put('./index.html', networkResponse.clone());
            return networkResponse;
          }
        } catch (_) {
          // Offline or slow network — fall straight through to cached app shell.
        }
        return (
          (await caches.match('./index.html')) ||
          (await caches.match('./')) ||
          Response.error()
        );
      })(),
    );
    return;
  }

  // 2. Content-hashed immutable assets (`*.<8-hex>.*`): cache-first.
  const isContentHashed = /\.[0-9a-f]{8}\.[^/]+$/i.test(url.pathname);
  if (isContentHashed) {
    event.respondWith(
      (async () => {
        const cached = await caches.match(request);
        if (cached) return cached;
        const response = await fetch(request);
        if (response && response.ok && response.status === 200) {
          const cache = await caches.open(CACHE_NAME);
          cache.put(request, response.clone());
        }
        return response;
      })(),
    );
    return;
  }

  // 3. Other same-origin assets (flutter_bootstrap.js, canvaskit/*, icons, audio):
  //    cache-first for instant offline boot, refreshing quietly in the background.
  event.respondWith(
    (async () => {
      const cache = await caches.open(CACHE_NAME);
      const cached = await cache.match(request) || (await caches.match(request));

      const networkPromise = fetch(request)
        .then((response) => {
          if (response && response.ok && response.status === 200) {
            cache.put(request, response.clone());
          }
          return response;
        })
        .catch(() => undefined);

      if (cached) {
        event.waitUntil(networkPromise);
        return cached;
      }

      const networkResponse = await networkPromise;
      return networkResponse || Response.error();
    })(),
  );
});
