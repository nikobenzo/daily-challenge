// node build-jug.js <projectRoot> <commentary-jug.json>
// Reads directions2/<slug>/{*.png,direction.json}, writes <projectRoot>/jug-directions/{index.html,img/*.jpg}
const fs = require('fs');
const path = require('path');
const Jimp = require('jimp');

const root = process.argv[2];
const commentary = JSON.parse(fs.readFileSync(process.argv[3], 'utf8'));
const outDir = path.join(root, 'jug-directions');
const imgDir = path.join(outDir, 'img');
fs.mkdirSync(imgDir, { recursive: true });

const DIRS = [
  { slug: 'clean-cut', letter: '1' },
  { slug: 'midnight', letter: '2' },
  { slug: 'soft-3d', letter: '3' },
  { slug: 'soft-grain', letter: '4' },
];
const FILES = [
  { key: 'hello', label: 'First screen', max: 1400 },
  { key: 'today', label: 'Today', max: 1400 },
  { key: 'done', label: 'Day finished', max: 1400 },
  { key: 'poses', label: 'Character sheet', max: 1800 },
  { key: 'icon', label: 'App icon', max: 1024 },
  { key: 'logo', label: 'Logo and palette', max: 1600 },
  { key: 'rewards', label: 'Milestone badges', max: 1400 },
  { key: 'ios', label: 'On iPhone', max: 1800 },
  { key: 'system', label: 'Design system', max: 1800 },
];
const label = k => FILES.find(f => f.key === k).label;
const esc = s => String(s == null ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

async function prep(d) {
  d.img = {};
  for (const f of FILES) {
    const src = path.join(root, 'directions2', d.slug, f.key + '.png');
    if (!fs.existsSync(src)) continue;
    const name = `${d.slug}-${f.key}.jpg`;
    const im = await Jimp.read(src);
    if (Math.max(im.bitmap.width, im.bitmap.height) > f.max) im.scaleToFit(f.max, f.max);
    im.background(0xffffffff).quality(88);
    await im.writeAsync(path.join(imgDir, name));
    d.img[f.key] = { src: 'img/' + name, w: im.bitmap.width, h: im.bitmap.height };
  }
  try { d.meta = JSON.parse(fs.readFileSync(path.join(root, 'directions2', d.slug, 'direction.json'), 'utf8')); } catch (e) { d.meta = {}; }
  d.c = commentary.directions[d.slug] || {};
  d.name = d.c.name || d.meta.name || d.slug;
}

const zoom = (im, alt) => im
  ? `<button class="zoom" type="button" data-full="${im.src}" aria-label="Enlarge: ${esc(alt)}"><img src="${im.src}" width="${im.w}" height="${im.h}" alt="${esc(alt)}" loading="lazy"></button>`
  : `<div class="missing">Not delivered</div>`;
const plate = (d, k, cap, cls = '') => `<figure class="plate ${cls}">${zoom(d.img[k], `${d.name}, ${label(k).toLowerCase()}`)}<figcaption>${cap}</figcaption></figure>`;

function section(d) {
  const pal = (d.meta.palette || []).slice(0, 7).map(p => `<li><i style="background:${esc(p.hex)}"></i><span>${esc(p.name)}</span></li>`).join('');
  const screen = k => `<figure class="screen">${zoom(d.img[k], `${d.name}, ${label(k).toLowerCase()} screen`)}<figcaption>${label(k)}</figcaption></figure>`;
  const ic = d.img.icon;
  const iconAt = (px, lab) => `<div class="icon-at"><span class="ico" style="width:${px}px;height:${px}px">${ic ? `<img src="${ic.src}" alt="" width="${px}" height="${px}">` : ''}</span><small>${lab}</small></div>`;
  const moves = (d.c.moves || []).map(m => `<li>${esc(m)}</li>`).join('');
  return `
<section class="dir" id="d${d.letter}" aria-labelledby="h-${d.letter}">
  <header class="dir-head">
    <span class="letter" aria-hidden="true">${d.letter}</span>
    <div>
      <h2 id="h-${d.letter}">${esc(d.name)}</h2>
      <p class="idea">${esc(d.c.idea || d.meta.idea || '')}</p>
    </div>
  </header>
  <div class="screens">${screen('hello')}${screen('today')}${screen('done')}</div>
  <div class="wide">${plate(d, 'poses', 'Character sheet: twelve poses and one jump')}</div>
  <div class="sheets">
    <figure class="plate icons">
      <div class="icon-row">${iconAt(104, 'Large')}${iconAt(60, 'Home screen')}${iconAt(29, 'Settings')}</div>
      <figcaption>App icon at three sizes${ic ? ` · <button class="link" type="button" data-full="${ic.src}">enlarge</button>` : ''}</figcaption>
    </figure>
    ${plate(d, 'logo', 'Logo and palette')}
    ${plate(d, 'rewards', 'Badges for days 1 to 75')}
  </div>
  <div class="two-up">${plate(d, 'ios', 'Notification, widgets and Dynamic Island')}${plate(d, 'system', 'Starter design system, light and dark')}</div>
  <div class="notes">
    <div><h3>Why it fits</h3><p>${esc(d.c.fit || '')}</p></div>
    <div><h3>Where it could fail</h3><p>${esc(d.c.risk || '')}</p></div>
    <div><h3>What building it takes</h3><p>${esc(d.c.build || '')}</p></div>
  </div>
  ${moves ? `<div class="moves"><h3>How it would move</h3><ul>${moves}</ul></div>` : ''}
  <div class="foot">
    ${pal ? `<ul class="pal" aria-label="Palette">${pal}</ul>` : ''}
    ${d.c.type ? `<p class="type"><b>Suggested type:</b> ${esc(d.c.type)}</p>` : ''}
    ${d.c.flaws ? `<p class="flaws"><b>Flaws in these drafts:</b> ${esc(d.c.flaws)}</p>` : ''}
  </div>
</section>`;
}

function overview(ds) {
  return `<ol class="overview">${ds.map(d => `
  <li><a href="#d${d.letter}">
    <span class="ov-img">${d.img.today ? `<img src="${d.img.today.src}" alt="" width="${d.img.today.w}" height="${d.img.today.h}">` : ''}</span>
    <span class="ov-cap"><span class="letter sm" aria-hidden="true">${d.letter}</span><span><b>${esc(d.name)}</b><small>${esc(d.c.short || '')}</small></span></span>
  </a></li>`).join('')}</ol>`;
}

const css = fs.readFileSync(path.join(__dirname, 'directions.css'), 'utf8') + `
.wide{margin-top:28px}
.two-up{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:24px;margin-top:28px;align-items:start}
.moves{margin-top:28px}
.moves ul{margin:8px 0 0;padding-left:1.1em;display:grid;gap:4px;max-width:70ch}
@media (max-width:900px){.two-up{grid-template-columns:1fr}}
`;
const js = fs.readFileSync(path.join(__dirname, 'directions.client.js'), 'utf8');

(async () => {
  for (const d of DIRS) await prep(d);
  const html = `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Daily Challenge jug directions</title>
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
    <p class="eyebrow">Daily Challenge · visual directions · round 2</p>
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
        ${DIRS.map(d => `<label class="opt"><input type="radio" name="pick" id="pick-${d.letter}" value="${d.letter} · ${esc(d.name)}"><span><b>${d.letter}</b> ${esc(d.name)}</span></label>`).join('\n        ')}
        <label class="opt"><input type="radio" name="pick" id="pick-mix" value="A mix"><span>A mix of several</span></label>
        <label class="opt"><input type="radio" name="pick" id="pick-none" value="None of these"><span>None of these</span></label>
      </fieldset>
      <label for="pickNotes">What would you change?</label>
      <textarea id="pickNotes" rows="5" placeholder="For example: the character from 3 on the dark screens from 2, with warmer boots."></textarea>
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
  const files = fs.readdirSync(imgDir);
  const total = files.reduce((a, f) => a + fs.statSync(path.join(imgDir, f)).size, 0);
  console.log('wrote', path.join(outDir, 'index.html'), html.length, 'bytes;', files.length, 'images,', Math.round(total / 1024), 'KB');
  for (const d of DIRS) console.log(d.letter, d.slug, Object.keys(d.img).join(',') || 'NO IMAGES', '| meta:', Object.keys(d.meta).length ? 'yes' : 'no');
  fs.writeFileSync(path.join(outDir, 'files.json'), JSON.stringify([{ as: 'index.html', path: path.join(outDir, 'index.html') }].concat(files.map(f => ({ as: 'img/' + f, path: path.join(imgDir, f) })))));
})();
