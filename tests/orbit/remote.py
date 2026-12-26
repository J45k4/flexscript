"""Loopback flight, native fMP4 decode and optional headless browser checks.

FLEXSCRIPT=build/orbit/flexscript python3 tests/orbit/remote.py build/orbit
Append --course for a full eight-gate trial or --browser chromium for both
browser playback paths. The server requires real Orbit hardware.
"""
import argparse
import base64
import hashlib
import http.client
import os
from pathlib import Path
import re
import select
import socket
import struct
import subprocess
import sys
import tempfile
import time
from typing import NamedTuple

ROOT = Path(__file__).resolve().parents[2]
WIDTH, HEIGHT = 640, 360
CONTROL = struct.Struct('<IIbbBB')
INFO = struct.Struct('<12i')
GATES = [(-1170, 860), (0, 0), (1720, -1010), (-170, -2070),
         (-2020, -290), (-660, 1420), (1370, 320), (0, -1350)]


class Picture(NamedTuple):
    frame: int
    seq: int
    tick: int
    x: int
    y: int
    z: int
    speed: int
    gates: int
    state: int
    rig: int
    aim_x: int
    aim_y: int


class Client:
    """Deliberately small independent RFC 6455 peer. No Python packages."""
    def __init__(self, server, *, status=101, origin=None, host=None, key=None, extra='', split=False):
        deadline = time.monotonic() + 5
        nonce = base64.b64encode(os.urandom(16)).decode()
        token = server.key if key is None else key
        request = ('GET /play HTTP/1.1\r\n'
                   f'Host: {host or server.host}\r\n'
                   'Upgrade: websocket\r\nConnection: Upgrade\r\n'
                   'Sec-WebSocket-Version: 13\r\n'
                   f'Sec-WebSocket-Key: {nonce}\r\n')
        if origin != '':
            request += f'Origin: {origin or server.origin}\r\n'
        if token:
            request += f'Sec-WebSocket-Protocol: flex-play-v1, pair.{token}\r\n'
        wire = (request + extra + '\r\n').encode()
        while True:
            self.sock = socket.create_connection(server.address, timeout=6)
            self.io = self.sock.makefile('rb')
            if split:
                self.sock.sendall(wire[:-1])
                time.sleep(.015)
                self.sock.sendall(wire[-1:])
            else:
                self.sock.sendall(wire)
            result = int(self.io.readline().split()[1])
            headers = http.client.parse_headers(self.io)
            if status != 101 or result != 409 or time.monotonic() >= deadline:
                break
            self.close()
            time.sleep(.03)  # previous session still finishing its current frame
        assert result == status, (result, status)
        if result == 101:
            digest = hashlib.sha1((nonce + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').encode()).digest()
            assert headers['Sec-WebSocket-Accept'] == base64.b64encode(digest).decode()
            assert headers['Sec-WebSocket-Protocol'] == 'flex-play-v1'
        self.seq = self.frame = 0
        self.rate, self.sound = server.rate, server.sound
        self.stream = bytearray()

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()

    def close(self):
        self.io.close()
        self.sock.close()

    def send(self, data, op=2):
        assert len(data) <= 125
        mask = os.urandom(4)
        masked = bytes(c ^ mask[i % 4] for i, c in enumerate(data))
        self.sock.sendall(bytes([128 | op, 128 | len(data)]) + mask + masked)

    def recv(self):
        first = self.io.read(2)
        if not first:
            return 0, b''
        op, n = first
        assert op in (130, 136, 138) and n < 128, (op, n)
        if n == 126:
            n, = struct.unpack('>H', self.io.read(2))
        elif n == 127:
            n, = struct.unpack('>Q', self.io.read(8))
        assert n <= 8 * 1024 * 1024
        data = self.io.read(n)
        assert len(data) == n
        return op & 15, data

    def next(self, save=True):
        op, data = self.recv()
        assert op == 2, op
        meta = Picture(*INFO.unpack_from(data))
        segment = data[INFO.size:]
        assert meta.frame == self.frame, meta
        if not self.frame:
            audio = (48000, 2, (self.rate+2)//3+2) if self.sound else (0, 0, 0)
            assert tuple(meta) == (0, self.rate, WIDTH, HEIGHT, *audio) + (0,) * 5
            self.window = audio[2] or 6
            assert segment[4:8] == b'ftyp' and b'avcC' in segment
            assert (b'mp4a' in segment) == self.sound
        else:
            moof, = struct.unpack_from('>I', segment)
            assert segment[4:8] == b'moof' and segment[moof+4:moof+8] == b'mdat'
            assert struct.unpack_from('>I', segment, 20)[0] == meta.frame
            assert meta.seq <= self.seq and 0 <= meta.gates <= 8
        if save:
            self.stream.extend(segment)
        self.frame += 1
        return meta

    def control(self, x=0, y=0, boost=0, actions=0):
        self.seq += 1
        self.send(CONTROL.pack(self.seq, self.frame-1, x, y, boost, actions))
        return self.seq

    def until_applied(self, **control):
        seq = self.control(**control)
        for _ in range(self.window + 1):
            meta = self.next()
            if meta.seq == seq:
                return meta
        raise AssertionError('input was not applied within the display window')

    def expect_close(self, code):
        for _ in range(7):
            op, data = self.recv()
            if op != 2:
                assert op == 8 and data == struct.pack('>H', code), (op, data[:20])
                return
        raise AssertionError('connection still active')


class Server:
    def __init__(self, directory, encoder, sound, fps):
        self.sound = sound
        self.rate = fps or (30 if encoder == 'cpu' else 60)
        command = [directory / 'remote', '--kernels', directory, '--port', '0',
                   '--width', str(WIDTH), '--height', str(HEIGHT), '--fps', str(self.rate),
                   '--quality', '0', '--encoder', encoder]
        if encoder == 'cpu':
            command += ['--threads', '2', '--bitrate', '3000000']
        if sound:
            command.append('--sound')
        for invalid in ('0.0.0.0', '::', '127.0.0.1', 'localhost', '8.8.8.8', '10.0.0.256', '010.0.0.1'):
            r = subprocess.run(command + ['--lan', invalid], capture_output=True, timeout=5)
            assert r.returncode and b'private IPv4' in r.stderr
        self.process = subprocess.Popen(command, cwd='/', stdout=subprocess.PIPE, text=True)
        try:
            assert select.select([self.process.stdout], [], [], 30)[0], 'startup timeout'
            line = self.process.stdout.readline().strip()
            pair = re.fullmatch(r'Pair at http://127\.0\.0\.1:(\d+)/#([a-f0-9]{32})', line)
            assert pair, 'missing local pairing link'
            self.host = '127.0.0.1:' + pair[1]
            self.origin = 'http://' + self.host
            self.address = ('127.0.0.1', int(pair[1]))
            self.key = pair[2]
        except BaseException:
            self.close()
            raise

    def close(self):
        self.process.terminate()
        self.process.wait(timeout=10)
        self.process.stdout.close()

    def get(self, path, status=200):
        conn = http.client.HTTPConnection(*self.address, timeout=3)
        try:
            conn.request('GET', path)
            r = conn.getresponse()
            assert r.status == status
            data = r.read()
            assert self.key.encode() not in data
            if status == 200:
                assert r.getheader('Cache-Control') == 'no-store'
                assert "frame-ancestors 'none'" in r.getheader('Content-Security-Policy')
            return data
        finally:
            conn.close()


def authorization(server):
    assert b'/remote.js' in server.get('/')
    assert b'MediaSource' in server.get('/remote.js')
    assert b'#screen' in server.get('/remote.css')
    for path in ('/../README.md', '/%2e%2e/README.md', '/remote.js?file=README.md', '/play?token=bogus'):
        server.get(path, 404)
    for option in (dict(key=''), dict(key='0' * 32), dict(origin=''), dict(origin='null'),
                   dict(origin='http://elsewhere.invalid'), dict(host='elsewhere.invalid'),
                   dict(extra=f'Origin: {server.origin}\r\n'), dict(extra=f'Host: {server.host}\r\n'),
                   dict(extra='Sec-WebSocket-Protocol: extra\r\n')):
        Client(server, status=403, **option).close()
    Client(server, status=400, extra='Transfer-Encoding: chunked\r\n').close()
    Client(server, status=400, extra='Content-Length: 1\r\n').close()
    # A slow partial request must not reserve the game. A second valid
    # upgrade must not take over a paired player's video or controls.
    with socket.create_connection(server.address) as slow, Client(server, split=True) as c:
        slow.sendall(b'GET / HTTP/1.1\r\n')
        c.next()
        Client(server, status=409).close()
        assert c.next().state == 0
        c.send(b'test', op=9)
        while True:
            op, data = c.recv()
            if op != 2:
                assert (op, data) == (10, b'test')
                break
        c.send(struct.pack('>H', 1000), op=8)
        c.expect_close(1000)
    for data in (b'', bytes(11), CONTROL.pack(2, 0, 0, 0, 0, 0), CONTROL.pack(1, 100, 0, 0, 0, 0),
                 CONTROL.pack(1, 0, -101, 0, 0, 0), CONTROL.pack(1, 0, 0, 101, 0, 0),
                 CONTROL.pack(1, 0, 0, 0, 2, 0), CONTROL.pack(1, 0, 0, 0, 0, 4)):
        with Client(server) as c:
            c.next()
            c.send(data)
            c.expect_close(1008)
    print('Pairing, origin, single-player admission, control bounds and socket cleanup passed.')


def interactive(server, decoder):
    with Client(server) as c:
        c.next()
        start = c.next()
        assert start == Picture(1, 0, 0, 0, 0, 11600, 3550, 0, 0, 0, -1, -1)
        wing = c.until_applied(actions=2)
        orbit = c.until_applied(actions=2)
        chase = c.until_applied(actions=2)
        assert [m.rig for m in (wing, orbit, chase)] == [1, 2, 0]
        assert all(m.tick == 0 and not m.state for m in (wing, orbit, chase))
        # Every held input has the same value. Check the actual 120 Hz
        # trajectory at the returned tick, independent of display timing.
        cmd = dict(x=-100, y=75, boost=1)
        m = c.until_applied(**cmd, actions=1)
        assert m.tick == 0 and m.state == 1
        while m.tick < 25:
            c.control(**cmd)
            m = c.next()
        x = y = vx = vy = 0
        z, speed = 11600*120, 3550
        for _ in range(m.tick):
            vx += int((-3270 - vx) / 14)
            vy += int((2452 - vy) / 14)
            speed += (6080 - speed) // 36
            x, y, z = x + vx, y + vy, z - speed
        assert (m.x, m.y, m.z, m.speed) == (int(x / 120), int(y / 120), z // 120, speed), m
        assert 0 < m.aim_x < WIDTH and 0 < m.aim_y < HEIGHT
        retry = c.until_applied(actions=1)
        assert (retry.tick, retry.x, retry.y, retry.z, retry.speed) == (0, 0, 0, 11600, 3550)
        c.control(x=100, boost=1)  # drop TCP abruptly while steering
        movie = c.stream
    with Client(server) as c:
        c.next()
        assert c.next() == start
    yuv = subprocess.run([decoder, str(WIDTH), str(HEIGHT), str(server.rate), '48000' if server.sound else '0'],
                         input=movie, stdout=subprocess.PIPE,
                         timeout=30, check=True).stdout
    pixels = WIDTH * HEIGHT
    assert len(yuv) == retry.frame * pixels * 3 // 2

    def plane(meta):
        offset = (meta.frame - 1) * pixels * 3 // 2
        return yuv[offset:offset+pixels:7]

    def difference(meta):
        luma = plane(start)
        return sum(abs(a-b) for a, b in zip(luma, plane(meta))) / len(luma)

    assert max(plane(start)) - min(plane(start)) > 120
    assert difference(wing) > 18 and difference(chase) < 8
    assert difference(m) > 10 and difference(retry) < 8
    print(f'{retry.frame} native H.264 frames decoded. Camera, steering, boost and restart matched telemetry.')
    if server.sound:
        print(f'Native stereo AAC decoded and synchronized to {server.rate} fps.')


def stalled(server):
    with Client(server) as c:
        c.next()
        for _ in range(c.window):
            c.next()
        assert not select.select([c.sock], [], [], .25)[0], 'unbounded sender'
        assert c.until_applied(actions=2).rig == 1
        for _ in range(c.window - 1):
            c.next()
        # No more display credit, even when valid controls keep arriving.
        for _ in range(3):
            c.seq += 1
            c.send(CONTROL.pack(c.seq, c.window, 0, 0, 0, 0))
            assert not select.select([c.sock], [], [], .2)[0]
        assert c.recv() == (0, b'')
    with Client(server) as c:
        c.next()
        assert c.next().rig == 0
    print(f'{c.window}-picture limit, credit recovery and stalled-client eviction passed.')


def course(server):
    with Client(server) as c:
        c.next()
        seen = set()
        for _ in range(2000):
            m = c.next(save=False)
            seen.add(m.gates)
            if m.state >= 2:
                break
            x, y = GATES[m.gates]
            c.control(*(max(-100, min(100, round(v*400/3270))) for v in (x-m.x, y-m.y)), boost=1)
        assert m.state == 3 and seen == set(range(9)), m
        print(f'Eight gates cleared in {m.tick} simulation ticks from received telemetry.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', nargs='?', default='build/orbit', type=Path)
    parser.add_argument('--encoder', choices=['rdna', 'cpu', 'vcn'], default='rdna')
    parser.add_argument('--browser', metavar='CHROMIUM')
    parser.add_argument('--course', action='store_true')
    parser.add_argument('--sound', action='store_true')
    parser.add_argument('--fps', type=int, choices=range(15, 61), metavar='15..60')
    args = parser.parse_args()
    compiler = os.environ.get('FLEXSCRIPT') or str(ROOT / 'build/orbit/flexscript')
    with tempfile.TemporaryDirectory(prefix='orbit-remote-') as tmp:
        decoder = Path(tmp) / 'remote-decode'
        subprocess.run([compiler, ROOT / 'tests/orbit/remote-decode.flex', '-o', decoder], check=True)
        server = Server(args.directory.resolve(), args.encoder, args.sound, args.fps)
        try:
            authorization(server)
            interactive(server, decoder)
            stalled(server)
            if args.course:
                course(server)
            if args.browser:
                options = [opt for opt in ('--sound', '--course') if getattr(args, opt[2:])]
                subprocess.run([sys.executable, '-B', ROOT / 'tests/orbit/remote-browser.py', args.browser, tmp, *options],
                               input=server.origin + '/#' + server.key, text=True, check=True, timeout=100)
            assert server.process.poll() is None
        finally:
            server.close()


if __name__ == '__main__':
    main()
