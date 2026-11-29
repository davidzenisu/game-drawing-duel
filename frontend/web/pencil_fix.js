// TEMPORARY (#349, troubleshooting): keeps Safari on iPad from taking Apple
// Pencil strokes for its own gestures (double-tap zoom, Scribble, text
// selection), which swallows some strokes drawn quickly one after another:
// they never reach the page. The page claims every touch (`touch-action:
// none`, no callout or selection on html, body and flutter-view) and cancels
// the browser's default for the pencil's touchstart and touchmove. Pointer
// events, which Flutter uses, still fire. Off with &nofix in the address.
(function () {
  'use strict';
  if (location.search.indexOf('nofix') >= 0) {
    window.__pencilFix = 'off';
    return;
  }
  window.__pencilFix = 'on';
  try {
    var style = document.createElement('style');
    style.textContent = 'html, body, flutter-view { touch-action: none; -webkit-touch-callout: none; ' +
      '-webkit-user-select: none; user-select: none; }';
    document.head.appendChild(style);
    window.__pencilPrevented = 0;
    function claim(event) {
      var touches = event.changedTouches || [];
      for (var i = 0; i < touches.length; i++) {
        if (touches[i].touchType === 'stylus') {
          if (event.cancelable) {
            event.preventDefault();
            window.__pencilPrevented++;
          }
          return;
        }
      }
    }
    document.addEventListener('touchstart', claim, { passive: false, capture: true });
    document.addEventListener('touchmove', claim, { passive: false, capture: true });
  } catch (_) {
    window.__pencilFix = 'failed';
  }
})();
