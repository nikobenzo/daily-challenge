// node glb-info.js <file.glb> [--json out.json] [--channels]
// Prints what a GLB contains: meshes (triangles, morph targets, materials), the skin, and each
// animation with the nodes and properties it drives. --channels lists every channel.
const fs = require('fs');
const file = process.argv[2];
const jsonOut = process.argv.includes('--json') ? process.argv[process.argv.indexOf('--json') + 1] : null;
const showChannels = process.argv.includes('--channels');

const buf = fs.readFileSync(file);
if (buf.readUInt32LE(0) !== 0x46546c67) throw new Error('not a GLB');
let off = 12, json = null, bin = null;
while (off < buf.length) {
  const len = buf.readUInt32LE(off), type = buf.readUInt32LE(off + 4);
  const chunk = buf.subarray(off + 8, off + 8 + len);
  if (type === 0x4e4f534a) json = JSON.parse(chunk.toString('utf8'));
  else if (type === 0x004e4942) bin = chunk;
  off += 8 + len;
}
const g = json;
const COMP = { 5120: [Int8Array, 1], 5121: [Uint8Array, 1], 5122: [Int16Array, 2], 5123: [Uint16Array, 2], 5125: [Uint32Array, 4], 5126: [Float32Array, 4] };
const SIZE = { SCALAR: 1, VEC2: 2, VEC3: 3, VEC4: 4, MAT4: 16 };
function read(accIndex) {
  const a = g.accessors[accIndex], bv = g.bufferViews[a.bufferView];
  const [T, bytes] = COMP[a.componentType];
  const n = a.count * SIZE[a.type];
  const start = (bv.byteOffset || 0) + (a.byteOffset || 0);
  const out = new T(n);
  const stride = bv.byteStride || bytes * SIZE[a.type];
  const dv = new DataView(bin.buffer, bin.byteOffset + start);
  const get = { 5120: 'getInt8', 5121: 'getUint8', 5122: 'getInt16', 5123: 'getUint16', 5125: 'getUint32', 5126: 'getFloat32' }[a.componentType];
  for (let i = 0; i < a.count; i++) for (let k = 0; k < SIZE[a.type]; k++) out[i * SIZE[a.type] + k] = dv[get](i * stride + k * bytes, true);
  return out;
}

const info = { file, bytes: buf.length, meshes: [], materials: [], skins: [], animations: [], triangles: 0 };
for (const m of g.materials || []) {
  const ext = Object.keys(m.extensions || {});
  info.materials.push({ name: m.name, alphaMode: m.alphaMode || 'OPAQUE', extensions: ext });
}
const meshNode = {};
(g.nodes || []).forEach((n) => { if (n.mesh !== undefined) meshNode[n.mesh] = n.name; });
(g.meshes || []).forEach((m, i) => {
  let tris = 0, verts = 0;
  const mats = [];
  for (const p of m.primitives) {
    tris += (p.indices !== undefined ? g.accessors[p.indices].count : g.accessors[p.attributes.POSITION].count) / 3;
    verts += g.accessors[p.attributes.POSITION].count;
    if (p.material !== undefined) mats.push(g.materials[p.material].name);
  }
  const targets = (m.extras && m.extras.targetNames) || [];
  info.meshes.push({ node: meshNode[i], mesh: m.name, triangles: tris, vertices: verts, materials: mats, morphTargets: targets });
  info.triangles += tris;
});
for (const s of g.skins || []) info.skins.push({ name: s.name, joints: s.joints.map((j) => g.nodes[j].name) });

for (const a of g.animations || []) {
  const byNode = {};
  let dur = 0;
  const channels = [];
  for (const c of a.channels) {
    const s = a.samplers[c.sampler];
    const times = read(s.input), vals = read(s.output);
    dur = Math.max(dur, times[times.length - 1]);
    const width = vals.length / times.length;
    let varies = false;
    for (let i = width; i < vals.length && !varies; i++) if (Math.abs(vals[i] - vals[i % width]) > 1e-5) varies = true;
    const node = g.nodes[c.target.node].name;
    (byNode[node] = byNode[node] || []).push(c.target.path[0] + (varies ? '' : '='));
    channels.push({ node, path: c.target.path, keys: times.length, varies, interpolation: s.interpolation || 'LINEAR' });
  }
  info.animations.push({ name: a.name, seconds: +dur.toFixed(3), channels: a.channels.length, nodes: byNode, list: channels });
}

console.log(`${file}  ${(buf.length / 1024).toFixed(0)} KB  ${info.triangles} triangles  ${info.meshes.length} meshes  ${info.materials.length} materials`);
for (const m of info.meshes) console.log(`  mesh ${m.node}: ${m.triangles} tris, ${m.vertices} verts, mats [${m.materials.join(', ')}]${m.morphTargets.length ? ', morphs [' + m.morphTargets.join(', ') + ']' : ''}`);
for (const m of info.materials) console.log(`  material ${m.name}: ${m.alphaMode}${m.extensions.length ? ' ' + m.extensions.join(' ') : ''}`);
for (const s of info.skins) console.log(`  skin ${s.name}: ${s.joints.length} joints: ${s.joints.join(' ')}`);
for (const a of info.animations) {
  // t r s w = translation rotation scale weights; "=" marks a channel that never changes
  console.log(`  clip ${a.name}: ${a.seconds}s, ${a.channels} channels: ` + Object.entries(a.nodes).map(([n, p]) => `${n}[${p.join('')}]`).join(' '));
  if (showChannels) for (const c of a.list) console.log(`      ${c.node}.${c.path} keys=${c.keys} ${c.varies ? 'varies' : 'constant'} ${c.interpolation}`);
}
if (jsonOut) {
  for (const a of info.animations) delete a.list;
  fs.writeFileSync(jsonOut, JSON.stringify(info, null, 1));
}
