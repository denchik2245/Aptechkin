// Web Push of the web version (iPhone from the home screen, Chrome, Firefox):
// registers push_sw.js and gives the app (lib/core/platform/push_bridge_web.dart)
// a few calls. The pushes are planned by the app and sent by the server
// (server/push.py, docs/progress/code.md «Web Push»).
(function () {
  'use strict';
  if (new URL(document.baseURI).pathname === '/demo/') return;
  var hasWorker = 'serviceWorker' in navigator;
  var supported = hasWorker && 'PushManager' in window && 'Notification' in window;
  var ready = null; // Promise<ServiceWorkerRegistration>
  var key = null; // Promise<string|null>: the server's VAPID public key
  var pendingRoute = null;
  var openHandler = null;

  function fetchKey() {
    return fetch('api/push/key', { credentials: 'same-origin' })
      .then(function (r) { return r.ok ? r.json() : null; })
      .then(function (body) { return body && body.publicKey; })
      .catch(function () { return null; });
  }

  function keyBytes(text) {
    var base64 = text.replace(/-/g, '+').replace(/_/g, '/');
    while (base64.length % 4) base64 += '=';
    var raw = atob(base64);
    var bytes = new Uint8Array(raw.length);
    for (var i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
    return bytes;
  }

  function remembered() {
    try { return localStorage.getItem('aptechkin.pushKey'); } catch (e) { return null; }
  }

  function remember(value) {
    try { localStorage.setItem('aptechkin.pushKey', value); } catch (e) {}
  }

  // The subscription as JSON, subscribing if there is none or if the server
  // has another key now. Needs the permission already granted.
  function subscribe() {
    if (!supported || Notification.permission !== 'granted') return Promise.resolve(null);
    // A key that did not come (no network, old server) is asked again.
    var publicKey = Promise.resolve(key).then(function (value) {
      return value || (key = fetchKey());
    });
    return Promise.all([ready, publicKey]).then(function (values) {
      var registration = values[0], publicKey = values[1];
      if (!registration || !publicKey) return null;
      return registration.pushManager.getSubscription().then(function (existing) {
        if (existing && remembered() === publicKey) return existing;
        var dropped = existing ? existing.unsubscribe() : Promise.resolve(true);
        return dropped.then(function () {
          return registration.pushManager.subscribe({
            userVisibleOnly: true,
            applicationServerKey: keyBytes(publicKey),
          });
        }).then(function (subscription) {
          remember(publicKey);
          return subscription;
        });
      });
    }).then(function (subscription) {
      return subscription ? JSON.stringify(subscription.toJSON()) : null;
    }).catch(function (error) {
      console.warn('Push subscription failed:', error);
      return null;
    });
  }

  if (hasWorker) {
    ready = navigator.serviceWorker.register('push_sw.js').catch(function (error) {
      console.warn('Service worker failed:', error);
      return null;
    });
    navigator.serviceWorker.addEventListener('message', function (event) {
      var data = event.data || {};
      if (data.type !== 'aptechkin-open') return;
      if (openHandler) openHandler(data.route);
      else pendingRoute = data.route;
    });
  }
  if (supported) key = fetchKey();

  window.aptechkinPush = {
    supported: function () { return supported; },

    // 'default' | 'granted' | 'denied' | 'unsupported'
    permission: function () { return supported ? Notification.permission : 'unsupported'; },

    // Call right from a tap: an iPhone shows the request only then. The
    // subscription JSON, or null (refused, no server key).
    enable: function () {
      if (!supported) return Promise.resolve(null);
      var asking = Notification.permission === 'default'
        ? Notification.requestPermission()
        : Promise.resolve(Notification.permission);
      return Promise.resolve(asking).then(function (permission) {
        return permission === 'granted' ? subscribe() : null;
      });
    },

    subscription: subscribe,

    // The shown pushes: [{tag, intakes}] as JSON.
    shown: function () {
      if (!ready) return Promise.resolve('[]');
      return ready.then(function (registration) {
        if (!registration || !registration.getNotifications) return [];
        return registration.getNotifications();
      }).then(function (list) {
        return JSON.stringify(list.map(function (n) {
          return { tag: n.tag, intakes: (n.data && n.data.intakes) || [] };
        }));
      }).catch(function () { return '[]'; });
    },

    // Takes off the shown pushes with these tags (their intakes are marked).
    close: function (tagsJson) {
      var tags = JSON.parse(tagsJson);
      if (!ready || !tags.length) return;
      ready.then(function (registration) {
        if (!registration || !registration.getNotifications) return;
        return registration.getNotifications().then(function (list) {
          list.forEach(function (n) { if (tags.indexOf(n.tag) >= 0) n.close(); });
        });
      }).catch(function () {});
    },

    // The app's handler of a tap on a push while it is open.
    onOpen: function (handler) {
      openHandler = handler;
      if (pendingRoute) {
        handler(pendingRoute);
        pendingRoute = null;
      }
    },
  };
})();
