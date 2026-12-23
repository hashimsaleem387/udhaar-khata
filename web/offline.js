// Lets the web app open without internet.
//
// Always asks the internet first, so a new version is used at once. Only
// when there is no internet does it use the copy kept from last time.
// It keeps only the app's own files, never the khata (that is in the
// browser's database).
'use strict';

const CACHE = 'udhaar-khata-app';
// The app also loads its drawing engine, Firebase and fonts from Google.
const OTHER_HOSTS = ['www.gstatic.com', 'fonts.gstatic.com'];

function isAppFile(request) {
  if (request.method !== 'GET') return false;
  const url = new URL(request.url);
  return url.origin === self.location.origin || OTHER_HOSTS.includes(url.host);
}

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (!isAppFile(request)) return;
  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    try {
      const answer = await fetch(request);
      if (answer.status === 200) {
        event.waitUntil(cache.put(request, answer.clone()).catch(() => {}));
      }
      return answer;
    } catch (noInternet) {
      const kept = await cache.match(request, { ignoreVary: true });
      if (kept) return kept;
      throw noInternet;
    }
  })());
});

// On the very first visit the files were loaded before this script was
// ready, so the page sends their addresses to be kept.
self.addEventListener('message', (event) => {
  if (!Array.isArray(event.data)) return;
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    for (const address of event.data) {
      try {
        const request = new Request(address);
        if (!isAppFile(request) || await cache.match(request, { ignoreVary: true })) continue;
        const answer = await fetch(request);
        if (answer.status === 200) await cache.put(request, answer);
      } catch (_) {
        // Kept next time.
      }
    }
  })());
});
