// Static server for build/web (preview and testing on a phone in the same
// Wi-Fi). Compresses text and wasm with gzip and answers 304 by ETag, so a
// second launch does not download the ~12 MB again. Hosting must do the
// same (see docs/progress/code.md, «Скорость web»).
const http = require('http'), fs = require('fs'), path = require('path'), zlib = require('zlib');
const root = path.join(__dirname, '..', 'build', 'web');
const types = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json', '.png': 'image/png', '.jpg': 'image/jpeg', '.webp': 'image/webp', '.svg': 'image/svg+xml', '.wasm': 'application/wasm', '.ttf': 'font/ttf', '.otf': 'font/otf', '.css': 'text/css', '.txt': 'text/plain; charset=utf-8' };
// PNG, JPEG and WebP are already compressed.
const compressible = new Set(['.html', '.js', '.mjs', '.json', '.svg', '.wasm', '.ttf', '.otf', '.css', '.txt', '.symbols']);
const gzipped = new Map(); // file → { mtime, body }

http.createServer((req, res) => {
  let file = path.join(root, decodeURIComponent(req.url.split('?')[0]));
  if (!file.startsWith(root) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) file = path.join(root, 'index.html');
  const stat = fs.statSync(file);
  const ext = path.extname(file);
  const etag = `"${stat.size.toString(16)}-${stat.mtimeMs.toString(16)}"`;
  const headers = {
    'Content-Type': types[ext] || 'application/octet-stream',
    // File names are not hashed: always revalidate, 304 when unchanged.
    'Cache-Control': 'no-cache',
    ETag: etag,
    Vary: 'Accept-Encoding',
  };
  if (req.headers['if-none-match'] === etag) {
    res.writeHead(304, headers);
    return res.end();
  }
  const gzip = compressible.has(ext) && /\bgzip\b/.test(req.headers['accept-encoding'] || '');
  if (!gzip) {
    res.writeHead(200, { ...headers, 'Content-Length': stat.size });
    return fs.createReadStream(file).pipe(res);
  }
  let cached = gzipped.get(file);
  if (!cached || cached.mtime !== stat.mtimeMs) {
    cached = { mtime: stat.mtimeMs, body: zlib.gzipSync(fs.readFileSync(file), { level: 6 }) };
    gzipped.set(file, cached);
  }
  res.writeHead(200, { ...headers, 'Content-Encoding': 'gzip', 'Content-Length': cached.body.length });
  res.end(cached.body);
}).listen(process.env.PORT || 5180);
