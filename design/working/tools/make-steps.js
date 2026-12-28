// node make-steps.js <out.json> <az,el,dist> Clip:t1,t2,t3[@face] ...
// Writes shot-viewer steps that freeze each clip at the given times (seconds).
const fs = require('fs');
const [out, view, ...specs] = process.argv.slice(2);
const [az, el, dist] = view.split(',').map(Number);
const steps = [];
let first = true;
for (const spec of specs) {
  const [head, face] = spec.split('@');
  const [clip, times] = head.split(':');
  for (const t of times.split(',')) {
    const pre = first ? `window.__jug.setFollow(true, 0, 0); window.__jug.view(${az}, ${el}, ${dist}); ` : '';
    first = false;
    const faceArg = face ? `, '${face}'` : '';
    steps.push({ name: `${clip}_${String(t).replace('.', 'p')}`, eval: `${pre}window.__jug.freeze('${clip}', ${t}${faceArg})`, width: 760, height: 900, frames: 3 });
  }
}
fs.writeFileSync(out, JSON.stringify(steps, null, 1));
console.log(steps.length, 'steps');
