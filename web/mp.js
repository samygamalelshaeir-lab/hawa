(function () {
  const V = '.';
  let lm = null, seg = null, mod = null, fs = null, camLm = null, videoEl = null, poseLm = null;
  let lastHands = [], lastMs = 0, camRunning = false, lastCamAt = 0, camFrames = 0;
  const cv = document.createElement('canvas'); cv.width = 640; cv.height = 480;
  const cx = cv.getContext('2d', { willReadFrequently: true });
  const gcv = document.createElement('canvas'); gcv.width = 160; gcv.height = 120;
  const gx = gcv.getContext('2d', { willReadFrequently: true });
  let img = null;
  const b64 = (u8) => { let s = ''; for (let i = 0; i < u8.length; i++) s += String.fromCharCode(u8[i]); return btoa(s); };

  window.hawaInit = async function () {
    mod = await import('./vision_bundle.mjs');
    fs = await mod.FilesetResolver.forVisionTasks('./wasm');
    const mk = (delegate) => mod.HandLandmarker.createFromOptions(fs, {
      baseOptions: { modelAssetPath: 'models/hand_landmarker.task', delegate: delegate },
      runningMode: 'IMAGE', numHands: 1,
      minHandDetectionConfidence: 0.5, minHandPresenceConfidence: 0.5, minTrackingConfidence: 0.5
    });
    try { lm = await mk('GPU'); window.__hawaDelegate = 'GPU'; }
    catch (e) { lm = await mk('CPU'); window.__hawaDelegate = 'CPU'; }
    try {
      seg = await mod.ImageSegmenter.createFromOptions(fs, {
        baseOptions: { modelAssetPath: 'models/selfie_segmenter.tflite', delegate: 'GPU' },
        runningMode: 'IMAGE', outputCategoryMask: false, outputConfidenceMasks: true
      });
    } catch (e) { seg = null; }
    return 'ok';
  };

  window.hawaSetSource = function (url) {
    return new Promise((res, rej) => {
      const i = new Image();
      i.onload = () => { img = i; res(i.width + 'x' + i.height); };
      i.onerror = () => rej('load failed ' + url);
      i.src = url;
    });
  };

  window.hawaFrame = function (px, py, zoom) {
    if (!img || !lm) return JSON.stringify({ hands: [], ms: 0, gray: '', gw: 160, gh: 120, sx: 0, sy: 0, cw: 1, ch: 1 });
    const iw = img.width, ih = img.height;
    const cw = iw / zoom, ch = ih / zoom;
    const sx = Math.min(Math.max(px, 0), Math.max(0, iw - cw));
    const sy = Math.min(Math.max(py, 0), Math.max(0, ih - ch));
    cx.drawImage(img, sx, sy, cw, ch, 0, 0, 640, 480);
    const t0 = performance.now();
    let r = null;
    try { r = lm.detect(cv); } catch (e) { r = null; }
    const ms = performance.now() - t0;
    const hands = [];
    if (r && r.landmarks) {
      for (const h of r.landmarks) { const f = []; for (const p of h) { f.push(p.x, p.y); } hands.push(f); }
    }
    gx.drawImage(cv, 0, 0, 160, 120);
    const gd = gx.getImageData(0, 0, 160, 120).data;
    const gray = new Uint8Array(160 * 120);
    for (let i = 0; i < 160 * 120; i++) gray[i] = gd[i * 4 + 1];
    return JSON.stringify({ hands: hands, ms: ms, gray: b64(gray), gw: 160, gh: 120, sx: sx, sy: sy, cw: cw, ch: ch });
  };

  window.hawaCameraStart = async function (video) {
    videoEl = video;
    videoEl.autoplay = true;
    videoEl.playsInline = true;
    videoEl.muted = true;
    videoEl.style.width = '100%';
    videoEl.style.height = '100%';
    videoEl.style.objectFit = 'cover';
    videoEl.style.transform = 'scaleX(-1)';
    videoEl.style.display = 'none';
    const stream = await navigator.mediaDevices.getUserMedia({
      video: { facingMode: 'user', width: { ideal: 640 }, height: { ideal: 480 } }, audio: false
    });
    videoEl.srcObject = stream;
    videoEl.style.display = 'block';
    await videoEl.play();
    const mk = (delegate) => mod.HandLandmarker.createFromOptions(fs, {
      baseOptions: { modelAssetPath: 'models/hand_landmarker.task', delegate: delegate },
      runningMode: 'VIDEO', numHands: 1,
      minHandDetectionConfidence: 0.5, minHandPresenceConfidence: 0.5, minTrackingConfidence: 0.5
    });
    try { camLm = await mk('GPU'); } catch (e) { camLm = await mk('CPU'); }
    camRunning = true;
    const loop = () => {
      if (!camRunning) return;
      if (videoEl.readyState >= 2 && videoEl.currentTime !== lastCamAt) {
        lastCamAt = videoEl.currentTime;
        const t0 = performance.now();
        try {
          const r = camLm.detectForVideo(videoEl, performance.now());
          lastMs = performance.now() - t0;
          lastHands = [];
          if (r && r.landmarks) {
            for (const h of r.landmarks) {
              const f = [];
              for (const p of h) { f.push(1 - p.x, p.y); }
              lastHands.push(f);
            }
          }
          camFrames++;
        } catch (e) { lastMs = 0; }
      }
      requestAnimationFrame(loop);
    };
    requestAnimationFrame(loop);
    return 'camera ' + videoEl.videoWidth + 'x' + videoEl.videoHeight;
  };

  window.hawaCameraFrame = function () {
    let gray = '';
    if (videoEl && videoEl.readyState >= 2) {
      gx.drawImage(videoEl, 0, 0, 160, 120);
      const gd = gx.getImageData(0, 0, 160, 120).data;
      const g = new Uint8Array(160 * 120);
      for (let i = 0; i < 160 * 120; i++) g[i] = gd[i * 4 + 1];
      gray = b64(g);
    }
    return JSON.stringify({ hands: lastHands, ms: lastMs, gray: gray, gw: 160, gh: 120, frames: camFrames });
  };

  window.hawaInitPose = async function () {
    if (poseLm) return 'ok';
    const mk = (delegate) => mod.PoseLandmarker.createFromOptions(fs, {
      baseOptions: { modelAssetPath: 'models/pose_landmarker_full.task', delegate: delegate },
      runningMode: 'IMAGE', numPoses: 1,
      minPoseDetectionConfidence: 0.5, minPosePresenceConfidence: 0.5, minTrackingConfidence: 0.5
    });
    try { poseLm = await mk('GPU'); } catch (e) { poseLm = await mk('CPU'); }
    return 'ok';
  };

  window.hawaPoseFrame = function (px, py, zoom) {
    if (!img || !poseLm) return JSON.stringify({ pose: [], ms: 0, sx: 0, sy: 0, cw: 1, ch: 1 });
    const iw = img.width, ih = img.height;
    const cw = iw / zoom, ch = ih / zoom;
    const sx = Math.min(Math.max(px, 0), Math.max(0, iw - cw));
    const sy = Math.min(Math.max(py, 0), Math.max(0, ih - ch));
    cx.drawImage(img, sx, sy, cw, ch, 0, 0, 640, 480);
    const t0 = performance.now();
    let r = null;
    try { r = poseLm.detect(cv); } catch (e) { r = null; }
    const ms = performance.now() - t0;
    const out = [];
    if (r && r.landmarks && r.landmarks.length) {
      for (const p of r.landmarks[0]) out.push(p.x, p.y);
    }
    return JSON.stringify({ pose: out, ms: ms, sx: sx, sy: sy, cw: cw, ch: ch });
  };

  window.hawaReport = function (txt) {
    document.title = txt;
    let d = document.getElementById('hawa-report');
    if (!d) { d = document.createElement('div'); d.id = 'hawa-report'; d.style.display = 'none'; document.body.appendChild(d); }
    d.textContent = txt;
  };

  window.hawaMask = function () {
    if (!seg || !img) return JSON.stringify({});
    try {
      const r = seg.segment(cv);
      const m = r.confidenceMasks && r.confidenceMasks[0];
      if (!m) return JSON.stringify({});
      const f = m.getAsFloat32Array();
      const w = m.width, h = m.height;
      const ow = 96, oh = 128;
      const out = new Uint8Array(ow * oh);
      for (let y = 0; y < oh; y++) {
        for (let x = 0; x < ow; x++) {
          const sx2 = Math.floor(x * w / ow), sy2 = Math.floor(y * h / oh);
          out[y * ow + x] = Math.max(0, Math.min(255, Math.round(f[sy2 * w + sx2] * 255)));
        }
      }
      return JSON.stringify({ mask: b64(out), mw: ow, mh: oh });
    } catch (e) { return JSON.stringify({}); }
  };
})();
