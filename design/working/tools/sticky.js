const { chromium } = require('playwright-core');
const path = require('path');
(async () => {
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 900 }, colorScheme: 'light' });
  const page = await ctx.newPage();
  await page.goto('file://' + path.resolve(process.argv[2]), { waitUntil: 'networkidle' });
  const sb = await page.evaluate(() => getComputedStyle(document.documentElement).scrollBehavior);
  console.log('scroll-behavior', sb);
  for (const id of ['nudges', 'rewards', 'plan']) {
    await page.evaluate(x => document.getElementById(x).scrollIntoView(), id);
    for (const wait of [100, 1500]) {
      await page.waitForTimeout(wait);
      const r = await page.evaluate(x => ({
        barTop: Math.round(document.querySelector('.top').getBoundingClientRect().top),
        secTop: Math.round(document.getElementById(x).getBoundingClientRect().top),
        y: Math.round(scrollY),
      }), id);
      console.log(id, 'after', wait, JSON.stringify(r));
    }
  }
  await page.screenshot({ path: process.argv[3], type: 'jpeg', quality: 72 });
  // slider thumb and the two gaps fixed earlier
  const gaps = await page.evaluate(() => {
    const g = s => Math.round(parseFloat(getComputedStyle(document.querySelector(s)).marginTop));
    return { rules: g('.rules'), layers: g('.layers') };
  });
  console.log('gaps', JSON.stringify(gaps));
  await browser.close();
})().catch(e => { console.error('FAILED', e.message.split('\n')[0]); process.exit(1); });
