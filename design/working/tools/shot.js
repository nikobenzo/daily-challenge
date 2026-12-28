const { chromium } = require('playwright-core');
const path = require('path');
const fs = require('fs');
const file = process.argv[2];
const out = process.argv[3];
const mode = process.argv[4] || 'all';
fs.mkdirSync(out, { recursive: true });

async function overflow(page, label) {
  const r = await page.evaluate(() => {
    const vw = document.documentElement.clientWidth;
    const bad = [];
    for (const el of document.querySelectorAll('body *')) {
      const b = el.getBoundingClientRect();
      if (b.width === 0 || b.height === 0) continue;
      if (b.right > vw + 1 || b.left < -1) {
        let p = el, clipped = false;
        while ((p = p.parentElement) && p !== document.body) {
          const s = getComputedStyle(p);
          if (/(hidden|auto|scroll|clip)/.test(s.overflowX)) { clipped = true; break; }
        }
        if (!clipped) bad.push((el.id ? '#' + el.id : el.tagName.toLowerCase() + '.' + String(el.className).split(' ')[0]) + ' ' + Math.round(b.left) + '..' + Math.round(b.right));
      }
    }
    return { vw, sw: document.documentElement.scrollWidth, h: document.documentElement.scrollHeight, bad: bad.slice(0, 12) };
  });
  console.log(label, JSON.stringify(r));
  return r;
}

(async () => {
  const browser = await chromium.launch();
  const errs = [];
  const mk = async (w, h, scheme) => {
    const ctx = await browser.newContext({ viewport: { width: w, height: h }, colorScheme: scheme, deviceScaleFactor: 1 });
    const page = await ctx.newPage();
    page.on('pageerror', e => errs.push('pageerror: ' + e.message));
    page.on('console', m => { if (m.type() === 'error') errs.push('console: ' + m.text()); });
    await page.goto('file://' + path.resolve(file), { waitUntil: 'networkidle' });
    await page.evaluate(() => document.fonts.ready);
    return page;
  };
  const slices = async (page, prefix, vh) => {
    const h = await page.evaluate(() => document.documentElement.scrollHeight);
    let i = 0;
    for (let y = 0; y < h; y += vh - 60) {
      await page.evaluate(yy => window.scrollTo(0, yy), y);
      await page.waitForTimeout(450);
      await page.screenshot({ path: path.join(out, `${prefix}-${String(i).padStart(2, '0')}.jpg`), type: 'jpeg', quality: 72 });
      i++;
    }
    console.log(prefix, 'slices', i, 'height', h);
  };

  if (mode === 'all' || mode === 'desktop') {
    const page = await mk(1280, 900, 'dark');
    await overflow(page, 'desktop-1280');
    const fonts = await page.evaluate(() => [...document.fonts].filter(f => f.status === 'loaded').map(f => f.family).filter((v, i, a) => a.indexOf(v) === i));
    console.log('fonts loaded', fonts.join(', '));
    await slices(page, 'd', 900);
    await page.close();
  }
  if (mode === 'all' || mode === 'ob') {
    const page = await mk(1280, 900, 'dark');
    await page.locator('#ob').scrollIntoViewIfNeeded();
    for (let s = 1; s <= 6; s++) {
      await page.waitForTimeout(1300);
      if (s === 2) { await page.click('#obPour'); await page.click('#obPour'); await page.waitForTimeout(900); }
      await page.locator('#ob').screenshot({ path: path.join(out, `ob-${s}.jpg`), type: 'jpeg', quality: 80 });
      if (s < 6) await page.click('#obNext');
    }
    // Today demo finished state
    await page.locator('#todayDemo').scrollIntoViewIfNeeded();
    await page.click('#tPour'); await page.click('#tPour');
    await page.click('#todayDemo .ring[data-k="walk"]'); await page.click('#todayDemo .ring[data-k="read"]');
    await page.waitForTimeout(1200);
    await page.locator('#todayDemo').screenshot({ path: path.join(out, 'today-done.jpg'), type: 'jpeg', quality: 80 });
    await page.close();
  }
  if (mode === 'all' || mode === 'mobile') {
    const page = await mk(390, 844, 'dark');
    await overflow(page, 'mobile-390');
    await slices(page, 'm', 844);
    await page.close();
    const tab = await mk(768, 900, 'dark');
    await overflow(tab, 'tablet-768');
    await tab.close();
  }
  if (mode === 'all' || mode === 'light') {
    const page = await mk(1280, 900, 'light');
    for (const [i, id] of ['app-today', 'first-run', 'nudges', 'rewards', 'plan'].entries()) {
      await page.evaluate(x => document.getElementById(x).scrollIntoView(), id);
      await page.waitForTimeout(500);
      await page.screenshot({ path: path.join(out, `l-${i}-${id}.jpg`), type: 'jpeg', quality: 72 });
    }
    await page.close();
  }
  console.log(errs.length ? 'ERRORS:\n' + errs.join('\n') : 'no page errors');
  await browser.close();
})().catch(e => { console.error('FAILED', e.message.split('\n').slice(0, 6).join('\n')); process.exit(1); });
