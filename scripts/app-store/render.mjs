// Render a single panoramic poster at each store resolution, then cut it into
// six equal frames. No app builds, real records, browser profiles or network.
import {createHash} from 'node:crypto';
import {mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {join, relative} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {parseArgs} from 'node:util';
import {chromium} from 'playwright';
import sharp from 'sharp';

const root = fileURLToPath(new URL('../../', import.meta.url));
const gallery = join(root, 'docs/screenshots/app-store/marketing');
const header = join(gallery, 'header');
const sizes = {'iphone-6.9': [1320, 2868], 'iphone-medium': [1206, 2622]};
const frames = JSON.parse(readFileSync(join(gallery, 'frames.json')));
const {values: options} = parseArgs({options: {
  header: {type: 'boolean'}, size: {type: 'string'}, frame: {type: 'string'}
}});
if (options.header && (options.frame || options.size)) throw Error('Header exports have no screenshot filters');
if (options.size && !Object.hasOwn(sizes, options.size)) throw Error('Unknown screenshot size');
if (options.frame && !frames.some(frame => frame.id === options.frame)) throw Error('Unknown frame');

const sha = data => createHash('sha256').update(data).digest('hex');
const manifest = (dir, entries) =>
  writeFileSync(join(dir, 'render-manifest.json'), JSON.stringify(entries, null, 2) + '\n');

async function render(browser, dir, data, width, height) {
  const page = await browser.newPage({viewport: {width, height}, offline: true});
  try {
    await page.addInitScript(config => window.storeArt = config, data);
    await page.goto(pathToFileURL(join(dir, 'template.html')).href);
    const {images, bounds} = await page.evaluate(async () => {
      await document.fonts.ready;
      if (!document.fonts.check('820 100px "Inter Tight"')) throw Error('Missing Inter Tight');
      await Promise.all([...document.images].map(image => image.decode()));
      function check(element, safe) {
        const {x, y, width, height} = element.getBoundingClientRect();
        const [left, top, w, h] = safe;
        if (x < left || y < top || x + width > left + w || y + height > top + h) {
          throw Error('Outside safe area: ' + (element.textContent || element.className));
        }
        return [x, y, width, height].map(Math.round);
      }
      const bounds = storeArt.safe_area
        ? [...document.querySelectorAll('h1 span,.jug')].map(el => check(el, storeArt.safe_area))
        : [...document.querySelectorAll('section')].map((section, index) => {
            const width = innerWidth / storeArt.length;
            const safe = [index * width + 56, 56, width - 112, innerHeight - 112];
            return [...section.querySelectorAll('h1 span,p')].map(el => check(el, safe));
          });
      if (!bounds.length) throw Error('Empty render');
      return {images: [...new Set([...document.images].map(i => i.src))], bounds};
    });
    const inputs = Object.fromEntries(images.map(url => {
      const file = fileURLToPath(url);
      return [relative(root, file), sha(readFileSync(file))];
    }));
    return {png: await page.screenshot(), bounds, inputs};
  } finally {
    await page.close();
  }
}

async function exportPNG(image, filename, size) {
  const info = await image.removeAlpha().png().toFile(filename);
  if (info.width !== size[0] || info.height !== size[1] || info.channels !== 3) {
    throw Error('Wrong dimensions or colour mode: ' + filename);
  }
  const output = relative(root, filename);
  console.log(output);
  return {output, size, mode: 'RGB', bytes: info.size, sha256: sha(readFileSync(filename))};
}

async function renderGallery(browser) {
  const entries = [];
  for (const [name, [width, height]] of Object.entries(sizes)) {
    if (options.size && options.size !== name) continue;
    const directory = join(gallery, name);
    mkdirSync(directory, {recursive: true});
    const {png, bounds, inputs} = await render(browser, gallery, frames, width * frames.length, height);
    const outputs = [];
    for (const [index, frame] of frames.entries()) {
      if (options.frame && options.frame !== frame.id) continue;
      const image = sharp(png).extract({left: width * index, top: 0, width, height});
      const path = join(directory, frame.id + '.png');
      const exported = await exportPNG(image, path, [width, height]);
      outputs.push({...exported, source: frame.source, caption_bounds_in_poster: bounds[index]});
    }
    if (!options.frame) {
      entries.push({name, inputs, outputs});
      const tile = 308, gap = 14, h = Math.round(height * tile / width);
      const strip = await sharp(png).resize(tile * frames.length, h).png().toBuffer();
      writeFileSync(join(gallery, 'contact-sheet-' + name + '.png'), strip);
      const mask = Buffer.from(`<svg width="${tile}" height="${h}"><rect width="100%" height="100%" rx="49"/></svg>`);
      const layers = await Promise.all(frames.map(async (_, index) => ({
        input: await sharp(strip).extract({left: index * tile, top: 0, width: tile, height: h})
          .composite([{input: mask, blend: 'dest-in'}]).png().toBuffer(),
        left: gap + index * (tile + gap), top: gap
      })));
      await sharp({create: {width: layers.at(-1).left + tile + gap, height: h + 2 * gap,
        channels: 3, background: 'white'}}).composite(layers)
        .toFile(join(gallery, 'gallery-preview-' + name + '.png'));
    }
  }
  if (!options.frame && !options.size) manifest(gallery, entries);
}

async function renderHeaders(browser) {
  const config = JSON.parse(readFileSync(join(header, 'header.json')));
  const entries = [];
  for (const asset of config.exports) {
    const {png, bounds, inputs} = await render(browser, header, {...config, ...asset}, ...asset.size);
    const prefix = join(header, asset.id);
    const exported = await exportPNG(sharp(png), prefix + '.png', asset.size);
    entries.push({...exported, inputs, safe_area: asset.safe_area, key_content_bounds: bounds});
    const [left, top, width, height] = asset.safe_area;
    const crop = sharp(png).extract({left, top, width, height});
    await crop.clone().toFile(prefix + '-safe-area-crop.png');
    await crop.resize(402).toFile(prefix + '-iphone-crop-preview.png');
    const guide = Buffer.from(`<svg width="${width}" height="${height}">
      <rect width="100%" height="100%" fill="none" stroke="#ff8800" stroke-width="12"/></svg>`);
    const preview = await sharp(png).composite([{input: guide, left, top}]).png().toBuffer();
    await sharp(preview).resize(1311, 738, {fit: 'inside'}).toFile(prefix + '-safe-area-preview.png');
  }
  manifest(header, entries);
}

const browser = await chromium.launch();
try {
  if (options.header) await renderHeaders(browser);
  else await renderGallery(browser);
} finally {
  await browser.close();
}
