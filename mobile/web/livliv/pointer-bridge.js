// Pointer tracking belongs to a mounted player, never to the app shell.
(() => {
  function bindGaze(frame) {
    let latest = null;
    let raf = null;
    let activeTouch = null;
    let resetTimer = null;
    let active = false;
    const options = {capture: true, passive: true};

    function post(data) {
      if (frame.isConnected) {
        frame.contentWindow?.postMessage(
          JSON.stringify({type: 'dentstudy-livliv-gaze', ...data}), location.origin);
      }
    }
    function cancelPending() {
      if (raf !== null) cancelAnimationFrame(raf);
      if (resetTimer !== null) clearTimeout(resetTimer);
      raf = resetTimer = latest = activeTouch = null;
    }
    function resetGaze() {
      cancelPending();
      if (active) post({reset: true});
    }
    function send() {
      raf = null;
      if (!active || !latest || !frame.isConnected) return;
      const r = frame.getBoundingClientRect();
      if (!r.width || !r.height) return;
      const clamp = n => Math.max(-1, Math.min(1, n));
      const x = clamp((latest.x - (r.left + r.width / 2)) / Math.max(r.width, innerWidth * .45));
      const y = clamp(((r.top + r.height * .36) - latest.y) / Math.max(r.height, innerHeight * .45));
      post({x, y});
    }
    function track(event) {
      if (resetTimer !== null) clearTimeout(resetTimer);
      resetTimer = null;
      latest = {x: event.clientX, y: event.clientY};
      if (raf === null) raf = requestAnimationFrame(send);
    }
    function down(event) {
      if (event.pointerType !== 'touch' || !event.isPrimary) return;
      activeTouch = event.pointerId;
      track(event);
    }
    function move(event) {
      if (event.pointerType === 'touch' && event.pointerId !== activeTouch) return;
      if (['mouse', 'pen', 'touch'].includes(event.pointerType)) track(event);
    }
    function finishTouch(event) {
      if (event.pointerType !== 'touch' || event.pointerId !== activeTouch) return;
      activeTouch = null;
      resetTimer = setTimeout(resetGaze, 900);
    }
    function leave() {
      if (activeTouch === null) resetGaze();
    }
    function pause() {
      cancelPending();
      active = false;
      window.removeEventListener('pointerdown', down, options);
      window.removeEventListener('pointermove', move, options);
      window.removeEventListener('pointerup', finishTouch, options);
      window.removeEventListener('pointercancel', finishTouch, options);
      document.removeEventListener('pointerleave', leave);
    }
    function resume() {
      if (document.hidden) return pause();
      if (active) return;
      active = true;
      window.addEventListener('pointerdown', down, options);
      window.addEventListener('pointermove', move, options);
      window.addEventListener('pointerup', finishTouch, options);
      window.addEventListener('pointercancel', finishTouch, options);
      document.addEventListener('pointerleave', leave);
    }
    document.addEventListener('visibilitychange', resume);
    window.addEventListener('pagehide', pause);
    window.addEventListener('pageshow', resume);
    resume();
    return () => {
      pause();
      document.removeEventListener('visibilitychange', resume);
      window.removeEventListener('pagehide', pause);
      window.removeEventListener('pageshow', resume);
    };
  }

  // The iframe load event can precede completion of player.load(). Observe
  // frame.js's readiness signal instead of polling or assuming WebGL worked.
  window.dentstudyMountLivLiv = (frame, report) => {
    let disposed = false;
    let observer, timeout, unbind;
    function clearLoad() {
      observer?.disconnect();
      observer = null;
      clearTimeout(timeout);
      unbind?.();
      unbind = null;
    }
    function dispose() {
      disposed = true;
      clearLoad();
      frame.removeEventListener('load', onLoad);
      frame.removeEventListener('error', fail);
    }
    function fail() {
      if (disposed) return;
      dispose();
      report('failed');
    }
    function onLoad() {
      if (disposed) return;
      const doc = frame.contentDocument;
      if (doc?.URL === 'about:blank') return;
      if (!doc?.querySelector('#stage')) return fail();
      // The selected character can change in the separate conversation tab,
      // causing frame.js to reload this same iframe.
      clearLoad();
      function checkReady() {
        if (disposed || frame.contentDocument !== doc || unbind) return;
        const state = doc.documentElement.dataset.playerReady;
        if (state === 'failed') return fail();
        if (state !== 'true' && state !== 'cover') return;
        observer?.disconnect();
        observer = null;
        clearTimeout(timeout);
        // A static cover is usable as soon as decoded. It needs no tracking.
        unbind = state === 'cover' ? () => {} : bindGaze(frame);
        report('ready');
      }
      observer = new MutationObserver(checkReady);
      observer.observe(doc.documentElement, {attributeFilter: ['data-player-ready']});
      checkReady();
      if (!disposed && !unbind) {
        report('loading');
        timeout = setTimeout(fail, 15000);
      }
    }
    frame.addEventListener('load', onLoad);
    frame.addEventListener('error', fail);
    timeout = setTimeout(fail, 15000);
    return dispose;
  };

  // The standalone room creates its own persistent iframe in HTML.
  const room = document.querySelector('iframe#kujira');
  if (room) {
    const unbind = bindGaze(room);
    window.addEventListener('dentstudy-room-stop', unbind, {once: true});
  }
})();
