const CACHE_NAME = 'dapper-dan-2026-v7-3';
const APP_SHELL = [
  './',
  './index.html',
  './manifest.webmanifest',
  './vendor/supabase.min.js',
  './icon-192.png',
  './icon-512.png',
  './assets/winner-trophy.png',
  './assets/winner-trophy-icon.png',
  './assets/loser-trophy.png',
  './assets/loser-trophy-icon.png',
  './assets/champ-2025-alan-epic.jpg'
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => cache.addAll(APP_SHELL))
  );
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(
        keys
          .filter((key) => key !== CACHE_NAME)
          .map((key) => caches.delete(key))
      )
    )
  );
  self.clients.claim();
});

self.addEventListener('fetch', (event) => {
  const url = new URL(event.request.url);

  // CRITICAL (iOS Safari / Mobile WebKit): Bypass SW completely for ALL cross-origin
  // requests (supabase.co, espn.com, ntfy.sh, CDNs) and ALL non-GET requests (POST RPCs)!
  if (url.origin !== self.location.origin) return;
  if (event.request.method !== 'GET') return;

  // Network-first for same-origin app shell & navigations (handles /?claim=CODE & /?player=Name cleanly)
  event.respondWith(
    fetch(event.request)
      .then((response) => {
        if (response && response.ok && response.type === 'basic') {
          const clone = response.clone();
          const cacheKey = event.request.mode === 'navigate' ? './index.html' : event.request;
          caches.open(CACHE_NAME).then((cache) => cache.put(cacheKey, clone));
        }
        return response;
      })
      .catch(() => {
        if (event.request.mode === 'navigate') {
          return caches.match('./index.html').then((cached) => cached || caches.match('./'));
        }
        return caches.match(event.request).then((cached) => cached || caches.match('./index.html'));
      })
  );
});
