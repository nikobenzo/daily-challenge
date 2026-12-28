const fs = require('fs');
let s = fs.readFileSync('page.src.html', 'utf8');
const rep = (a, b) => { if (!s.includes(a)) { console.error('MISSING:', a.slice(0, 70)); process.exitCode = 1; return; } s = s.split(a).join(b); };
// axis labels: only 9..21
rep("if(h%3===0||h===23){", "if(h%3===0&&h>6){");
// streak saver later in the evening, plain time label
rep("var times=[462,738,951,1176],saver=1270,dots=[];", "var times=[462,738,951,1176],saver=1285,dots=[];");
rep("$('em',sv).textContent=clock(saver)+' if open';", "$('em',sv).textContent=clock(saver);");
rep("saver=Math.round(1265+Math.random()*25);draw();", "saver=Math.round(1280+Math.random()*20);draw();");
rep("<em>done 18:00</em>", "<em>done</em>");
rep("['21:10','Day 12 is still open','Walk and reading are left. Midnight is in 2 h 50 min.',['Open today']]", "['21:25','Day 12 is still open','Walk and reading are left. Midnight is in 2 h 35 min.',['Open today']]");
rep("['21:10','Day 12 wants a finish'", "['21:25','Day 12 wants a finish'");
rep("['21:10','Day 12: 3 of 5'", "['21:25','Day 12: 3 of 5'");
// stage tints as plain percentages
rep(".grid75.after i{background:color-mix(in srgb,var(--accent-fill) calc(var(--t)*1%),transparent)}", ".grid75.after i{background:color-mix(in srgb,var(--accent-fill) var(--t),transparent)}");
rep(".grid75.after i.past{background:color-mix(in srgb,var(--accent-fill) calc(30% + var(--t)*1%),transparent)}", ".grid75.after i.past{background:color-mix(in srgb,var(--accent-fill) var(--tp),transparent)}");
rep("a.style.setProperty('--t',14+stageOf(d)*11);", "a.style.setProperty('--t',(12+stageOf(d)*9)+'%');a.style.setProperty('--tp',(46+stageOf(d)*12)+'%');");
// ledger wording
rep("5 goals, 3 widgets, 0 required screens after Today", "5 goals · 3 widgets · 1 tap per goal");
// status bar
rep('<div class="t-status"><span>9:41</span><span>Day 12 of 75</span></div>', '<div class="t-status"><span>9:41</span><span></span></div>');
rep(".phase::before{grid-row:span 4}", ".phase::before{grid-row:span 3}");
fs.writeFileSync('page.src.html', s);
