'use strict';
/* Decorative landscape in the virtual desktop. Seeded coordinates keep every view identical. */
const wallpapers = {},
  palettes = {
    iris: [
      '#433cc1',
      '#998cf2',
      '#ffc3c9',
      '#fff0ba',
      '#9682cf',
      '#6456ae',
      '#433a90',
      '#222261',
      '#121438',
      '#99a0f2',
    ],
    jade: [
      '#096973',
      '#5ec4bc',
      '#ffdfae',
      '#fffbdf',
      '#67baac',
      '#298d83',
      '#116575',
      '#104860',
      '#092a35',
      '#5dd7be',
    ],
    coral: [
      '#c4528e',
      '#ff8b94',
      '#ffd49b',
      '#fff2c4',
      '#f4927c',
      '#da596e',
      '#993969',
      '#702a6a',
      '#380f48',
      '#ffb795',
    ],
    blue: [
      '#0e56b2',
      '#4ba5ee',
      '#abe2ff',
      '#e4f7fe',
      '#6eacce',
      '#477ecd',
      '#2645aa',
      '#142d77',
      '#09194a',
      '#66cefa',
    ],
    dusk: [
      '#664497',
      '#d78478',
      '#ffca86',
      '#fffac8',
      '#d48767',
      '#be5445',
      '#782c4b',
      '#4a2149',
      '#1e183f',
      '#ff966a',
    ],
  };
function wallpaper(key) {
  if (wallpapers[key]) return wallpapers[key];
  const c = palettes[key];
  let seed = 4000 + Object.keys(palettes).indexOf(key) * 1241;
  const rand = () => ((seed = (seed * 16807) % 2147483647) - 1) / 2147483646,
    R = Math.round;
  const gradient = (id, arr) =>
    `<linearGradient id="${id}" x1="0" x2="0" y1="0" y2="1">${arr.map(([a, b]) => `<stop offset="${a}" stop-color="${b}"/>`).join('')}</linearGradient>`;
  let pic = `<svg xmlns="http://www.w3.org/2000/svg" width="840" height="560" viewBox="0 0 840 560"><defs>${gradient(
    'sky',
    [
      [0, c[0]],
      [0.38, c[1]],
      [0.66, c[2]],
      [1, c[3]],
    ]
  )}${gradient('lake', [
    [0, c[2]],
    [0.32, c[9]],
    [1, c[6]],
  ])}<radialGradient id="a"><stop stop-color="${c[3]}" stop-opacity=".85"/><stop offset="1" stop-color="${c[3]}" stop-opacity="0"/></radialGradient></defs><path fill="url(#sky)" d="M0 0h840v480H0z"/><ellipse cx="536" cy="247" rx="340" ry="220" fill="url(#a)"/><circle cx="532" cy="207" r="39" fill="${c[3]}" opacity=".97"/>`;
  for (let i = 0; i < 51; i++)
    pic += `<circle cx="${R(rand() * 840)}" cy="${R(rand() * 156)}" r="${(0.5 + rand()).toFixed(1)}" fill="white" opacity=".55"/>`;
  function ridge(points, color, wiggle, opacity = 1, trees = 0) {
    let path = '',
      tr = '';
    const go = (a, b, amp) => {
      if (b[0] - a[0] < 5) {
        let [x, y] = b;
        path += `L${x},${y}`;
        if (trees) {
          let h = R(trees * rand() * (0.4 + Math.abs(450 - x) / 400));
          tr += `M${x - 4},${y + 6}l4,-${h + 6} 4,${h + 6}Z`;
        }
        return;
      }
      let m = [R((a[0] + b[0]) / 2), R((a[1] + b[1]) / 2 + (rand() - 0.5) * amp)];
      go(a, m, amp * 0.62);
      go(m, b, amp * 0.62);
    };
    points.slice(1).forEach((p, i) => go(points[i], p, wiggle));
    pic += `<path fill="${color}" opacity="${opacity}" d="M0 560V${points[0][1]}${path}V560Z${tr}"/>`;
  }
  ridge(
    [
      [0, 147],
      [108, 174],
      [177, 228],
      [242, 186],
      [314, 240],
      [359, 225],
      [435, 266],
      [494, 237],
      [546, 251],
      [628, 191],
      [702, 207],
      [840, 144],
    ],
    c[4],
    35,
    0.63
  );
  ridge(
    [
      [0, 99],
      [100, 161],
      [135, 150],
      [227, 241],
      [265, 231],
      [352, 288],
      [408, 265],
      [496, 309],
      [600, 246],
      [670, 234],
      [785, 157],
      [840, 183],
    ],
    c[5],
    27,
    0.77
  );
  ridge(
    [
      [0, 174],
      [145, 238],
      [220, 244],
      [336, 316],
      [417, 322],
      [462, 336],
      [564, 287],
      [648, 284],
      [739, 220],
      [840, 173],
    ],
    c[6],
    19,
    0.91
  );
  pic += `<path fill="url(#lake)" d="M0 332H840V560H0z"/>`;
  for (let i = 0; i < 120; i++) {
    let y = R(332 + rand() * 221),
      x = R(rand() * 840),
      w = R(rand() * 90),
      bright = Math.abs(x - 500) < 68;
    pic += `<path fill="${bright ? c[3] : c[5]}" opacity="${bright ? '.44' : '.16'}" d="M${x} ${y}l${w} .5 -${R(w * 0.54)} 2Z"/>`;
  }
  ridge(
    [
      [0, 237],
      [70, 248],
      [194, 317],
      [355, 363],
      [446, 371],
      [590, 373],
      [718, 318],
      [840, 263],
    ],
    c[7],
    17,
    0.97,
    13
  );
  pic += `<path fill="url(#lake)" d="M70 371H824V560H30z"/>`;
  for (let i = 0; i < 65; i++) {
    let y = R(374 + rand() * 164);
    pic += `<path fill="${i % 3 ? c[5] : c[3]}" opacity=".26" d="M${R(rand() * 822)} ${y}h${R(80 * rand())}v1z"/>`;
  }
  ridge(
    [
      [0, 308],
      [96, 360],
      [230, 406],
      [331, 453],
      [483, 496],
      [599, 476],
      [738, 416],
      [840, 329],
    ],
    c[8],
    22,
    1,
    34
  );
  pic += `<path fill="${c[8]}" d="M0 500H840V560H0z"/></svg>`;
  return (wallpapers[key] = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(pic).replace(/'/g, '%27'));
}
function art(d, kind = 'hero', valid = true) {
  const desk = d.kind === 'desktop';
  const size = d.frame || [d.w, d.h];
  const ratio = Math.min(3, Math.max(0.55, size[0] / size[1] || d.w / d.h || 16 / 10));
  valid = valid && d.w > 0 && d.h > 0;
  const bar = valid ? d.w / d.h : ratio,
    dot = kind === 'mini',
    w = kind === 'hero' ? 187 : dot ? 43 : 254,
    h = kind === 'hero' ? 122 : dot ? 33 : 160;
  const actualW = Math.min(w, h * ratio),
    actualH = actualW / ratio;
  const sw = Math.min(100, (100 * bar) / ratio).toFixed(2),
    sh = Math.min(100, (100 * ratio) / bar).toFixed(2);
  let desktop = !dot
    ? `<div class="topos"><i></i><i></i><i></i><i></i><i></i><span></span><i></i><i></i></div>
 <div class="dock">${['#55baff', '#f7fafc', '#5da5ff', '#73ea66', '#fffaee', '#ffbd6d', '#008cff', '#eff4ff', '#ff4e68', '#5caaff', '#a6a3b1', '#f1f2fc'].map((color) => `<i style="background:${color}"></i>`).join('')}</div>`
    : '';
  const sample =
    kind === 'edit' && valid
      ? `<div class="fontSample" style="--zoom:${Math.max(0.64, Math.min(1.45, 1400 / (d.w / (d.hd ? 2 : 1)))).toFixed(3)}"><span><i></i><i></i><i></i></span><strong>${t('editor.preview')}</strong><em>${t('editor.sample')}</em></div>`
      : '';
  return `<div aria-hidden="true" class="hardware ${kind} ${desk ? 'mac' : ''} ${panelFor(d.panel)?.side === 'inner' ? 'fold' : ''}" style="--aw:${actualW.toFixed(1)}px;--ah:${actualH.toFixed(1)}px;--ratio:${ratio}">
 <div class="glass"><div class="wall" style="width:${sw}%;height:${sh}%;background-image:url('${wallpaper(d.skin)}')">${desktop}${sample}</div></div>
 </div>`;
}
