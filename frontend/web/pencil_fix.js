// Keeps Safari on iPad from taking Apple Pencil strokes for its own gestures.
//
// Safari may take a Pencil stroke drawn quickly after another for one of its
// own gestures (double-tap zoom, Scribble, text selection): the stroke never
// reaches the page, so Flutter never sees it and it isn't drawn.
//
// The page claims every touch for itself: `touch-action: none`, no callout
// and no text selection on html, body and flutter-view, and the browser's
// default for the Pencil's touchstart and touchmove is cancelled. Pointer
// events, which Flutter uses, still fire; fingers are left as they are.
// Issue #349.
(function () {
  'use strict';

  try {
    var style = document.createElement('style');
    style.textContent = 'html, body, flutter-view { touch-action: none; -webkit-touch-callout: none; ' +
      '-webkit-user-select: none; user-select: none; }';
    document.head.appendChild(style);

    function claim(event) {
      var touches = event.changedTouches || [];
      for (var i = 0; i < touches.length; i++) {
        if (touches[i].touchType === 'stylus') {
          if (event.cancelable) event.preventDefault();
          return;
        }
      }
    }
    document.addEventListener('touchstart', claim, { passive: false, capture: true });
    document.addEventListener('touchmove', claim, { passive: false, capture: true });
  } catch (_) {
    // An old browser: the app runs, without the fix.
  }
})();
