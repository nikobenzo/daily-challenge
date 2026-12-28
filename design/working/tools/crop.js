// node crop.js <in> <out> <y> <height> [scaleWidth]
const Jimp = require('jimp');
(async () => {
  const [inp, out, y, h, sw] = process.argv.slice(2);
  const im = await Jimp.read(inp);
  const yy = Math.min(+y, im.bitmap.height - 1), hh = Math.min(+h, im.bitmap.height - yy);
  im.crop(0, yy, im.bitmap.width, hh);
  if (sw) im.resize(+sw, Jimp.AUTO);
  await im.quality(78).writeAsync(out);
  console.log(out, im.bitmap.width + 'x' + im.bitmap.height);
})();
