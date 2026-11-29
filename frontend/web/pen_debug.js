// TEMPORARY diagnostic for issue #349 (pen strokes lost); not to be merged.
// Only runs with ?pentest in the address (kept for the tab). One line per
// pen stroke, numbered, newest first, in an overlay that lets every touch
// through:
//
//   #4 @120,480 +305ms 20mv 60px 179ms | fl d1 m21 u1 h2 | pad hit s1 p21 | t s1 e1
//
// - +gap since the previous stroke ended, moves, farthest distance, length
// - fl: what Flutter received (down, move, up, hover, cancel; main.dart)
// - @x,y: where the stroke started, in CSS pixels from the top left
// - pad: whether the pen landed on the canvas (hit, hit-LOCKED before Ready,
//   or MISSED), then strokes begun and points added (sketch_canvas.dart)
// - t: Safari's touchstart / touchend / touchcancel during the stroke
// - flags: CANCEL, buttons-0 moves (zero/cz) and what pen_fix changed (fix)
// Other events (click, dblclick, gesture…, Flutter between strokes) get a
// line of their own.
(function () {
  'use strict';
  var KEY = 'drawing-duel:pentest';
  try {
    if (location.search.indexOf('pentest') >= 0) sessionStorage.setItem(KEY, '1');
    if (!sessionStorage.getItem(KEY)) return;
  } catch (_) {
    if (location.search.indexOf('pentest') < 0) return;
  }

  var lines = [];
  var box = null;
  var t0 = performance.now();
  var count = 0;
  var active = {};
  var lastUp = null;

  function ms() { return Math.round(performance.now() - t0); }

  function show() {
    if (!box) {
      box = document.createElement('div');
      box.style.cssText = 'position:fixed;left:0;right:0;top:0;max-height:40%;overflow:hidden;' +
        'background:rgba(0,0,0,.8);color:#0f0;font:12px/1.35 monospace;white-space:pre;' +
        'padding:4px;z-index:2147483647;pointer-events:none';
      document.documentElement.appendChild(box);
    }
    box.textContent = lines.slice(-24).reverse().join('\n');
  }

  function log(text) {
    lines.push(text);
    show();
  }

  // Counts per stroke: what Flutter and the canvas report (console lines
  // starting with "FLT "), and Safari's touch events. Events outside a
  // stroke go to `idle`.
  var idle = {};
  var current = idle;

  function add(counts, key) { counts[key] = (counts[key] || 0) + 1; }

  var consoleLog = console.log;
  console.log = function () {
    var text = String(arguments[0]);
    if (text.indexOf('FLT ') === 0) {
      add(current, text.slice(4));
      return;
    }
    return consoleLog.apply(console, arguments);
  };

  function n(counts, key) { return counts[key] || 0; }

  function summary(counts) {
    var parts = [];
    for (var k in counts) parts.push(k + '×' + counts[k]);
    return parts.join(' ');
  }

  window.addEventListener('pointerdown', function (e) {
    if (e.pointerType !== 'pen') return;
    var between = summary(idle);
    if (between) log('   between strokes: ' + between);
    idle = {};
    count++;
    var s = active[e.pointerId] = {
      no: count, gap: lastUp === null ? '-' : '+' + (ms() - lastUp) + 'ms', at: ms(),
      x: e.clientX, y: e.clientY, at0: '@' + Math.round(e.clientX) + ',' + Math.round(e.clientY), moves: 0, far: 0, zero: 0, cz: 0,
      fix0: window.__penFixPatched, counts: {}, others: Object.keys(active).length,
    };
    current = s.counts;
    if (e.buttons !== 1) add(s.counts, 'downButtons' + e.buttons);
  }, true);

  window.addEventListener('pointermove', function (e) {
    var s = active[e.pointerId];
    if (!s) return;
    s.moves++;
    if (e.buttons === 0) s.zero++;
    if (typeof e.getCoalescedEvents === 'function') {
      e.getCoalescedEvents().forEach(function (c) { if (c.buttons === 0) s.cz++; });
    }
    var d = Math.hypot(e.clientX - s.x, e.clientY - s.y);
    if (d > s.far) s.far = d;
  }, true);

  function end(cancelled) {
    return function (e) {
      var s = active[e.pointerId];
      if (!s) return;
      delete active[e.pointerId];
      lastUp = ms();
      var length = ms() - s.at;
      // Report once Flutter and the canvas have handled the up too.
      setTimeout(function () {
        if (current === s.counts) current = idle;
        var c = s.counts;
        var fix = window.__penFixPatched === undefined ? 'NOFIX' : window.__penFixPatched - s.fix0;
        var flags = [];
        if (cancelled) flags.push('**CANCEL**');
        if (s.others) flags.push('others=' + s.others);
        var editables = document.querySelectorAll('input,textarea,[contenteditable]').length;
        if (editables) flags.push('editables=' + editables);
        if (s.zero || s.cz) flags.push('zero=' + s.zero + ' cz=' + s.cz + ' fix=' + fix);
        if (n(c, 'pad-hit') && n(c, 'stroke-begin') === 0) flags.push('<<< ON CANVAS, NOT DRAWN');
        var extra = [];
        for (var k in c) {
          if (!/^(down|move|up|hover|cancel) |^stroke-|^touch(start|end|cancel)$|^pad-hit/.test(k)) extra.push(k + '\u00d7' + c[k]);
        }
        function fl(change) {
          var total = 0;
          for (var k in c) if (k.indexOf(change + ' ') === 0) total += c[k];
          return total;
        }
        log('#' + s.no + ' ' + s.at0 + ' ' + s.gap + ' ' + s.moves + 'mv ' + Math.round(s.far) + 'px ' + length + 'ms' +
          ' | fl d' + fl('down') + ' m' + fl('move') + ' u' + fl('up') + ' h' + fl('hover') +
          (fl('cancel') ? ' c' + fl('cancel') : '') +
          ' | pad ' + (n(c, 'pad-hit') ? 'hit ' : n(c, 'pad-hit-locked') ? 'hit-LOCKED ' : 'MISSED ') +
          's' + n(c, 'stroke-begin') + ' p' + n(c, 'stroke-point') +
          ' | t s' + n(c, 'touchstart') + ' e' + n(c, 'touchend') + (n(c, 'touchcancel') ? ' c' + n(c, 'touchcancel') : '') +
          (flags.length ? ' ' + flags.join(' ') : '') + (extra.length ? ' [' + extra.join(' ') + ']' : ''));
      }, 60);
    };
  }
  window.addEventListener('pointerup', end(false), true);
  window.addEventListener('pointercancel', end(true), true);

  ['touchstart', 'touchend', 'touchcancel'].forEach(function (type) {
    window.addEventListener(type, function (e) {
      var t = e.changedTouches && e.changedTouches[0];
      add(current, t && t.touchType !== 'stylus' ? type + '-finger' : type);
    }, true);
  });
  ['dblclick', 'click', 'gesturestart', 'gesturechange', 'gestureend', 'contextmenu', 'selectstart', 'dragstart',
    'blur', 'visibilitychange', 'focusin', 'beforeinput', 'compositionstart'].forEach(function (type) {
    window.addEventListener(type, function (e) {
      log('   ' + type + (e.target && e.target.tagName ? ' on ' + e.target.tagName.toLowerCase() : ''));
    }, true);
  });

  setTimeout(function () {
    log('pencil fix ' + window.__pencilFix + ', editables=' +
      document.querySelectorAll('input,textarea,[contenteditable]').length);
  }, 3000);
  log('pentest: view ' + innerWidth + 'x' + innerHeight + ' ' + navigator.userAgent.replace(/^Mozilla\/5\.0 /, '').slice(0, 90) + ' dpr=' + devicePixelRatio);
})();
