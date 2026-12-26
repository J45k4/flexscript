"""Optional Chromium test for remote.py. Private CDP pipe, disposable profile."""
import json
import os
from pathlib import Path
import select
import signal
import sys
import time
from remote import GATES


class Browser:
    def __init__(self, exe, directory):
        receive, self.tx = os.pipe()
        self.rx, send = os.pipe()
        args = [exe, '--headless=new', '--mute-audio', '--disable-gpu', '--disable-extensions', '--no-proxy-server',
                '--no-first-run', '--disable-background-networking', '--disable-dev-shm-usage',
                '--remote-debugging-pipe', '--user-data-dir=' + str(directory / 'profile'), 'about:blank']
        # Chromium reads commands on descriptor 3 and writes replies to 4.
        self.pid = os.posix_spawnp(exe, args, os.environ, file_actions=[
            (os.POSIX_SPAWN_DUP2, receive, 3), (os.POSIX_SPAWN_DUP2, send, 4),
            (os.POSIX_SPAWN_OPEN, 2, str(directory / 'chromium.log'), os.O_WRONLY | os.O_CREAT, 0o600)])
        os.close(receive)
        os.close(send)
        self.sequence = 0
        self.buffer = b''
        self.session = None

    def attach(self):
        page = self.call('Target.createTarget', url='about:blank')['targetId']
        self.session = self.call('Target.attachToTarget', targetId=page, flatten=True)['sessionId']
        self.call('Page.enable')
        self.call('Runtime.enable')

    def close(self):
        os.close(self.tx)
        os.close(self.rx)
        for _ in range(100):
            if os.waitpid(self.pid, os.WNOHANG)[0]:
                return
            time.sleep(.02)
        os.kill(self.pid, signal.SIGTERM)
        os.waitpid(self.pid, 0)

    def call(self, method, **params):
        self.sequence += 1
        msg = dict(id=self.sequence, method=method, params=params)
        if self.session:
            msg['sessionId'] = self.session
        data = json.dumps(msg).encode() + b'\0'
        assert os.write(self.tx, data) == len(data)
        while True:
            while b'\0' not in self.buffer:
                assert select.select([self.rx], [], [], 10)[0], method
                chunk = os.read(self.rx, 65536)
                assert chunk, 'Chromium disconnected'
                self.buffer += chunk
            chunk, self.buffer = self.buffer.split(b'\0', 1)
            reply = json.loads(chunk)
            assert reply.get('method') != 'Runtime.exceptionThrown', reply.get('params')
            if reply.get('id') == self.sequence:
                assert 'error' not in reply, reply.get('error')
                return reply['result']

    def js(self, expression):
        result = self.call('Runtime.evaluate', expression=expression, returnByValue=True)
        assert 'exceptionDetails' not in result, result.get('exceptionDetails')
        return result['result'].get('value')

    def wait(self, condition, timeout=5):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if self.js(condition):
                return
            time.sleep(.02)
        state = self.js("['notice','link','speed','time','view'].map(id=>document.getElementById(id)?.textContent)")
        raise AssertionError((condition, state))

    def pixels(self):
        # Sample actual playback, independently of the HTML instruments.
        image = self.js("""(() => {
          const c = document.createElement('canvas');
          c.width = 64; c.height = 36;
          const ctx = c.getContext('2d');
          const src = document.querySelector('#screen video:not([hidden]), #screen canvas:not([hidden])');
          ctx.drawImage(src, 0, 0, 64, 36);
          return Array.from(ctx.getImageData(0, 0, 64, 36).data).filter((_,i) => i%4 === 1);
        })()""")
        assert max(image) - min(image) > 120
        return image

    def key(self, code, down=True):
        self.call('Input.dispatchKeyEvent', type='keyDown' if down else 'keyUp', code=code)

    def point(self, element, i, offset=0):
        x, y = self.js(f"""(() => {{
          const r = document.getElementById('{element}').getBoundingClientRect();
          return [r.left + r.width * {0.5+offset}, r.top + r.height/2];
        }})()""")
        assert 0 < x < 844 and 0 < y < 390
        return dict(x=x, y=y, id=i)

    def touch(self, *points):
        self.call('Input.dispatchTouchEvent', type='touchStart' if points else 'touchEnd', touchPoints=points)


def fly_course(b):
    # Observe the same binary telemetry a browser receives. All input goes
    # through actual keyboard events, including the final release.
    b.js("""session.socket.addEventListener('message', e => {
        window.flightInfo = Array.from(new Int32Array(e.data, 0, 12));
    })""")
    b.key('Space')
    pressed = set()
    seen = set()
    deadline = time.monotonic() + 30
    b.wait("window.flightInfo?.[6] > 3550")
    while time.monotonic() < deadline:
        m = b.js('window.flightInfo')
        seen.add(m[7])
        if m[8] >= 2:
            break
        x, y = GATES[m[7]]
        dx, dy = x - m[3], y - m[4]
        commands = {'KeyA': -dx, 'KeyD': dx, 'KeyW': dy, 'KeyS': -dy}
        wanted = {k for k, distance in commands.items() if distance > 180}
        for key in pressed - wanted:
            b.key(key, False)
        for key in wanted - pressed:
            b.key(key)
        pressed = wanted
        time.sleep(.015)
    for key in pressed | {'Space'}:
        b.key(key, False)
    assert m[8] == 3 and seen == set(range(9)), m
    b.wait("document.getElementById('message').textContent === 'Course clear' && "
           "document.getElementById('score').textContent === '8 / 8'")
    print(f'Chromium keyboard cleared eight gates in {m[2]} simulation ticks.')


def trial(b, url, mobile, sound, course):
    b.call('Emulation.setDeviceMetricsOverride', width=844 if mobile else 1280,
           height=390 if mobile else 800, deviceScaleFactor=1, mobile=mobile)
    if mobile:
        # Simulate the insecure LAN context where WebCodecs is unavailable.
        b.call('Emulation.setTouchEmulationEnabled', enabled=True, maxTouchPoints=5)
        b.call('Page.addScriptToEvaluateOnNewDocument',
               source='Object.defineProperty(window,"VideoDecoder",{value:undefined})')
        # A phone can open the bare host and paste the key separately.
        address, token = url.split('#')
        b.call('Page.navigate', url=address)
        b.wait("document.querySelector('#key:enabled') && document.readyState === 'complete'")
        b.js("document.getElementById('key').focus()")
        b.call('Input.insertText', text=token)
        b.js("document.getElementById('join').click()")
    else:
        b.call('Page.navigate', url=url)
    b.wait("Number(document.querySelector('#screen')?.dataset.frame) > 8")
    assert b.js("location.hash === '' && !document.getElementById('hud').hidden")
    element = 'media' if mobile or sound else 'surface'
    assert b.js(f"!document.getElementById('{element}').hidden")
    assert b.js("document.getElementById('sound').hidden") != sound
    if sound:
        assert b.js("document.getElementById('media').muted")
        if mobile:
            b.touch(b.point('sound', 1))
            b.touch()
        else:
            b.key('KeyM')
            b.key('KeyM', False)
        b.wait("!document.getElementById('media').muted && "
               "document.getElementById('sound').getAttribute('aria-pressed') === 'true'")
    chase = b.pixels()
    if mobile:
        b.touch(b.point('camera', 1))
        b.touch()
    else:
        b.key('KeyV')
        b.key('KeyV', False)
    b.wait("document.getElementById('view').textContent === 'Wing'")
    wing = b.pixels()
    assert sum(abs(a-c) for a, c in zip(wing, chase)) > len(wing)*18
    if mobile:
        b.touch(b.point('stick', 1, -.28), b.point('boost', 2))
    else:
        b.key('KeyA')
        b.key('Space')
    b.wait("Number(document.getElementById('speed').textContent) > 4.3")
    assert b.js("document.getElementById('time').textContent !== '00:00.00'")
    if mobile:
        assert b.js("document.getElementById('thumb').style.transform.startsWith('translate(-')")
        b.touch()
        assert b.js("!document.getElementById('boost').hasAttribute('data-down')")
        assert b.js("document.getElementById('thumb').style.transform === ''")
        b.touch(b.point('retry', 1))
        b.touch()
    else:
        b.key('KeyA', False)
        b.key('Space', False)
        b.key('KeyV')
        b.key('KeyV', False)
        b.wait("document.getElementById('view').textContent === 'Orbit'")
        b.key('KeyV')
        b.key('KeyV', False)
        b.wait("document.getElementById('view').textContent === 'Chase' && !document.getElementById('aim').hasAttribute('hidden')")
        b.key('KeyR')
        b.key('KeyR', False)
    b.wait("document.getElementById('speed').textContent === '3.55'")
    if course and not mobile:
        fly_course(b)
    if sound:
        # A player can display occasional pictures while endlessly seeking
        # without ever getting enough AAC data to clock its output device.
        b.wait("(() => {const v = document.getElementById('media'); return "
               "v.webkitAudioDecodedByteCount > 0 && !v.seeking && !v.paused && v.readyState >= 3;})()")
        b.js("window.mediaStart = document.getElementById('media').currentTime; "
             "window.ran = 0; document.getElementById('media').addEventListener('timeupdate', e => {"
             "const v=e.target; if (!v.seeking && v.readyState>=3) window.ran=v.currentTime-window.mediaStart;})")
        b.wait("window.ran > .8", timeout=4)
    if mobile:
        # A starved media clock can run ahead of every picture in flight.
        # Require recovery without issuing unearned frame acknowledgments.
        before = int(b.js("document.getElementById('screen').dataset.frame"))
        b.js("(() => {const v = document.getElementById('media'); v.currentTime = v.buffered.end(0) + .5;})()")
        b.wait(f"Number(document.getElementById('screen').dataset.frame) > {before + 8}")
        # Trimming runs on the media clock. A CPU encoder sharing a busy
        # host can need considerably longer than four wall-clock seconds.
        b.wait("(() => {const r = document.getElementById('media').buffered; return r.length && r.start(0) > 0;})()", timeout=35)
        b.call('Emulation.setDeviceMetricsOverride', width=390, height=844, deviceScaleFactor=1, mobile=True)
        b.wait("document.documentElement.scrollWidth <= 390 && document.documentElement.scrollHeight <= 844")
        b.call('Emulation.setDeviceMetricsOverride', width=320, height=640, deviceScaleFactor=1, mobile=True)
        b.wait("document.documentElement.scrollWidth <= 320 && document.documentElement.scrollHeight <= 640")
    frame = int(b.js("document.getElementById('screen').dataset.frame"))
    b.wait(f"Number(document.getElementById('screen').dataset.frame) > {frame + 8}")
    b.js("document.getElementById('leave').click()")
    b.wait("!document.getElementById('pair').hidden && document.getElementById('hud').hidden")
    if mobile:
        b.js("document.getElementById('join').click()")
        b.wait("document.getElementById('pair').hidden && document.getElementById('time').textContent === '00:00.00'")
        assert b.js("document.getElementById('view').textContent === 'Chase'")
        b.wait("document.getElementById('media').currentTime > .1")
        assert b.js("document.getElementById('media').muted")
    b.call('Page.navigate', url='about:blank')
    b.wait("location.href === 'about:blank'")
    player = 'MediaSource + AAC' if sound else 'MediaSource' if mobile else 'WebCodecs'
    print(f'Chromium {player} ' + ('multi-touch, trim and rotation' if mobile else 'keyboard') + ' passed.')


if __name__ == '__main__':
    pair = sys.stdin.read()
    browser = Browser(sys.argv[1], Path(sys.argv[2]))
    try:
        browser.attach()
        for mobile in (False, True):
            trial(browser, pair, mobile, '--sound' in sys.argv, '--course' in sys.argv)
    finally:
        browser.close()
