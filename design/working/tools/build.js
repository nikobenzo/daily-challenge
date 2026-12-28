const fs = require('fs');
const [,, src, imgDir, out] = process.argv;
let s = fs.readFileSync(src, 'utf8');
const used = new Set();
s = s.replace(/\{\{img:([\w-]+)\}\}/g, (_, n) => { used.add(n); return 'data:image/jpeg;base64,' + fs.readFileSync(`${imgDir}/${n}.jpg`).toString('base64'); });
fs.writeFileSync(out, s);
console.log('images:', [...used].join(', '), '| bytes:', s.length);
