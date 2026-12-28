// node crop.js in out x y w h scale
const Jimp = require('jimp');
(async () => {
  const [inp, out, x, y, w, h, s] = process.argv.slice(2);
  const im = await Jimp.read(inp);
  im.crop(+x, +y, +w, +h).scale(+s, Jimp.RESIZE_BICUBIC);
  await im.writeAsync(out);
  console.log(out, im.bitmap.width + 'x' + im.bitmap.height);
})();
