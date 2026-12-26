'use strict';

const $ = id => document.getElementById(id);
const viewport = $('screen'), canvas = $('surface'), video = $('media');
const keys = new Set(), steering = {x: 0, y: 0};
const gates = Array.from({length: 8}, () => $('gates').appendChild(document.createElement('i')));
const header = 48;
let session, token = location.hash.slice(1), stickId, boostId, moveFrame;
if (location.hash) history.replaceState(null, '', location.pathname);

function panel(message, connecting = false) {
  $('pair').hidden = false;
  $('notice').textContent = message;
  $('join').hidden = connecting;
  $('join').textContent = token ? 'Reconnect' : 'Connect';
  $('keylabel').hidden = Boolean(token) || connecting;
  $('key').disabled = $('keylabel').hidden;
  $('leave').disabled = !connecting;
  $('link').textContent = connecting ? 'Pairing' : 'Offline';
  $('link').removeAttribute('data-live');
}

function clock(ticks) {
  const pad = n => String(n).padStart(2, '0');
  const cs = Math.floor(ticks * 100 / 120);
  return pad(Math.floor(cs / 6000)) + ':' + pad(Math.floor(cs / 100) % 60) + '.' + pad(cs % 100);
}

// The HUD belongs to the displayed frame. A receive callback can run several
// frames ahead of presentation and must never move the gate or update the clock.
function show(m, width, height) {
  const [frame, seq, tick, x, y, z, speed, score, state, rig, aimX, aimY] = m;
  $('hud').hidden = $('controls').hidden = false;
  $('pair').hidden = true;
  viewport.dataset.frame = frame;
  viewport.dataset.input = seq;
  $('time').textContent = clock(tick);
  $('score').textContent = score + ' / 8';
  $('speed').textContent = (speed / 1000).toFixed(2);
  $('view').textContent = ['Chase', 'Wing', 'Orbit'][rig];
  gates.forEach((g, i) => { g.className = i < score ? 'passed' : i === score ? 'next' : ''; });
  $('aim').toggleAttribute('hidden', aimX < 0);
  if (aimX >= 0) {
    $('aim').style.left = (aimX * 100 / width) + '%';
    $('aim').style.top = (aimY * 100 / height) + '%';
  }
  $('prompt').hidden = state === 1;
  $('message').textContent = ['Fly through all eight gates', '', 'Gate missed', 'Course clear'][state];
  $('launch').textContent = state ? 'Fly again' : 'Launch';
}

// A direct WebCodecs path on secure contexts (including loopback), and
// MediaSource for phones on plain HTTP and synchronized AAC playback.
// Each fragment contains just one display-order AVC access unit.
function avcConfig(init) {
  const bytes = new Uint8Array(init);
  for (let i = 4; i + 8 < bytes.length; i++) {
    if (bytes[i] === 97 && bytes[i+1] === 118 && bytes[i+2] === 99 && bytes[i+3] === 67) {
      const length = new DataView(init).getUint32(i-4);
      if (length < 12 || i-4+length > bytes.length) break;
      const description = init.slice(i+4, i-4+length);
      const id = Array.from(new Uint8Array(description, 1, 3), b => b.toString(16).padStart(2, '0')).join('');
      return {codec: 'avc1.' + id, description, optimizeForLatency: true};
    }
  }
  throw new Error('Missing AVC configuration');
}

// Hardware may prepend an access unit delimiter or SEI. Only a VCL NAL
// determines whether a sample is an independently decodable IDR.
function sampleType(data) {
  const view = new DataView(data.buffer, data.byteOffset, data.byteLength);
  for (let i = 0; i + 4 < data.length;) {
    const n = view.getUint32(i);
    if (!n || n > data.length - i - 4) break;
    const type = data[i + 4] & 31;
    if (type === 5 || type === 1) return type === 5 ? 'key' : 'delta';
    i += n + 4;
  }
  throw new Error('Invalid AVC sample');
}

class Flight {
  constructor() {
    this.seq = this.sent = this.displayed = 0;
    this.pending = new Map();
    this.queue = [];
    this.last = performance.now();
    this.recovery = 0;
    this.count = 0;
    this.socket = new WebSocket('ws://' + location.host + '/play', ['flex-play-v1', 'pair.' + token]);
    this.socket.binaryType = 'arraybuffer';
    this.socket.onmessage = event => {
      try { this.receive(event.data); }
      catch { this.end('Invalid video packet'); }
    };
    this.socket.onclose = () => {
      if (!this.rate) token = '';
      this.end(this.rate ? 'Flight disconnected' : 'Check the pairing key and close other flights');
    };
    this.timer = setInterval(() => this.checkPlayback(), 150);
  }
  checkPlayback() {
    const now = performance.now();
    if (now - this.last > 5000) return this.end('Video timed out');
    // Underflow can run the video clock past the end of the received range.
    // Waiting for that timestamp may then need more pictures than the host
    // permits in flight. Seek within the data we have, keeping the display
    // acknowledgment tied to an actual presentation callback.
    if (!this.buffer || !this.pending.size || now - this.last < 300 || now - this.recovery < 400) return;
    const ranges = video.buffered;
    const i = ranges.length - 1;
    if (i < 0 || ranges.end(i) * this.rate < this.displayed + .5) return;
    this.recovery = now;
    const headroom = this.sound ? .23 : .75 / this.rate;
    video.currentTime = Math.max(ranges.start(i), this.displayed / this.rate, ranges.end(i) - headroom);
    if (video.paused) video.play().catch(() => this.end('Allow muted playback and reconnect'));
  }
  end(message) {
    if (session !== this) return;
    session = null;
    clearInterval(this.timer);
    this.socket.onclose = this.socket.onmessage = null;
    this.socket.close();
    if (this.decoder && this.decoder.state !== 'closed') this.decoder.close();
    if (this.rvfc) video.cancelVideoFrameCallback(this.rvfc);
    cancelAnimationFrame(this.raf);
    video.onerror = null;
    if (this.objectURL) {
      video.pause();
      video.removeAttribute('src');
      video.load();
      URL.revokeObjectURL(this.objectURL);
    }
    video.muted = true;
    $('sound').hidden = video.hidden = canvas.hidden = $('controls').hidden = $('hud').hidden = true;
    release();
    panel(message);
  }
  send(press = 0) {
    if (this.socket.readyState !== WebSocket.OPEN) return;
    if (this.socket.bufferedAmount > 4096) return this.end('Input connection stalled');
    const data = new DataView(new ArrayBuffer(12));
    const down = (a, b) => Number(keys.has(a) || keys.has(b));
    const dx = down('KeyD', 'ArrowRight') - down('KeyA', 'ArrowLeft');
    const dy = down('KeyW', 'ArrowUp') - down('KeyS', 'ArrowDown');
    data.setUint32(0, ++this.seq, true);
    data.setUint32(4, this.displayed, true);
    data.setInt8(8, dx * 100 || steering.x);
    data.setInt8(9, dy * 100 || steering.y);
    data.setUint8(10, Number(keys.has('Space') || boostId !== undefined));
    data.setUint8(11, press);
    this.socket.send(data);
  }
  present(frame) {
    if (session !== this || frame <= this.displayed || !this.pending.has(frame)) return;
    show(this.pending.get(frame), this.width, this.height);
    this.displayed = frame;
    for (const id of this.pending.keys()) if (id <= frame) this.pending.delete(id);
    const now = performance.now();
    if (!this.since) {
      $('link').dataset.live = '';
      $('link').textContent = 'Live';
      this.since = now;
    } else this.count++;
    if (now - this.since >= 1000) {
      $('link').textContent = Math.round(this.count * 1000 / (now - this.since)) + ' fps';
      this.count = 0;
      this.since = now;
    }
    this.last = now;
    this.send();
  }
  receive(data) {
    const words = new DataView(data, 0, header);
    const m = Array.from({length: 12}, (_, i) => words.getInt32(i * 4, true));
    if (!this.rate) {
      if (m[0] !== 0 || !m[1]) throw new Error();
      [, this.rate, this.width, this.height] = m;
      this.sound = m[4] === 48000 && m[5] === 2;
      if (!this.sound && (m[4] || m[5])) throw new Error();
      this.window = this.sound ? m[6] : 6;
      if (this.window < 1 || this.window > 32) throw new Error();
      document.documentElement.style.setProperty('--aspect', this.width / this.height);
      this.initialize(data.slice(header)).catch(() => this.end(this.sound
        ? 'H.264 and AAC playback unavailable. Start the host without --sound.'
        : 'H.264 playback unavailable in this browser'));
      return;
    }
    if (m[0] !== ++this.sent || this.pending.size >= this.window) throw new Error();
    this.pending.set(m[0], m);
    this.queue.push({frame: m[0], bytes: new Uint8Array(data, header)});
    this.pump();
  }
  async initialize(init) {
    const config = avcConfig(init);
    const supported = !this.sound && window.VideoDecoder &&
      await VideoDecoder.isConfigSupported(config).catch(() => null);
    if (session !== this) return;
    if (supported?.supported) {
      canvas.width = this.width;
      canvas.height = this.height;
      const ctx = canvas.getContext('2d', {alpha: false, desynchronized: true});
      canvas.hidden = false;
      this.decoder = new VideoDecoder({
        output: picture => {
          try {
            if (session !== this) return;
            ctx.drawImage(picture, 0, 0);
            this.present(Math.round(picture.timestamp * this.rate / 1e6) + 1);
          } finally { picture.close(); }
        },
        error: () => this.end('The H.264 decoder stopped')
      });
      this.decoder.configure(config);
      this.pump();
      return;
    }
    const mime = 'video/mp4; codecs="' + config.codec + (this.sound ? ',mp4a.40.2' : '') + '"';
    const Source = [window.MediaSource, window.ManagedMediaSource].find(api => api?.isTypeSupported(mime));
    if (!Source) throw new Error();
    const media = new Source();
    media.addEventListener('sourceopen', () => {
      if (session !== this || this.buffer) return;
      try {
        this.buffer = media.addSourceBuffer(mime);
        this.buffer.addEventListener('updateend', () => this.pump());
        this.buffer.appendBuffer(init);
        video.play().catch(() => this.end('Allow muted playback and reconnect'));
      } catch { this.end('Could not open the video stream'); }
    });
    video.hidden = false;
    video.muted = true;
    $('sound').hidden = !this.sound;
    soundState();
    video.disableRemotePlayback = true;
    video.onerror = () => this.end('Video playback stopped');
    video.src = this.objectURL = URL.createObjectURL(media);
    if ('requestVideoFrameCallback' in video) {
      const step = (_, info) => {
        if (session !== this) return;
        this.present(Math.round(info.mediaTime * this.rate) + 1);
        this.rvfc = video.requestVideoFrameCallback(step);
      };
      this.rvfc = video.requestVideoFrameCallback(step);
    } else {
      const step = () => {
        if (session !== this) return;
        if (video.readyState >= 2) this.present(Math.floor(video.currentTime * this.rate) + 1);
        this.raf = requestAnimationFrame(step);
      };
      this.raf = requestAnimationFrame(step);
    }
  }
  pump() {
    if (session !== this) return;
    if (this.decoder) {
      while (this.queue.length) {
        const {frame, bytes} = this.queue.shift();
        const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
        const moof = view.getUint32(0);
        if (moof < 8 || moof + view.getUint32(moof) !== bytes.length) throw new Error();
        const data = bytes.subarray(moof + 8);
        const type = sampleType(data);
        const timestamp = Math.round((frame-1) * 1e6 / this.rate);
        this.decoder.decode(new EncodedVideoChunk({type, timestamp, data}));
      }
    } else if (this.buffer && !this.buffer.updating) {
      try {
        const ranges = this.buffer.buffered;
        if (ranges.length && video.currentTime - ranges.start(0) > 4) {
          this.buffer.remove(0, video.currentTime - 2);
          return;
        }
        // A short burst after Wi-Fi jitter should not permanently add lag.
        if (ranges.length) {
          const lag = ranges.end(ranges.length-1) - video.currentTime;
          // AAC players may need 200 ms to refill the output device. Keep
          // a little extra before speeding up, and avoid cycling the clock
          // at every audio hop when the buffered range straddles the target.
          const speed = this.sound
            ? (lag > .32 || (lag > .26 && video.playbackRate > 1) ? 1.05 : 1)
            : (lag * this.rate > 3.5 ? 1.15 : 1);
          if (video.playbackRate !== speed) video.playbackRate = speed;
        }
        if (this.queue.length) this.buffer.appendBuffer(this.queue.shift().bytes);
      } catch { this.end('The video buffer stopped'); }
    }
  }
}

function connect() {
  if (session) return;
  if (!/^[0-9a-f]{32}$/i.test(token)) { token = ''; return panel('Pair with Orbit'); }
  token = token.toLowerCase();
  panel('Opening flight video…', true);
  session = new Flight();
}
$('pairing').onsubmit = event => {
  event.preventDefault();
  token ||= $('key').value.trim();
  $('key').value = '';
  connect();
};
$('leave').onclick = () => session?.end('Disconnected');
function soundState() {
  $('sound').setAttribute('aria-pressed', String(!video.muted));
  $('sound').title = video.muted ? 'Enable sound (M)' : 'Mute (M)';
}
// Unmute inside a user gesture, including on mobile Safari. Pairing always
// starts silent, even on a previously audible connection.
$('sound').onclick = () => {
  if (!session?.sound || $('sound').hidden) return;
  const flight = session;
  video.muted = !video.muted;
  soundState();
  if (!video.muted) video.play().catch(() => {
    if (session !== flight) return;
    video.muted = true;
    soundState();
    video.play().catch(() => flight.end('Allow muted playback and reconnect'));
  });
};
$('launch').onclick = $('retry').onclick = () => session?.send(1);
$('camera').onclick = () => session?.send(2);
if (document.fullscreenEnabled) {
  $('full').hidden = false;
  $('full').onclick = () => {
    if (document.fullscreenElement) document.exitFullscreen();
    else $('deck').requestFullscreen().catch(() => {});
  };
}

const codes = ['KeyA', 'KeyD', 'KeyS', 'KeyW', 'ArrowLeft', 'ArrowRight', 'ArrowDown', 'ArrowUp', 'Space', 'KeyV', 'KeyR', 'KeyM', 'Enter'];
function key(event) {
  if (!session || !codes.includes(event.code)) return;
  if ((event.ctrlKey || event.metaKey || event.altKey) && !keys.has(event.code)) return;
  if (event.code === 'Enter' && event.target instanceof HTMLButtonElement) return;
  event.preventDefault();
  if (event.repeat) return;
  const down = event.type === 'keydown';
  if (event.code === 'KeyM') {
    if (down) $('sound').click();
    return;
  }
  if (['KeyV', 'KeyR', 'Enter'].includes(event.code)) {
    if (down) session.send(event.code === 'KeyV' ? 2 : 1);
    return;
  }
  if (down) keys.add(event.code);
  else keys.delete(event.code);
  session.send();
}
window.addEventListener('keydown', key);
window.addEventListener('keyup', key);

function steer(event) {
  if (stickId !== event.pointerId) return;
  const box = $('stick').getBoundingClientRect();
  const x = event.clientX - box.left - box.width / 2;
  const y = event.clientY - box.top - box.height / 2;
  const range = box.width * .32;
  const scale = range / Math.max(range, Math.hypot(x, y));
  $('thumb').style.transform = 'translate(' + (x * scale) + 'px,' + (y * scale) + 'px)';
  steering.x = Math.round(100 * x * scale / range);
  steering.y = Math.round(-100 * y * scale / range);
  if (!moveFrame) moveFrame = requestAnimationFrame(() => { moveFrame = 0; session?.send(); });
}
function release(id) {
  if (id === undefined) keys.clear();
  if (id === undefined || id === stickId) {
    stickId = undefined;
    steering.x = steering.y = 0;
    $('thumb').style.transform = '';
  }
  if (id === undefined || id === boostId) {
    boostId = undefined;
    $('boost').removeAttribute('data-down');
  }
  session?.send();
}
$('stick').onpointerdown = event => {
  if (stickId !== undefined) return;
  $('stick').setPointerCapture(event.pointerId);
  stickId = event.pointerId;
  steer(event);
};
$('stick').onpointermove = steer;
$('boost').onpointerdown = event => {
  if (boostId !== undefined) return;
  $('boost').setPointerCapture(event.pointerId);
  boostId = event.pointerId;
  $('boost').dataset.down = '';
  session?.send();
};
for (const el of [$('stick'), $('boost')]) {
  el.onlostpointercapture = el.onpointercancel = el.onpointerup = event => {
    if (event.pointerId === stickId || event.pointerId === boostId) release(event.pointerId);
  };
}
window.addEventListener('blur', () => release());
window.addEventListener('pagehide', () => session?.end('Flight disconnected'));
document.addEventListener('visibilitychange', () => {
  if (document.hidden) session?.end('Flight disconnected');
});
connect();
