// Interactive viewer for the jug. Loads jug.glb and jug.json (written by tools/build_jug.py) and
// builds its controls from the manifest, so this file knows nothing about bone names or axes.
//
// The animation is layered. Every clip only carries channels for the bones it owns, and the three
// groups of bones never overlap (manifest.layers):
//   body   one clip at a time (Idle, Walk, Jump, ...), cross-faded. Never touches the eyes.
//   face   eyelids, pupil size and eye squash. Exactly one clip owns these bones at any moment:
//          "Face_<Name>" runs from open into an expression and is held on its last frame, played
//          backwards to open the eyes again; "Blink_<Name>" is a blink from that expression.
//   gaze   where the pupils point: the looping "Eyes_LookAround", or the pointer.
// On top, as a difference from the rest pose: the "Ctl_*" slider clips, which are never played,
// only scrubbed (their time is the slider position). The pointer gaze is two of those.
import * as THREE from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';

const $ = (id) => document.getElementById(id);
const stage = $('stage');
const canvas = $('jugCanvas');
// Someone who asked their device for less motion gets a still jug and a Play button.
const calm = window.matchMedia ? window.matchMedia('(prefers-reduced-motion: reduce)').matches : false;
const state = { ready: false, body: null, expression: 'Open', follow: false, paused: calm, frozen: false, failed: false, controls: {} };
window.__jug = state;

function fail(message) {
  state.failed = true;                    // frame() stops asking for the next frame
  $('stageFallback').hidden = false;
  $('stageFallbackText').textContent = message;
  canvas.hidden = true;
  $('stageHint').hidden = true;
}

let renderer;
try {
  renderer = new THREE.WebGLRenderer({ canvas, antialias: true, powerPreference: 'high-performance' });
} catch (err) {
  fail('This browser could not start 3D graphics, so the still pictures below are the model.');
  throw err;
}
renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
renderer.toneMapping = THREE.NeutralToneMapping;
renderer.toneMappingExposure = 1.0;
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = THREE.PCFSoftShadowMap;

const scene = new THREE.Scene();
const pmrem = new THREE.PMREMGenerator(renderer);
scene.environment = pmrem.fromScene(new RoomEnvironment(), 0.03).texture;
scene.environmentIntensity = 0.85;

// A tight near and far plane: the pupils and eyelids sit a twentieth of a millimetre above the eye
// whites, and the depth buffer needs all its precision to keep them in front.
const camera = new THREE.PerspectiveCamera(24, 1, 0.12, 4);
const HOME = { pos: new THREE.Vector3(0, 0.135, 0.80), target: new THREE.Vector3(0, 0.104, 0) };
camera.position.copy(HOME.pos);

const orbit = new OrbitControls(camera, canvas);
orbit.target.copy(HOME.target);
orbit.enableDamping = true;
orbit.dampingFactor = 0.08;
orbit.enablePan = false;
orbit.minDistance = 0.36;
orbit.maxDistance = 1.5;
orbit.maxPolarAngle = Math.PI * 0.56;
orbit.update();

const key = new THREE.DirectionalLight(0xffffff, 2.4);
key.position.set(-0.42, 0.9, 0.62);
key.castShadow = true;
key.shadow.mapSize.set(1024, 1024);
key.shadow.radius = 7;
key.shadow.bias = -0.0005;
Object.assign(key.shadow.camera, { left: -0.3, right: 0.3, top: 0.3, bottom: -0.3, near: 0.1, far: 3 });
scene.add(key);
const rim = new THREE.DirectionalLight(0xdfe8ff, 1.1);
rim.position.set(0.5, 0.5, -0.6);
scene.add(rim);

const ground = new THREE.Mesh(new THREE.CircleGeometry(1.5, 48), new THREE.ShadowMaterial({ opacity: 0.16 }));
ground.rotation.x = -Math.PI / 2;
ground.receiveShadow = true;
scene.add(ground);

function applyStageColour() {
  const c = getComputedStyle(stage).getPropertyValue('--stage').trim() || '#eef0f6';
  scene.background = new THREE.Color(c);
  ground.material.opacity = stage.dataset.tone === 'dark' ? 0.4 : 0.16;
}
applyStageColour();

function resize() {
  const w = stage.clientWidth, h = stage.clientHeight;
  if (!w || !h) return;
  renderer.setSize(w, h, false);
  camera.aspect = w / h;
  // Keep the whole jug in frame on tall, narrow stages.
  camera.fov = camera.aspect < 0.8 ? 30 : 24;
  camera.updateProjectionMatrix();
}
new ResizeObserver(resize).observe(stage);
resize();

// ---------------------------------------------------------------- materials
// Real-time stand-ins for the Cycles materials, keyed by material name (manifest.webMaterials).
function tuneMaterial(mat, rules) {
  const rule = rules[mat.name];
  if (!rule) return;
  for (const [k, v] of Object.entries(rule)) {
    if (k.endsWith('Color') || k === 'color' || k === 'emissive') mat[k] = new THREE.Color(v);
    else if (k === 'side') mat.side = { front: THREE.FrontSide, back: THREE.BackSide, double: THREE.DoubleSide }[v];
    else mat[k] = v;
  }
  mat.needsUpdate = true;
}

// ---------------------------------------------------------------- animation
let mixer, clips = {}, manifest = {}, root;
const actions = {};
const rest = new Map();   // node -> its rest transform and morph weights, captured before anything plays

// GLTFLoader names animation tracks after sanitised node names ("pupil.L" becomes "pupilL").
const nodeOf = (track) => track.name.slice(0, track.name.lastIndexOf('.'));
const propOf = (track) => track.name.slice(track.name.lastIndexOf('.') + 1);

function captureRest() {
  root.traverse((o) => {
    rest.set(o.name, {
      position: o.position.toArray(), quaternion: o.quaternion.toArray(), scale: o.scale.toArray(),
      morphTargetInfluences: o.morphTargetInfluences ? o.morphTargetInfluences.slice() : null,
    });
  });
}

// Turn a clip into "difference from the rest pose" so it can be added on top of anything.
function additiveFromRest(source) {
  const clip = source.clone();
  const q = new THREE.Quaternion(), r = new THREE.Quaternion();
  for (const track of clip.tracks) {
    const base = rest.get(nodeOf(track));
    const prop = propOf(track);
    if (!base || !base[prop]) continue;
    const ref = base[prop], size = track.getValueSize(), v = track.values;
    if (prop === 'quaternion') {
      r.fromArray(ref).invert();
      for (let i = 0; i < v.length; i += 4) q.fromArray(v, i).premultiply(r).toArray(v, i);
    } else {
      for (let i = 0; i < v.length; i++) v[i] -= ref[i % size];
    }
  }
  clip.blendMode = THREE.AdditiveAnimationBlendMode;
  return clip;
}

// One action per (clip, variant). `only` / `except` keep or drop tracks by node-name prefix.
function actionFor(name, { additive = false, only = null, except = null, tag = '' } = {}) {
  const k = `${name}|${additive ? '+' : ''}|${tag}`;
  if (k in actions) return actions[k];
  let clip = clips[name];
  if (!clip) return (actions[k] = null);
  if (only || except) {
    clip = clip.clone();
    const hit = (t, list) => list.some((p) => nodeOf(t) === p);
    clip.tracks = clip.tracks.filter((t) => (only ? hit(t, only) : !hit(t, except)));
    if (!clip.tracks.length) return (actions[k] = null);
  }
  if (additive) clip = additiveFromRest(clip);
  const a = mixer.clipAction(clip);
  if (additive) a.blendMode = THREE.AdditiveAnimationBlendMode;
  return (actions[k] = a);
}

function playBody(name, { keepFace = false } = {}) {
  const info = (manifest.clips || {})[name] || {};
  const next = actionFor(name);
  if (!next) return;
  const prev = state.bodyAction;
  next.reset();
  next.setLoop(info.loop === false ? THREE.LoopOnce : THREE.LoopRepeat, Infinity);
  next.clampWhenFinished = true;
  next.setEffectiveWeight(1).play();
  if (prev && prev !== next) prev.crossFadeTo(next, 0.22, false);
  state.bodyAction = next;
  state.body = name;
  state.frozen = false;
  if (!keepFace) setExpression(info.face || 'Open');
  document.querySelectorAll('[data-clip]').forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.clip === name)));
}

// ---- face: eyelids, pupil size, eye squash. One clip owns these bones at a time, never two, so
// what you see is always a pose the rig can really make. Changes are short queues of steps.
// `shown` is the expression whose clip is on screen (it stays that until the eyes are fully open again).
const face = { action: null, shown: 'Open', steps: [], step: null, blinking: false, pending: null, done: false };

function faceStep() {
  const step = face.steps.shift();
  if (!step) return false;
  const a = actionFor(step.clip);
  if (!a) return faceStep();
  const prev = face.action;
  if (prev !== a) {
    if (prev) prev.stop();
    a.reset();
    a.time = step.reverse || step.hold ? a.getClip().duration : 0;
  }
  a.setLoop(THREE.LoopOnce, 1);
  a.clampWhenFinished = true;
  a.enabled = true;
  a.timeScale = step.reverse ? -1 : 1;
  a.setEffectiveWeight(1).play();
  a.paused = !!step.hold;
  face.action = a;
  face.step = step;
  face.blinking = !!step.blink;
  if (step.shown && !step.reverse) face.shown = step.shown;
  if (step.hold) return faceStep() || true;
  return true;
}

function faceFinished() {
  if (face.step && face.step.reverse) face.shown = 'Open';
  face.blinking = false;
  // A step that is still playing will call back here when it ends. A held one never does (it is
  // paused on its last frame), so an expression asked for during a blink is taken up now.
  if (faceStep() && !face.step.hold) return;
  if (face.pending) { const p = face.pending; face.pending = null; setExpression(p); }
}

// Advance all animation. Face steps change hands only after the mixer has finished its pass, and
// the new owner is evaluated at once, so the eyelid bones are never left without a clip for a frame.
function tick(dt) {
  mixer.update(dt);
  if (face.done) {
    face.done = false;
    faceFinished();
    mixer.update(0);
  }
}

// "Face_<Name>" runs from open into the expression. To change expression: play the one that is
// showing backwards to open, then the new one forwards.
function setExpression(name) {
  name = name ? name[0].toUpperCase() + name.slice(1) : 'Open';      // clips are "Face_Happy", "Blink_Open", ...
  state.expression = name;
  document.querySelectorAll('[data-face]').forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.face === name)));
  const canBlink = !!clips['Blink_' + name];
  if ($('blinkBtn')) $('blinkBtn').disabled = !canBlink;
  if (face.blinking) { face.pending = name; return; }
  face.steps = [];
  if (face.shown !== 'Open' && face.shown !== name) face.steps.push({ clip: 'Face_' + face.shown, reverse: true });
  if (name !== 'Open') face.steps.push({ clip: 'Face_' + name, shown: name });
  else if (!face.steps.length) face.steps.push({ clip: 'Face_Open', shown: 'Open' });
  faceStep();
}

function blink() {
  const name = state.expression;
  if (face.blinking || face.steps.length || face.shown !== name || !clips['Blink_' + name]) return;
  if (face.action && face.action.isRunning()) return;          // still moving into the expression
  face.steps = [{ clip: 'Blink_' + name, blink: true }, { clip: 'Face_' + name, hold: true }];
  faceStep();
}

function setControl(id, value) {
  const c = (manifest.controls || {})[id];
  if (!c) return;
  const a = actionFor(c.clip, { additive: true });
  if (!a) return;
  const t = (value - c.min) / (c.max - c.min);
  if (!a.isRunning() && !a.paused) a.play();
  a.setEffectiveWeight(1);
  a.paused = true;
  a.time = Math.min(Math.max(t, 0), 1) * a.getClip().duration * 0.9999;
  state.controls[id] = value;
}

// ---- gaze: the pupils' aim bones (rotation only). Idle: the look-around clip, and a blink at each
// moment the clip was written to have one. Following the pointer: the two look sliders, and a
// blink now and then. `gaze.auto` slides between the two so the eyes never jump.
const gaze = { x: 0, y: 0, tx: 0, ty: 0, lastMove: 0, auto: 1, lookTime: 0 };
function syncEyes(dt = 0, snap = false) {
  const look = actionFor(manifest.gazeClip || 'Eyes_LookAround');
  const want = state.follow ? 0 : 1;
  gaze.auto = snap ? want : gaze.auto + (want - gaze.auto) * Math.min(1, dt * 9);
  if (look) {
    if (!look.isRunning()) look.play();
    look.setEffectiveWeight(gaze.auto);
    const t = look.time, last = gaze.lookTime;
    if (!state.follow && !state.frozen && t !== last) {
      for (const b of manifest.blinkTimes || []) if (t >= last ? (b > last && b <= t) : (b > last || b <= t)) blink();
    }
    gaze.lookTime = t;
  }
  for (const id of ['LookX', 'LookY']) {
    const c = (manifest.controls || {})[id];
    const a = c && actionFor(c.clip, { additive: true });
    if (a) a.setEffectiveWeight(1 - gaze.auto);
  }
}

const eyeScreen = new THREE.Vector3();
function onPointer(ev) {
  if (!state.follow || !state.ready) return;
  const r = canvas.getBoundingClientRect();
  const px = ((ev.clientX - r.left) / r.width) * 2 - 1;
  const py = -(((ev.clientY - r.top) / r.height) * 2 - 1);
  eyeScreen.set(...(manifest.eyeCentre || [0, 0.12, 0.05])).project(camera);
  let x = (px - eyeScreen.x) * 2.2, y = (py - eyeScreen.y) * 2.2;
  const len = Math.hypot(x, y);
  if (len > 1) { x /= len; y /= len; }      // stay inside the eye: corners are not reachable
  gaze.tx = x; gaze.ty = y;
  gaze.lastMove = performance.now();
}
window.addEventListener('pointermove', onPointer, { passive: true });

let nextBlink = 0;
function blinkSometimes(now) {
  if (!state.follow || now < nextBlink) return;
  nextBlink = now + 1800 + Math.random() * 3800;
  blink();
}

// ---------------------------------------------------------------- UI
function button(label, attrs, onClick) {
  const b = document.createElement('button');
  b.type = 'button';
  b.className = 'chip';
  b.textContent = label;
  for (const [k, v] of Object.entries(attrs)) b.setAttribute(k, v);
  b.addEventListener('click', onClick);
  return b;
}

function buildUI() {
  const moves = $('moves');
  for (const [name, info] of Object.entries(manifest.clips || {})) {
    if (!clips[name]) continue;
    moves.append(button(info.label || name, { 'data-clip': name, 'aria-pressed': 'false' }, () => playBody(name)));
  }
  const faces = $('faces');
  for (const name of manifest.expressions || []) {
    if (name !== 'Open' && !clips['Face_' + name]) continue;
    faces.append(button(name, { 'data-face': name, 'aria-pressed': 'false' }, () => setExpression(name)));
  }
  if (Object.keys(clips).some((n) => n.startsWith('Blink_'))) {
    $('blinkBtn').hidden = false;
    $('blinkBtn').addEventListener('click', blink);
  }
  const inputs = {};
  for (const input of document.querySelectorAll('input[data-control]')) {
    const id = input.dataset.control;
    const c = (manifest.controls || {})[id];
    if (!c || !clips[c.clip]) { input.closest('.field').hidden = true; continue; }
    input.min = c.min; input.max = c.max; input.step = (c.max - c.min) / 200; input.value = c.default ?? c.min;
    const out = input.closest('.field').querySelector('output');
    const show = () => {
      const v = +input.value;
      setControl(id, v);
      const ml = manifest.fillMl || 4000;
      if (out) out.textContent = c.unit === 'ml' ? `${(Math.round(v * ml / 50) * 50).toLocaleString('en-GB')} ml` : c.unit === 'deg' ? `${Math.round(v)}°` : v.toFixed(2);
      input.style.setProperty('--f', ((v - c.min) / (c.max - c.min) * 100).toFixed(1) + '%');
    };
    input.addEventListener('input', show);
    inputs[id] = show;
  }
  // Start the slider layers in a fixed order (it decides how stacked rotations combine).
  for (const id of manifest.controlOrder || Object.keys(inputs)) if (inputs[id]) inputs[id]();
  $('followToggle').addEventListener('change', (e) => {
    state.follow = e.target.checked;
    gaze.tx = gaze.ty = 0;
  });
  for (const b of document.querySelectorAll('[data-view]')) {
    b.addEventListener('click', () => { const [az, el] = b.dataset.view.split(',').map(Number); state.view(az, el); });
  }
  $('toneToggle').addEventListener('click', () => {
    stage.dataset.tone = stage.dataset.tone === 'dark' ? 'light' : 'dark';
    $('toneToggle').textContent = stage.dataset.tone === 'dark' ? 'Light stage' : 'Dark stage';
    applyStageColour();
  });
  $('pauseToggle').textContent = state.paused ? 'Play' : 'Pause';
  $('pauseToggle').addEventListener('click', () => {
    state.paused = !state.paused;
    $('pauseToggle').textContent = state.paused ? 'Play' : 'Pause';
  });
}

// ---------------------------------------------------------------- load
const here = new URL('.', import.meta.url);
Promise.all([
  new GLTFLoader().loadAsync(new URL('jug.glb', here).href),
  fetch(new URL('jug.json', here)).then((r) => r.json()),        // written by the build: clips, layers, numbers
  fetch(new URL('look.json', here)).then((r) => (r.ok ? r.json() : {})).catch(() => ({})),   // hand-tuned real-time look
]).then(([gltf, m, look]) => {
  manifest = { ...m, ...look };
  if (look.exposure) renderer.toneMappingExposure = look.exposure;
  if (look.environmentIntensity !== undefined) scene.environmentIntensity = look.environmentIntensity;
  if (look.keyIntensity !== undefined) key.intensity = look.keyIntensity;
  if (look.rimIntensity !== undefined) rim.intensity = look.rimIntensity;
  if (m.bodyCentreY) {                   // keep the camera on the belly whatever height the build gave it
    const dy = m.bodyCentreY - HOME.target.y;
    HOME.pos.y += dy; HOME.target.y += dy;
    camera.position.y += dy; orbit.target.y += dy; orbit.update();
  }
  root = gltf.scene;
  root.traverse((o) => {
    if (!o.isMesh) return;
    const rules = manifest.webMaterials || {};
    o.castShadow = !(manifest.noShadow || []).some((p) => o.name.startsWith(p));
    o.frustumCulled = false;
    for (const mat of Array.isArray(o.material) ? o.material : [o.material]) tuneMaterial(mat, rules);
    const order = (manifest.renderOrder || {})[o.name];
    if (order !== undefined) o.renderOrder = order;
  });
  scene.add(root);
  captureRest();
  mixer = new THREE.AnimationMixer(root);
  for (const c of gltf.animations) clips[c.name] = c;
  mixer.addEventListener('finished', (e) => {
    if (e.action === face.action) face.done = true;
    if (e.action === state.bodyAction && !state.frozen) {
      // A build of a few moves only (build_jug.py --clips) may lack the move this one hands over to.
      const wanted = ((manifest.clips || {})[state.body] || {}).then;
      const then = clips[wanted] ? wanted : manifest.defaultClip;
      if (then && then !== state.body) playBody(then);
    }
  });

  state.view = (az, el, d) => {
    const a = az * Math.PI / 180, e = el * Math.PI / 180;
    d = d || camera.position.distanceTo(orbit.target);
    camera.position.set(orbit.target.x + d * Math.sin(a) * Math.cos(e), orbit.target.y + d * Math.sin(e), orbit.target.z + d * Math.cos(a) * Math.cos(e));
    orbit.update();
  };
  buildUI();
  // The numbers in the write-up come from the build, so they cannot drift from the model.
  const s = manifest.stats || {};
  const stat = {
    triangles: s.triangles && s.triangles.toLocaleString('en-GB'),
    bones: s.bones,
    moves: Object.keys(manifest.clips || {}).length,
    faces: (manifest.expressions || []).length,
    clips: gltf.animations.length,
    size: manifest.glbBytes && (manifest.glbBytes / 1048576).toFixed(1) + ' MB',
  };
  for (const el of document.querySelectorAll('[data-stat]')) if (stat[el.dataset.stat]) el.textContent = stat[el.dataset.stat];
  playBody(manifest.defaultClip || Object.keys(manifest.clips || {})[0]);

  // Hooks for tests and for anyone poking at the model from the console.
  state.clipNames = Object.keys(clips);
  state.play = playBody; state.face = setExpression; state.set = setControl; state.blink = blink;
  state.setFollow = (on, x = 0, y = 0) => {
    state.follow = on; gaze.tx = gaze.x = x; gaze.ty = gaze.y = y; gaze.lastMove = performance.now();
    setControl('LookX', x); setControl('LookY', y);
    syncEyes(0, true);
  };
  // Freeze a body clip at a time in seconds, with every fade finished: for repeatable screenshots.
  state.freeze = (name, t = 0, expression) => {
    playBody(name, { keepFace: expression !== undefined });
    if (expression !== undefined) setExpression(expression);
    state.frozen = true;                   // before the update, so a finished one-shot does not hand over to Idle
    syncEyes(0, true);
    for (let i = 0; i < 4; i++) tick(1);               // let cross-fades and face steps finish
    state.bodyAction.paused = true;
    state.bodyAction.time = t;
    mixer.update(0);
  };
  // Hold any face clip (a "Face_*" or "Blink_*") at a time in seconds: for film strips of a blink.
  state.faceAt = (clip, t = 0) => {
    const a = actionFor(clip);
    if (!a) return false;
    if (face.action && face.action !== a) face.action.stop();
    face.steps = []; face.blinking = false; face.pending = null;
    a.reset().setLoop(THREE.LoopOnce, 1);
    a.clampWhenFinished = true;
    a.setEffectiveWeight(1).play();
    a.paused = true;
    a.time = Math.min(t, a.getClip().duration);
    face.action = a;
    face.shown = clip.split('_')[1];
    mixer.update(0);
    return true;
  };
  state.faceState = face;
  // The untouched rest pose (no clip playing at all), to compare against.
  state.restPose = () => { state.frozen = true; mixer.stopAllAction(); face.action = null; face.steps = []; mixer.update(0); };
  state.ready = true;
  stage.classList.add('is-ready');
}).catch((err) => {
  console.error(err);
  fail('The 3D model did not load here, so the still pictures below are the model.');
});

const clock = new THREE.Clock();
function frame() {
  if (state.failed) return;               // nothing to draw behind the fallback: stop for good
  requestAnimationFrame(frame);
  if (state.hold) return;                 // tests stop drawing while they take a screenshot
  const dt = Math.min(clock.getDelta(), 0.05);
  if (mixer) {
    const now = performance.now();
    if (state.follow) {
      if (now - gaze.lastMove > 2500 && !state.frozen) { gaze.tx *= 0.96; gaze.ty *= 0.96; }
      gaze.x += (gaze.tx - gaze.x) * Math.min(1, dt * 14);
      gaze.y += (gaze.ty - gaze.y) * Math.min(1, dt * 14);
      setControl('LookX', gaze.x);
      setControl('LookY', gaze.y);
      // Not while paused: a blink started then could not play, and would hold up every expression after it.
      if (!state.frozen && !state.paused) blinkSometimes(now);
    }
    if (state.ready) syncEyes(state.paused || state.frozen ? 0 : dt);
    tick(state.paused || state.frozen ? 0 : dt);
  }
  orbit.update();
  renderer.render(scene, camera);
  state.frames = (state.frames || 0) + 1;
}
frame();
