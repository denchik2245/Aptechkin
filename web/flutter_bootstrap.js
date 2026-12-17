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
  if (new URL(document.baseURI).pathname === '/demo/') {
    _flutter.loader.load();
    return;
  }
  var choice = null;
  try {
    var param = new URLSearchParams(location.search).get('wasm');
    if (param === '1' || param === '0') localStorage.setItem('aptechkin.wasm', param);
    if (param === 'auto') localStorage.removeItem('aptechkin.wasm');
    choice = localStorage.getItem('aptechkin.wasm');
  } catch (e) {}
  // Drawing resolution, to test smoothness on iPhone: Flutter draws every
  // frame itself, and at the iPhone's 3x it is ~3 million pixels per frame.
  //   ?dpr=2    — draw at 2x (2.25 times fewer pixels), ?dpr=1.5 — 1.5x,
  //   ?dpr=0    — back to the screen's own density.
  // Remembered on this device; only ever lowers the density.
  try {
    var dpr = new URLSearchParams(location.search).get('dpr');
    if (dpr === '0') localStorage.removeItem('aptechkin.dpr');
    else if (dpr && Number(dpr) >= 1) localStorage.setItem('aptechkin.dpr', dpr);
    var cap = Number(localStorage.getItem('aptechkin.dpr'));
    var screenDpr = window.devicePixelRatio;
    if (cap >= 1 && cap < screenDpr) {
      Object.defineProperty(window, 'devicePixelRatio', {
        configurable: true,
        get: function () { return cap; },
      });
    }
  } catch (e) {}
  var config = {};
  if (choice === '1') config.wasmAllowList = { webkit: true, blink: true, gecko: true };
  if (choice === '0') config.wasmAllowList = { webkit: false, blink: false, gecko: false };
  _flutter.loader.load({ config: config });
})();
