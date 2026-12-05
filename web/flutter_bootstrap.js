{{flutter_js}}
{{flutter_build_config}}

// Which build runs: WebAssembly (faster start, lighter renderer) or
// JavaScript. Flutter turns WebAssembly off for WebKit — Safari and every
// iOS browser — so an iPhone gets the JavaScript build by default.
// Open the site once with
//   ?wasm=1     — WebAssembly on iPhone too,
//   ?wasm=0     — JavaScript everywhere (to compare),
//   ?wasm=auto  — back to Flutter's choice.
// The choice is remembered on this device. Needs `flutter build web --wasm`.
(function () {
  var choice = null;
  try {
    var param = new URLSearchParams(location.search).get('wasm');
    if (param === '1' || param === '0') localStorage.setItem('aptechkin.wasm', param);
    if (param === 'auto') localStorage.removeItem('aptechkin.wasm');
    choice = localStorage.getItem('aptechkin.wasm');
  } catch (e) {}
  var config = {};
  if (choice === '1') config.wasmAllowList = { webkit: true, blink: true, gecko: true };
  if (choice === '0') config.wasmAllowList = { webkit: false, blink: false, gecko: false };
  _flutter.loader.load({ config: config });
})();
