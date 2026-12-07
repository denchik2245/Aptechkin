// Service worker of the web version: shows the pushes the server sends
// (server/push.py) and opens the app on a tap. Nothing is cached here, so
// a new build is never hidden behind an old copy.
//
// Safari has no buttons in web pushes: a tap opens «Сегодня» (the digest —
// the kit), and the intake is marked in the app. Every push must show a
// notification, otherwise Safari takes the permission away.
'use strict';

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

self.addEventListener('push', (event) => {
  let data = {};
  try {
    data = event.data ? event.data.json() : {};
  } catch (e) {
    data = {};
  }
  const options = {
    body: data.body || '',
    icon: 'icons/Icon-192.png',
    badge: 'icons/Icon-192.png',
    data: { kind: data.kind || 'intake', intakes: data.intakes || [] },
    timestamp: Date.now(),
  };
  // A repeat of an intake push replaces the shown one (the same tag).
  if (data.tag) {
    options.tag = data.tag;
    options.renotify = true;
  }
  event.waitUntil(self.registration.showNotification(data.title || 'Аптечкин', options));
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const kind = event.notification.data && event.notification.data.kind;
  const route = kind === 'digest' ? '/inventory' : '/reminders';
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const client of windows) {
      // The app is open: it goes to the screen itself, without a reload.
      client.postMessage({ type: 'aptechkin-open', route });
      try {
        await client.focus();
      } catch (e) {
        // Focus is allowed only from the tap; nothing else to do.
      }
      return;
    }
    await self.clients.openWindow(new URL('./#' + route, self.registration.scope).href);
  })());
});
