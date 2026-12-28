const Jimp = require('jimp');
const [,, srcDir, outDir, ...names] = process.argv;
(async () => {
  for (const n of names) {
    const img = await Jimp.read(`${srcDir}/${n}.png`);
    img.resize(390, Jimp.AUTO, Jimp.RESIZE_BICUBIC).quality(80);
    await img.writeAsync(`${outDir}/${n}.jpg`);
    console.log(n, img.bitmap.width, img.bitmap.height);
  }
})();
