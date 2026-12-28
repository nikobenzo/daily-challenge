// node tools/make_page.js
// Writes out/page/index.html: the viewer page with three.js taken from the public CDN instead of
// viewer/lib, for publishing. Same version; the CDN files are byte-identical to the bundled ones
// (compare sha256 of viewer/lib/* with https://cdn.jsdelivr.net/npm/three@0.170.0/...).
// Everything else on the page (viewer.js, viewer.css, look.json, jug.glb, jug.json, img/) is
// published from viewer/ as it is.
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..');
const CDN = 'https://cdn.jsdelivr.net/npm/three@0.170.0/';
const local = '{"imports":{"three":"./lib/three.module.js","three/addons/":"./lib/addons/"}}';
const cdn = JSON.stringify({ imports: { three: CDN + 'build/three.module.js', 'three/addons/': CDN + 'examples/jsm/' } });

const src = fs.readFileSync(path.join(root, 'viewer/index.html'), 'utf8');
if (!src.includes(local)) throw new Error('import map not found in viewer/index.html');
const out = src.replace(local, cdn).replace('MIT licence, bundled with this page', 'MIT licence');
fs.mkdirSync(path.join(root, 'out/page'), { recursive: true });
fs.writeFileSync(path.join(root, 'out/page/index.html'), out);
console.log('wrote out/page/index.html', out.length, 'bytes');
