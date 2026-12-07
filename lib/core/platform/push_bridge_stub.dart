/// Native builds and tests: no web push.
String permission() => 'unsupported';

Future<String?> enable() async => null;

Future<String?> subscription() async => null;

Future<List<({String tag, List<String> intakes})>> shown() async => const [];

void close(List<String> tags) {}

void onOpen(void Function(String route) handler) {}
