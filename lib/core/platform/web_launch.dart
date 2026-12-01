import 'package:flutter/foundation.dart';

import 'web_launch_stub.dart'
    if (dart.library.js_interop) 'web_launch_web.dart'
    as impl;

/// The web version runs on an iPhone in a Safari tab, not from the home
/// screen. Safari sends web pushes only to a site opened from the home
/// screen, so the notifications prompt shows the «Как добавить на экран
/// «Домой»» steps instead (Figma 1356:16667).
bool get isIphoneSafariTab =>
    kIsWeb &&
    defaultTargetPlatform == TargetPlatform.iOS &&
    !impl.isStandaloneWebApp;
