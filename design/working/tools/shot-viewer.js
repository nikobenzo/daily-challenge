// node shot-viewer.js <viewerDir> <outDir> [steps.json]
// Serves <viewerDir> on a local port for the length of this script, opens it in headless Chromium with
// software WebGL, runs the steps and saves screenshots. Steps: [{name, eval?, wait?, clip?:"stage"|"page", width?, height?, dark?}]
const http = require('http');
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright-core');

const [dir, outDir, stepsFile] = process.argv.slice(2);
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json', '.glb': 'model/gltf-binary', '.jpg': 'image/jpeg', '.png': 'image/png' };
const server = http.createServer((req, res) => {
  let p = path.join(dir, decodeURIComponent(req.url.split('?')[0].replace(/\/$/, '/index.html')));
  // INDEX_HTML=<file> serves another file as the page (the published variant that loads three.js from the CDN)
  if (process.env.INDEX_HTML && p === path.join(dir, 'index.html')) { res.writeHead(200, { 'content-type': 'text/html' }); return fs.createReadStream(process.env.INDEX_HTML).pipe(res); }
  if (!p.startsWith(path.resolve(dir)) || !fs.existsSync(p)) { res.writeHead(404); return res.end('not found'); }
  res.writeHead(200, { 'content-type': TYPES[path.extname(p)] || 'application/octet-stream' });
  fs.createReadStream(p).pipe(res);
});

(async () => {
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const url = `http://127.0.0.1:${server.address().port}/`;
  const steps = stepsFile ? JSON.parse(fs.readFileSync(stepsFile, 'utf8')) : [{ name: 'default', wait: 800 }];
  fs.mkdirSync(outDir, { recursive: true });
  const browser = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist', '--enable-webgl'] });
  const errors = [];
  let ctx, page, key = '';
  for (const s of steps) {
    const k = `${s.width || 1280}x${s.height || 860}:${s.dark ? 'd' : 'l'}`;
    if (k !== key) {
      if (ctx) await ctx.close();
      ctx = await browser.newContext({ viewport: { width: s.width || 1280, height: s.height || 860 }, colorScheme: s.dark ? 'dark' : 'light', deviceScaleFactor: 1 });
      page = await ctx.newPage();
      // This machine's browser cannot reach the CDN: answer its three.js requests from the bundled,
      // byte-identical copies, so the CDN page's import map and module paths are still exercised.
      await page.route('https://cdn.jsdelivr.net/npm/three@0.170.0/**', (route) => {
        const rel = new URL(route.request().url()).pathname.replace('/npm/three@0.170.0/', '').replace(/^build\//, '').replace(/^examples\/jsm\//, 'addons/');
        const f = path.join(dir, 'lib', rel);
        console.log('CDN', rel, fs.existsSync(f) ? 'ok' : 'MISSING');
        if (fs.existsSync(f)) route.fulfill({ status: 200, contentType: 'text/javascript', headers: { 'access-control-allow-origin': '*' }, body: fs.readFileSync(f) });
        else route.fulfill({ status: 404, body: 'not found' });
      });
      page.on('pageerror', (e) => errors.push('pageerror: ' + e.message));
      page.on('console', (m) => { if (m.type() === 'error') errors.push('console: ' + m.text()); });
      page.on('requestfailed', (r) => errors.push('requestfailed: ' + r.url()));
      await page.goto(url, { waitUntil: 'load' });
      try {
        await page.waitForFunction(() => (window.__jug && window.__jug.ready) || !document.getElementById('stageFallback').hidden, null, { timeout: 90000 });
      } catch (e) {
        console.log('TIMEOUT waiting for the viewer. Errors so far:\n' + [...new Set(errors)].join('\n'));
        console.log('STATE', await page.evaluate(() => JSON.stringify({ jug: !!window.__jug, ready: window.__jug && window.__jug.ready })));
        throw e;
      }
      const info = await page.evaluate(() => ({ ready: window.__jug.ready, clips: window.__jug.clipNames, fallback: document.getElementById('stageFallbackText').textContent, sw: document.documentElement.scrollWidth, vw: innerWidth }));
      console.log('LOADED', k, JSON.stringify(info));
      key = k;
    }
    if (s.eval) await page.evaluate(s.eval);
    // Software WebGL is slow: wait for a few real frames after the change instead of a fixed time.
    const before = await page.evaluate(() => window.__jug.frames || 0);
    await page.waitForFunction((n) => (window.__jug.frames || 0) >= n, before + (s.frames || 4), { timeout: 120000, polling: 250 });
    if (s.wait) await page.waitForTimeout(s.wait);
    // Stop the draw loop while capturing, or the software renderer starves the screenshot.
    await page.evaluate(() => { window.__jug.hold = true; });
    await page.waitForTimeout(400);
    const file = path.join(outDir, s.name + '.jpg');
    if (s.clip === 'page') await page.screenshot({ path: file, fullPage: true, type: 'jpeg', quality: 86, timeout: 120000 });
    else {
      const r = await page.evaluate(() => { const b = document.getElementById('stage').getBoundingClientRect(); return { x: b.x + scrollX, y: b.y + scrollY, width: b.width, height: b.height }; });
      await page.screenshot({ path: file, type: 'jpeg', quality: 90, clip: r, timeout: 120000 });
    }
    await page.evaluate(() => { window.__jug.hold = false; });
    console.log('SHOT', file);
  }
  await browser.close();
  server.close();
  console.log(errors.length ? 'ERRORS\n' + [...new Set(errors)].join('\n') : 'no page errors');
})().catch((e) => { console.error(e); server.close(); process.exit(1); });
