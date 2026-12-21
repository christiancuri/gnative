import Foundation

/// The runtime safety net of the contrast repair. The static pass (ContrastRepair) cannot see class and selector rules,
/// the real cascade or inheritance; this script, injected by the app into its own content world (page JavaScript stays
/// off, no network, no messaging), asks the web view what each text element really looks like and fixes the ones that
/// do not read. One read pass over at most 5,000 elements, then one write pass; it runs once the document is ready and
/// again after images and styles have loaded. The target is 7:1 (4.5:1 for large or bold text), the threshold 4.5:1 (3:1).
enum MessageContrastScript {
    static let source = """
    (function () {
      'use strict';
      var MAX = 5000;
      var SKIP = { SCRIPT: 1, STYLE: 1, NOSCRIPT: 1, IMG: 1, VIDEO: 1, CANVAS: 1, TEMPLATE: 1, HEAD: 1, META: 1, LINK: 1, BR: 1, HR: 1,
                   svg: 1, SVG: 1 };
      function number(text) { return text.slice(-1) === '%' ? parseFloat(text) / 100 : parseFloat(text); }
      function parse(value) {
        var m = /^rgba?\\(\\s*([\\d.]+)[,\\s]+([\\d.]+)[,\\s]+([\\d.]+)(?:[,\\s/]+([\\d.]+%?))?\\s*\\)$/.exec(value);
        if (m) return { r: m[1] / 255, g: m[2] / 255, b: m[3] / 255, a: m[4] === undefined ? 1 : number(m[4]) };
        m = /^color\\(srgb\\s+([\\d.]+)\\s+([\\d.]+)\\s+([\\d.]+)(?:\\s*\\/\\s*([\\d.]+%?))?\\s*\\)$/.exec(value);
        if (m) return { r: +m[1], g: +m[2], b: +m[3], a: m[4] === undefined ? 1 : number(m[4]) };
        return null;
      }
      function parseHex(value) {
        var m = /^#([0-9a-f]{6})$/i.exec((value || '').trim());
        if (!m) return null;
        var n = parseInt(m[1], 16);
        return { r: ((n >> 16) & 255) / 255, g: ((n >> 8) & 255) / 255, b: (n & 255) / 255, a: 1 };
      }
      function blend(top, under) {
        return { r: top.r * top.a + under.r * (1 - top.a), g: top.g * top.a + under.g * (1 - top.a),
                 b: top.b * top.a + under.b * (1 - top.a), a: 1 };
      }
      function channel(v) { return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }
      function luminance(c) { return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b); }
      function contrast(a, b) {
        var x = luminance(a), y = luminance(b);
        return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
      }
      function toHSL(c) {
        var max = Math.max(c.r, c.g, c.b), min = Math.min(c.r, c.g, c.b), l = (max + min) / 2, d = max - min, h = 0, s = 0;
        if (d > 0) {
          s = d / (1 - Math.abs(2 * l - 1));
          if (max === c.r) h = ((c.g - c.b) / d) % 6; else if (max === c.g) h = (c.b - c.r) / d + 2; else h = (c.r - c.g) / d + 4;
          h *= 60; if (h < 0) h += 360;
        }
        return { h: h, s: s, l: l };
      }
      function fromHSL(h, s, l) {
        var chroma = (1 - Math.abs(2 * l - 1)) * s, sector = h / 60, x = chroma * (1 - Math.abs(sector % 2 - 1)), t;
        switch (Math.floor(sector) % 6) {
          case 0: t = [chroma, x, 0]; break; case 1: t = [x, chroma, 0]; break; case 2: t = [0, chroma, x]; break;
          case 3: t = [0, x, chroma]; break; case 4: t = [x, 0, chroma]; break; default: t = [chroma, 0, x];
        }
        var o = l - chroma / 2;
        return { r: t[0] + o, g: t[1] + o, b: t[2] + o, a: 1 };
      }
      function hex(c) {
        function byte(v) { var n = Math.round(Math.min(Math.max(v, 0), 1) * 255); return (n < 16 ? '0' : '') + n.toString(16); }
        return '#' + byte(c.r) + byte(c.g) + byte(c.b);
      }
      /* Same hue and saturation, lightness moved as little as possible until the target contrast passes. */
      function repaired(color, bg, target) {
        var white = { r: 1, g: 1, b: 1, a: 1 }, black = { r: 0, g: 0, b: 0, a: 1 };
        var towardWhite = contrast(white, bg) >= contrast(black, bg), hsl = toHSL(color);
        var extreme = towardWhite ? 1 : 0, goal = target + 0.1;
        if (contrast(fromHSL(hsl.h, hsl.s, extreme), bg) < goal) return towardWhite ? white : black;
        var passing = extreme, failing = hsl.l;
        for (var i = 0; i < 20; i++) {
          var middle = (passing + failing) / 2;
          if (contrast(fromHSL(hsl.h, hsl.s, middle), bg) >= goal) passing = middle; else failing = middle;
        }
        return fromHSL(hsl.h, hsl.s, passing);
      }

      var repairs = 0;
      function run() {
        var root = document.querySelector('.gn-body');
        if (!root) return;
        var page = parseHex(getComputedStyle(document.documentElement).getPropertyValue('--gn-page-bg')) || { r: 1, g: 1, b: 1, a: 1 };
        var cache = new Map();
        function background(el) {
          if (!el) return page;
          if (cache.has(el)) return cache.get(el);
          var parent = background(el.parentElement), style = getComputedStyle(el), result;
          if (parent === null || (style.backgroundImage && style.backgroundImage !== 'none')) {
            result = null; /* an image or gradient: the colour behind is unknown */
          } else {
            var paint = parse(style.backgroundColor);
            if (!paint || paint.a === 0) result = parent; else result = paint.a >= 0.99 ? paint : blend(paint, parent);
          }
          cache.set(el, result);
          return result;
        }
        var writes = [], all = root.querySelectorAll('*'), limit = Math.min(all.length, MAX);
        for (var i = 0; i < limit; i++) {
          var el = all[i];
          if (SKIP[el.tagName] || SKIP[el.nodeName]) continue;
          var hasText = false;
          for (var n = el.firstChild; n; n = n.nextSibling) { if (n.nodeType === 3 && /\\S/.test(n.nodeValue)) { hasText = true; break; } }
          if (!hasText || el.getClientRects().length === 0) continue;
          var style = getComputedStyle(el);
          if (style.visibility === 'hidden' || parseFloat(style.opacity) < 0.1) continue;
          var bg = background(el), text = parse(style.color);
          if (!bg || !text) continue;
          if (text.a < 1) text = blend(text, bg);
          var size = parseFloat(style.fontSize), weight = parseInt(style.fontWeight, 10) || 400;
          var large = size >= 24 || (weight >= 700 && size >= 18.66);
          if (contrast(text, bg) >= (large ? 3 : 4.5)) continue;
          writes.push([el, hex(repaired(text, bg, large ? 4.5 : 7))]);
        }
        for (var j = 0; j < writes.length; j++) writes[j][0].style.setProperty('color', writes[j][1], 'important');
        repairs += writes.length;
        document.documentElement.setAttribute('data-gn-contrast', String(repairs));
      }
      run();
      window.addEventListener('load', run);
    })();
    """
}
