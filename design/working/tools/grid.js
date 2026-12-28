// node grid.js <out.jpg> <cols> <cellWidth> <in1> <in2> ...  — lays images in a grid, each scaled to cellWidth
const Jimp = require('jimp');
(async () => {
  const [out, colsStr, wStr, ...ins] = process.argv.slice(2);
  const cols = +colsStr, cw = +wStr, gap = 12;
  const imgs = [];
  for (const f of ins) { const im = await Jimp.read(f); im.resize(cw, Jimp.AUTO); imgs.push(im); }
  const rows = Math.ceil(imgs.length / cols);
  const rowH = [];
  for (let r = 0; r < rows; r++) rowH.push(Math.max(...imgs.slice(r * cols, r * cols + cols).map(i => i.bitmap.height)));
  const W = cols * cw + gap * (cols - 1);
  const H = rowH.reduce((a, b) => a + b, 0) + gap * (rows - 1);
  const canvas = new Jimp(W, H, 0x000000ff);
  let y = 0;
  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) { const im = imgs[r * cols + c]; if (im) canvas.composite(im, c * (cw + gap), y); }
    y += rowH[r] + gap;
  }
  await canvas.quality(84).writeAsync(out);
  console.log(out, W + 'x' + H);
})();
