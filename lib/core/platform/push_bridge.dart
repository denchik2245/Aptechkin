import 'dart:async';

import 'push_bridge_stub.dart'
    if (dart.library.js_interop) 'push_bridge_web.dart'
    as impl;

/// Web Push of the browser (`web/push.js`, `web/push_sw.js`): the web
/// version on an iPhone from the home screen, Chrome, Firefox. Native
/// builds have no web push: [pushPermission] is `unsupported`.
///
/// What to send and when is planned by the app and sent by the server
/// (`features/reminders/data/web_push.dart`, `server/push.py`).
enum PushPermission { unsupported, notAsked, granted, denied }

PushPermission get pushPermission => switch (impl.permission()) {
  'granted' => PushPermission.granted,
  'denied' => PushPermission.denied,
  'default' => PushPermission.notAsked,
  _ => PushPermission.unsupported,
};

/// Fires after [enablePush], whatever the person answered.
final pushPermissionChanges = StreamController<void>.broadcast();

/// Asks for the permission and subscribes. **Call it right from a tap,
/// before any `await`**: an iPhone shows the request only then. `true` —
/// subscribed.
Future<bool> enablePush() async {
  final subscription = await impl.enable();
  pushPermissionChanges.add(null);
  return subscription != null;
}

/// The subscription (`PushSubscription.toJSON()` as JSON), made again if
/// the server's key changed; `null` without the permission.
Future<String?> currentPushSubscription() => impl.subscription();

/// The pushes shown now: their tags and intakes («reminderId|yyyy-mm-dd»).
Future<List<({String tag, List<String> intakes})>> shownPushes() =>
    impl.shown();

/// Takes off the shown pushes with these tags.
void closePushes(List<String> tags) {
  if (tags.isNotEmpty) impl.close(tags);
}

/// [handler] gets the screen to open after a tap on a push while the app
/// is open (`/reminders`, `/inventory`).
void listenPushOpens(void Function(String route) handler) =>
    impl.onOpen(handler);
