import 'dart:js_interop';

extension type _MediaQueryList(JSObject _) implements JSObject {
  external bool get matches;
}

@JS('window.matchMedia')
external _MediaQueryList _matchMedia(String query);

@JS('navigator.standalone')
external bool? get _iosStandalone;

/// Opened from the home screen (`display-mode: standalone`, or Safari's own
/// `navigator.standalone`).
bool get isStandaloneWebApp =>
    _matchMedia('(display-mode: standalone)').matches ||
    (_iosStandalone ?? false);
