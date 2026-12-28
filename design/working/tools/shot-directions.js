// node shot-directions.js <index.html> <outDir> — desktop full page (scaled), one mobile slice set, overflow report
const { chromium } = require('playwright-core');
const path = require('path');
const fs = require('fs');
const file = process.argv[2], out = process.argv[3];
fs.mkdirSync(out, { recursive: true });
(async () => {
  const browser = await chromium.launch();
  const errs = [];
  for (const [label, w, h, scheme] of [['desk', 1280, 900, 'light'], ['desk-dark', 1280, 900, 'dark'], ['phone', 390, 844, 'light']]) {
    const ctx = await browser.newContext({ viewport: { width: w, height: h }, colorScheme: scheme, deviceScaleFactor: 1 });
    const page = await ctx.newPage();
    page.on('pageerror', e => errs.push(label + ' pageerror: ' + e.message));
    await page.goto('file://' + path.resolve(file), { waitUntil: 'networkidle' });
    await page.addStyleTag({ content: 'html{scroll-behavior:auto!important}' });
    await page.evaluate(async () => { await document.fonts.ready; for (const im of document.images) { im.loading = 'eager'; } await Promise.all([...document.images].map(im => im.complete ? 0 : new Promise(r => { im.onload = im.onerror = r; }))); });
    const r = await page.evaluate(() => ({ sw: document.documentElement.scrollWidth, vw: document.documentElement.clientWidth, h: document.documentElement.scrollHeight, broken: [...document.images].filter(i => !i.naturalWidth).length, imgs: document.images.length }));
    console.log(label, JSON.stringify(r));
    await page.screenshot({ path: path.join(out, label + '.jpg'), type: 'jpeg', quality: 70, fullPage: true });
    await ctx.close();
  }
  console.log(errs.length ? errs.join('\n') : 'no page errors');
  await browser.close();
})().catch(e => { console.error('FAILED', e.message.split('\n')[0]); process.exit(1); });
