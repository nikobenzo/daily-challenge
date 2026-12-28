const { JSDOM, VirtualConsole } = require('jsdom');
const fs = require('fs');
const html = fs.readFileSync(process.argv[2], 'utf8');
const errors = [];
const vc = new VirtualConsole();
vc.on('jsdomError', e => errors.push('jsdomError: ' + (e.detail || e.message)));
vc.on('error', e => errors.push('console.error: ' + e));
const dom = new JSDOM(html, { runScripts: 'dangerously', pretendToBeVisual: true, virtualConsole: vc });
const { document, window } = dom.window;
const $ = s => document.querySelector(s), $$ = s => [...document.querySelectorAll(s)];
const click = el => el.dispatchEvent(new window.MouseEvent('click', { bubbles: true }));
const out = [];
const check = (name, ok, extra = '') => out.push((ok ? 'ok   ' : 'FAIL ') + name + (extra ? '  [' + extra + ']' : ''));

// Today demo
check('today: initial next-up', $('#tUp').textContent === 'Water · 2 glasses to go', $('#tUp').textContent);
check('today: initial drops/level', $('#tDrops').textContent === '112 drops' && $('#tLvl').textContent === '4');
click($('#tPour')); click($('#tPour'));
check('today: water reaches goal', $('#tMl').textContent === '4,050' && $('#tWaterRing').classList.contains('done'), $('#tMl').textContent);
check('today: next-up moves to walk', $('#tUp').textContent.startsWith('Your walk'), $('#tUp').textContent);
click($('#todayDemo .ring[data-k="walk"]')); click($('#todayDemo .ring[data-k="read"]'));
check('today: all five -> streak 12', $('#tStreak').textContent === '12' && $('#tUp').textContent.startsWith('All five'), $('#tStreak').textContent);
check('today: drops 120 after bonus', $('#tDrops').textContent === '120 drops', $('#tDrops').textContent);
check('today: badge text', $('#tBadge').textContent === '2 days to your 14-day badge', $('#tBadge').textContent);
click($('#tReset'));
check('today: reset', $('#tMl').textContent === '3,150' && $('#tStreak').textContent === '11' && $('#tCele').hidden);

// First run
const ob = $('#ob');
check('ob: starts at step 1', ob.dataset.step === '1' && $('#obBack').disabled);
click($('#obNext'));
check('ob: step 2 has pour button', ob.dataset.step === '2' && !!$('#obPour') && $('#obTitle').textContent === 'Pour your first glass.');
click($('#obPour')); click($('#obPour'));
check('ob: two glasses poured', $('#obMl').textContent === '900' && ob.style.getPropertyValue('--fill') !== '0', ob.style.getPropertyValue('--fill'));
click($('#obNext'));
check('ob: step 3 chips', ob.dataset.step === '3' && $$('#obPanel .chip').length === 3);
click($$('#obPanel .chip')[1]);
check('ob: ring 2 label -> Yoga', $('.r2 .ring-l').textContent === 'Yoga', $('.r2 .ring-l').textContent);
click($('.r5')); click($$('#obPanel .chip')[2]);
check('ob: ring 5 label -> Audiobook', $('.r5 .ring-l').textContent === 'Audiobook', $('.r5 .ring-l').textContent);
click($('#obNext')); click($$('#obPanel .chip')[2]);
check('ob: step 4 rhythm night owl', $('#obWake').textContent === '10:00' && $('#obSleep').textContent === '24:00');
click($('#obNext')); check('ob: step 5', ob.dataset.step === '5' && $('#obNext').textContent === 'Start day 1');
click($('#obNext'));
check('ob: step 6 text', ob.dataset.step === '6' && $('#obText').textContent === 'Your first 2 glasses already count.' && $('#obSixMl').textContent === '900', $('#obText').textContent);
check('ob: scene list follows', $('.scene.on').dataset.go === '6');
click($('#obNext')); check('ob: play again -> step 1', ob.dataset.step === '1' && $('#obSixMl').textContent === '0');
click($$('.scene')[3]); check('ob: jump to scene 4', ob.dataset.step === '4');

// Timeline
check('tl: 9 fixed dots today', $$('#tlBefore .tl-dot').length === 9, $$('#tlBefore .tl-dot em').map(e => e.textContent).join(' '));
check('tl: 4 bands + 6 dots proposed', $$('#tlAfter .tl-band').length === 4 && $$('#tlAfter .tl-dot').length === 6);
check('tl: default times', $$('#tlAfter .tl-dot.n em').map(e => e.textContent).join(' ') === '7:42 12:18 15:51 19:36', $$('#tlAfter .tl-dot.n em').map(e => e.textContent).join(' '));
$('#tlAhead').checked = true; $('#tlAhead').dispatchEvent(new window.Event('change'));
check('tl: ahead skips midday', $$('#tlAfter .tl-dot.skip').length === 1 && $('#tlSay').textContent.startsWith('3 nudges'), $('#tlSay').textContent);
$('#tlDone').checked = true; $('#tlDone').dispatchEvent(new window.Event('change'));
check('tl: done silences evening', $$('#tlAfter .tl-dot.gone').length === 2, $('#tlSay').textContent);
click($('#tlShuffle'));
const ts = $$('#tlAfter .tl-dot em').map(e => e.textContent);
check('tl: shuffle keeps format', ts.every(t => /^(\d{1,2}:\d{2}|skipped|done)$/.test(t)), ts.join(' '));
check('axis labels', $$('#tlAxis span').map(e => e.textContent).join(' ') === '9:00 12:00 15:00 18:00 21:00');
check('msgs: 5 cards', $$('#msgs .note').length === 5);
click($$('.seg button')[2]);
check('msgs: tone switch', $('#msgs .note b').textContent === 'Day 12' && $$('.seg button')[2].getAttribute('aria-pressed') === 'true');

// 75 grid
check('grid: 75 + 75 cells', $$('#gBefore i').length === 75 && $$('#gAfter i').length === 75);
check('grid: 9 milestones, 10 weekly', $$('#gAfter i.ms').length === 9 && $$('#gAfter i.wk').length === 10);
check('grid: day 23 readout', $('#aStage').textContent === '3 of 5 · Grit' && $('#aNext').textContent === '30-day badge in 7 days' && $('#aLevel').textContent === 'Level 5 · 230 drops' && $('#bNext').textContent === 'in 52 days', $('#aKept').textContent);
const sl = $('#daySlider'); sl.value = 75; sl.dispatchEvent(new window.Event('input'));
check('grid: day 75 readout', $('#aNext').textContent.startsWith('All nine') && $('#bNext').textContent === 'reached today' && $('#aStage').textContent === '5 of 5 · Summit', $('#aLevel').textContent);
sl.value = 1; sl.dispatchEvent(new window.Event('input'));
check('grid: day 1 readout', $('#aKept').textContent === '1 finished day, 1 badge, level 2' && $('#bCele').textContent === '1', $('#aKept').textContent);

// anchors resolve, ids unique
const ids = $$('a[href^="#"]').map(a => a.getAttribute('href').slice(1));
check('anchors resolve', ids.every(id => document.getElementById(id)), [...new Set(ids)].join(','));
const dupes = $$('[id]').map(e => e.id).filter((id, i, a) => a.indexOf(id) !== i);
check('no duplicate ids', dupes.length === 0, dupes.join(','));
console.log(out.join('\n'));
console.log(errors.length ? 'SCRIPT ERRORS:\n' + errors.join('\n') : 'no script errors');
