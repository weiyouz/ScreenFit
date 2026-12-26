'use strict';
// Shared with the static catalog. The Swift host always checks dimensions again before use.
const Fit = (() => {
  const margins = [0, 3, 6, 8];
  const factors = [0.9, 1, 1.1];
  const integer = (n) => Number.isInteger(n) && n >= 320 && n <= 8192;
  const round = (n, hd) => hd ? Math.round(n / 2) * 2 : Math.round(n);
  function size(base, factor = 1, margin = 0, hd = true) {
    const h = base.h * (1 - margin / 50);
    const max = 8192 / Math.max(base.w, h);
    const min = 320 / Math.min(base.w, h);
    const scale = Math.max(min, Math.min(max, factor));
    return [round(base.w * scale, hd), round(h * scale, hd)];
  }
  function matches(base, width, height, margin) {
    const target = width * base.h / base.w * (1 - margin / 50);
    return Math.abs(target - height) <= 1.01 + base.h / base.w;
  }
  function preset(panel, orientation, usage, margin, hiDPI = true) {
    const { w, h } = panel;
    const base = orientation === 'portrait' ? { w: h, h: w } : { w, h };
    const factor = usage === 'workspace' ? 1.1 : usage === 'reading' ? 0.9 : 1;
    const [width, height] = size(base, factor, margin, hiDPI);
    return { schema: 'screenfit.community/v1', panel: panel.id, orientation, width, height, hiDPI, margin, usage };
  }
  return { margins, factors, integer, round, size, matches, preset };
})();
