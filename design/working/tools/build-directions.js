// node build-directions.js <projectRoot> <commentary.json> [--skip-images]
// Reads directions/<slug>/{*.png,direction.json}, writes <projectRoot>/visual-directions/{index.html,img/*.jpg}
const fs = require('fs');
const path = require('path');
const Jimp = require('jimp');

const root = process.argv[2];
const commentary = JSON.parse(fs.readFileSync(process.argv[3], 'utf8'));
const skipImages = process.argv.includes('--skip-images');
const outDir = path.join(root, 'visual-directions');
const imgDir = path.join(outDir, 'img');
fs.mkdirSync(imgDir, { recursive: true });

const DIRS = [
  { slug: 'painted-jug', letter: 'A' },
  { slug: 'watercolour-day', letter: 'B' },
  { slug: 'sticker-book', letter: 'C' },
  { slug: 'stamp-card', letter: 'D' },
];
const FILES = [
  { key: 'hello', label: 'First screen', max: 1400 },
  { key: 'today', label: 'Today', max: 1400 },
  { key: 'done', label: 'Day finished', max: 1400 },
  { key: 'icon', label: 'App icon', max: 1024 },
  { key: 'logo', label: 'Logo and palette', max: 1600 },
  { key: 'rewards', label: 'Milestone rewards', max: 1400 },
];
const esc = s => String(s == null ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

async function prep(d) {
  d.img = {};
  for (const f of FILES) {
    const src = path.join(root, 'directions', d.slug, f.key + '.png');
    if (!fs.existsSync(src)) continue;
    const name = `${d.slug}-${f.key}.jpg`;
    const dst = path.join(imgDir, name);
    let w, h;
    if (skipImages && fs.existsSync(dst)) {
      const im = await Jimp.read(dst); w = im.bitmap.width; h = im.bitmap.height;
    } else {
      const im = await Jimp.read(src);
      if (Math.max(im.bitmap.width, im.bitmap.height) > f.max) im.scaleToFit(f.max, f.max);
      im.background(0xffffffff).quality(88);
      await im.writeAsync(dst);
      w = im.bitmap.width; h = im.bitmap.height;
    }
    d.img[f.key] = { src: 'img/' + name, w, h, label: f.label };
  }
  try { d.meta = JSON.parse(fs.readFileSync(path.join(root, 'directions', d.slug, 'direction.json'), 'utf8')); } catch (e) { d.meta = {}; }
  d.c = commentary.directions[d.slug] || {};
}

const zoom = (im, alt, cls = '') => im
  ? `<button class="zoom ${cls}" type="button" data-full="${im.src}" aria-label="Enlarge: ${esc(alt)}"><img src="${im.src}" width="${im.w}" height="${im.h}" alt="${esc(alt)}" loading="lazy"></button>`
  : `<div class="missing ${cls}">Not delivered</div>`;

function section(d) {
  const name = d.c.name || d.meta.name || d.slug;
  const pal = (d.meta.palette || []).slice(0, 7).map(p => `<li><i style="background:${esc(p.hex)}"></i><span>${esc(p.name)}</span></li>`).join('');
  const type = d.c.type ? `<p class="type"><b>Suggested type:</b> ${esc(d.c.type)}</p>` : '';
  const screen = k => `<figure class="screen">${zoom(d.img[k], `${name}, ${FILES.find(f => f.key === k).label.toLowerCase()} screen`)}<figcaption>${FILES.find(f => f.key === k).label}</figcaption></figure>`;
  const ic = d.img.icon;
  const iconAt = (px, label) => `<div class="icon-at"><span class="ico" style="width:${px}px;height:${px}px">${ic ? `<img src="${ic.src}" alt="" width="${px}" height="${px}">` : ''}</span><small>${label}</small></div>`;
  return `
<section class="dir" id="${d.letter.toLowerCase()}" aria-labelledby="h-${d.letter}">
  <header class="dir-head">
    <span class="letter" aria-hidden="true">${d.letter}</span>
    <div>
      <h2 id="h-${d.letter}">${esc(name)}</h2>
      <p class="idea">${esc(d.c.idea || d.meta.idea || '')}</p>
    </div>
  </header>
  <div class="screens">${screen('hello')}${screen('today')}${screen('done')}</div>
  <div class="sheets">
    <figure class="plate icons">
      <div class="icon-row">${iconAt(104, 'Large')}${iconAt(60, 'Home screen')}${iconAt(29, 'Settings')}</div>
      <figcaption>App icon at three sizes${ic ? ` · <button class="link zoom-link" type="button" data-full="${ic.src}">enlarge</button>` : ''}</figcaption>
    </figure>
    <figure class="plate">${zoom(d.img.logo, `${name}, logo and palette sheet`)}<figcaption>Logo and palette</figcaption></figure>
    <figure class="plate">${zoom(d.img.rewards, `${name}, nine milestone rewards`)}<figcaption>Rewards for days 1 to 75</figcaption></figure>
  </div>
  <div class="notes">
    <div><h3>Why it would stick</h3><p>${esc(d.c.stick || '')}</p></div>
    <div><h3>Where it could fail</h3><p>${esc(d.c.risk || '')}</p></div>
    <div><h3>What building it takes</h3><p>${esc(d.c.build || '')}</p></div>
  </div>
  <div class="foot">
    ${pal ? `<ul class="pal" aria-label="Palette">${pal}</ul>` : ''}
    ${type}
    ${d.c.flaws ? `<p class="flaws"><b>Flaws in these drafts:</b> ${esc(d.c.flaws)}</p>` : ''}
  </div>
</section>`;
}

function overview(ds) {
  return `<ol class="overview">${ds.map(d => `
  <li><a href="#${d.letter.toLowerCase()}">
    <span class="ov-img">${d.img.today ? `<img src="${d.img.today.src}" alt="" width="${d.img.today.w}" height="${d.img.today.h}">` : ''}</span>
    <span class="ov-cap"><span class="letter sm" aria-hidden="true">${d.letter}</span><span><b>${esc(d.c.name || d.meta.name || d.slug)}</b><small>${esc(d.c.short || '')}</small></span></span>
  </a></li>`).join('')}</ol>`;
}

const css = fs.readFileSync(path.join(__dirname, 'directions.css'), 'utf8');
const js = fs.readFileSync(path.join(__dirname, 'directions.client.js'), 'utf8');

(async () => {
  for (const d of DIRS) await prep(d);
  const html = `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Daily Challenge visual directions</title>
<meta name="claude:search" content="${esc(commentary.search)}">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Schibsted+Grotesk:wght@400;500;600;700;800&display=swap" rel="stylesheet">
<style>
${css}
</style>
</head>
<body>
<main class="wrap">
  <header class="top">
    <p class="eyebrow">Daily Challenge · visual directions · round 1</p>
    <h1>${esc(commentary.title)}</h1>
    <p class="lede">${esc(commentary.lede)}</p>
  </header>
  ${overview(DIRS)}
  ${DIRS.map(section).join('\n')}
  <section class="rec" aria-labelledby="h-rec">
    <h2 id="h-rec">My recommendation</h2>
    ${commentary.recommendation.map(p => `<p>${esc(p)}</p>`).join('\n    ')}
  </section>
  <section class="pick" aria-labelledby="h-pick">
    <h2 id="h-pick">Your pick</h2>
    <p>Choose one, or say which parts to combine. Then copy the answer and paste it into our chat.</p>
    <form id="pickForm">
      <fieldset>
        <legend>Direction</legend>
        ${DIRS.map(d => `<label class="opt"><input type="radio" name="pick" id="pick-${d.letter}" value="${d.letter} · ${esc(d.c.name || d.slug)}"><span><b>${d.letter}</b> ${esc(d.c.name || d.slug)}</span></label>`).join('\n        ')}
        <label class="opt"><input type="radio" name="pick" id="pick-mix" value="A mix"><span>A mix of several</span></label>
        <label class="opt"><input type="radio" name="pick" id="pick-none" value="None of these"><span>None of these</span></label>
      </fieldset>
      <label for="pickNotes">What would you change?</label>
      <textarea id="pickNotes" rows="5" placeholder="For example: the lettering from D with the character from A, and a calmer blue."></textarea>
      <div class="pick-actions"><button type="submit" class="primary">Copy my answer</button><span id="pickStatus" role="status"></span></div>
      <textarea id="pickOut" rows="4" readonly hidden aria-label="Your answer, ready to copy"></textarea>
    </form>
  </section>
  <footer class="credits"><p>${esc(commentary.credits)}</p></footer>
</main>
<dialog id="lb" aria-label="Enlarged image"><button type="button" id="lbClose" class="lb-close">Close</button><img id="lbImg" alt=""></dialog>
<script>
${js}
</script>
<script type="module">const h=self.claude?.hot,$=i=>document.getElementById(i),v=e=>/checkbox|radio/.test(e.type)?e.checked:e.value,was={},t={},L=new Promise(r=>addEventListener('DOMContentLoaded',r)).then(()=>document.querySelectorAll('#pickNotes').forEach(e=>{was[e.id]=v(e)}));let n=0;for(const x of['keydown','pointerdown'])addEventListener(x,e=>e.isTrusted&&(n=0),true);addEventListener('input',e=>{t[e.target.id]=1;h?.snapshot(()=>({_:Object.keys(t).filter(i=>i in was&&$(i)).map(i=>[i,was[i],v($(i))]),n:n+1}))},true);h?.ready(async d=>{await L;if((n=d.n|0)<9)d._?.forEach(([i,a,b])=>{const e=$(i),c=e&&v(e);if(e&&was[i]===a&&c!==b)if(b===!!b)e.click();else if(e.value=b,e.value!==b)e.value=c;else for(const x of['input','change'])e.dispatchEvent(new Event(x,{bubbles:true}))})})</script>
</body>
</html>
`;
  fs.writeFileSync(path.join(outDir, 'index.html'), html);
  const sizes = fs.readdirSync(imgDir).map(f => fs.statSync(path.join(imgDir, f)).size);
  console.log('wrote', path.join(outDir, 'index.html'), html.length, 'bytes;', sizes.length, 'images,', Math.round(sizes.reduce((a, b) => a + b, 0) / 1024), 'KB');
  for (const d of DIRS) console.log(d.letter, d.slug, Object.keys(d.img).join(',') || 'NO IMAGES', '| meta:', Object.keys(d.meta).length ? 'yes' : 'no');
})();
