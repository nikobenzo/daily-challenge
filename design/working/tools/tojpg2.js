// node tojpg2.js <outDir> <width> <quality> <keep> <in.png> [more.png ...]
// PNG stills to JPEG, same base name. <keep> is the fraction of the picture kept around its centre
// (1 keeps everything, 0.6 crops to the middle 60 %), applied before scaling to <width>.
const Jimp = require('jimp');
const path = require('path');
(async () => {
  const [outDir, width, quality, keep, ...files] = process.argv.slice(2);
  for (const f of files) {
    const im = await Jimp.read(f);
    const k = Math.min(Math.max(+keep || 1, 0.1), 1);
    if (k < 1) {
      const w = Math.round(im.bitmap.width * k), h = Math.round(im.bitmap.height * k);
      im.crop(Math.round((im.bitmap.width - w) / 2), Math.round((im.bitmap.height - h) / 2), w, h);
    }
    if (+width && im.bitmap.width > +width) im.resize(+width, Jimp.AUTO);
    const out = path.join(outDir, path.basename(f).replace(/\.png$/i, '.jpg'));
    await im.background(0xffffffff).quality(+quality).writeAsync(out);
    console.log(out, im.bitmap.width + 'x' + im.bitmap.height);
  }
})();
