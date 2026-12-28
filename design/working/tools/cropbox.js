// node cropbox.js <in> <out.jpg> <x> <y> <w> <h> [outWidth]  — crop a box (pixels in the source) and optionally resize
const Jimp = require('jimp');
(async () => {
  const [inp, out, x, y, w, h, ow] = process.argv.slice(2);
  const im = await Jimp.read(inp);
  const X = Math.max(0, +x), Y = Math.max(0, +y);
  const W = Math.min(+w, im.bitmap.width - X), H = Math.min(+h, im.bitmap.height - Y);
  im.crop(X, Y, W, H);
  if (ow) im.resize(+ow, Jimp.AUTO);
  await im.background(0xffffffff).quality(90).writeAsync(out);
  console.log(out, im.bitmap.width + 'x' + im.bitmap.height);
})();
