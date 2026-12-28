// node montage.js <out.jpg> <targetHeight> <in1> <in2> ...  — lays images side by side at a common height
const Jimp = require('jimp');
(async () => {
  const [out, hStr, ...ins] = process.argv.slice(2);
  const h = +hStr;
  const imgs = [];
  for (const f of ins) { const im = await Jimp.read(f); im.resize(Jimp.AUTO, h); imgs.push(im); }
  const gap = 12;
  const w = imgs.reduce((a, im) => a + im.bitmap.width, 0) + gap * (imgs.length - 1);
  const canvas = new Jimp(w, h, 0x000000ff);
  let x = 0;
  for (const im of imgs) { canvas.composite(im, x, 0); x += im.bitmap.width + gap; }
  await canvas.quality(80).writeAsync(out);
  console.log(out, w + 'x' + h);
})();
