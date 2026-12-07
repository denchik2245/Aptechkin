import 'dart:convert';
import 'dart:js_interop';

/// `window.aptechkinPush` of `web/push.js`; absent if the script did not
/// load (then everything says «unsupported»).
extension type _Push(JSObject _) implements JSObject {
  external JSString permission();
  external JSPromise<JSString?> enable();
  external JSPromise<JSString?> subscription();
  external JSPromise<JSString> shown();
  external void close(JSString tagsJson);
  external void onOpen(JSFunction handler);
}

@JS('window.aptechkinPush')
external _Push? get _push;

String permission() => _push?.permission().toDart ?? 'unsupported';

Future<String?> enable() async {
  final push = _push;
  if (push == null) return null;
  // `enable()` is called synchronously here, still inside the tap.
  final result = await push.enable().toDart;
  return result?.toDart;
}

Future<String?> subscription() async {
  final push = _push;
  if (push == null) return null;
  return (await push.subscription().toDart)?.toDart;
}

Future<List<({String tag, List<String> intakes})>> shown() async {
  final push = _push;
  if (push == null) return const [];
  try {
    final list = jsonDecode((await push.shown().toDart).toDart) as List;
    return [
      for (final item in list.cast<Map<String, Object?>>())
        (
          tag: item['tag'] as String? ?? '',
          intakes: [
            for (final ref in (item['intakes'] as List?) ?? const [])
              ref as String,
          ],
        ),
    ];
  } catch (_) {
    return const [];
  }
}

void close(List<String> tags) => _push?.close(jsonEncode(tags).toJS);

void onOpen(void Function(String route) handler) =>
    _push?.onOpen(((JSString route) => handler(route.toDart)).toJS);
