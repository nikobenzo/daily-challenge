// node tojpg.js <outDir> <width> <quality> <in.png> [more.png ...]  — PNG stills to JPEG, same base name
const Jimp = require('jimp');
const path = require('path');
(async () => {
  const [outDir, width, quality, ...files] = process.argv.slice(2);
  for (const f of files) {
    const im = await Jimp.read(f);
    if (+width && im.bitmap.width > +width) im.resize(+width, Jimp.AUTO);
    const out = path.join(outDir, path.basename(f).replace(/\.png$/i, '.jpg'));
    await im.background(0xffffffff).quality(+quality).writeAsync(out);
    console.log(out, im.bitmap.width + 'x' + im.bitmap.height);
  }
})();
