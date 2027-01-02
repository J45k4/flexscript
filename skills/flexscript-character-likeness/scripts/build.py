#!/usr/bin/env python3
"""Build a native Flexscript turntable and, optionally, one offline Wasm page."""
import argparse
import base64
import gzip
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile

ASSETS = Path(__file__).resolve().parents[1] / 'assets'


def data_url(mime, data):
    return 'data:'+mime+';base64,'+base64.b64encode(data).decode('ascii')


def bridge(root, name='web.js'):
    engine = root/'libs/engine'
    text = (engine/name).read_text()
    for child in ('web-fps.js', 'webgl.js', 'webgpu.js', 'web-rays.js', 'passes.js', 'rays.wgsl'):
        marker = './'+child
        if marker in text:
            sub = (data_url('text/plain', (engine/child).read_bytes()) if child.endswith('wgsl')
                   else bridge(root, child))
            text = text.replace(marker, sub)
    return data_url('text/javascript',text.encode())


def page(root, cast, wasm, out, title, source):
    payload = cast.read_bytes()
    if payload[:8]!=b'FLCH\x01\0\0\0' or len(payload)<32:
        raise ValueError('invalid cast signature')
    size,n,w,h = struct.unpack_from('<4I',payload,8)
    if size != len(payload) or not 1<=n<=12:
        raise ValueError('invalid cast length')
    names, positions, extras = [], [], []
    pos = 32
    for _ in range(n):
        names.append(payload[pos+80:pos+112].split(b'\0')[0].decode('utf8'))
        x,_,back,foot = struct.unpack_from('<4I',payload,pos+48)
        positions.append(x)
        if foot:
            extras.append(back)
        pos += struct.unpack_from('<I',payload,pos)[0]
    columns = positions + extras
    bounds = [[max([(x+p)/2 for p in columns if p<x],default=0),
               min([(x+p)/2 for p in columns if p>x],default=w)] for x in positions]
    matte = '#%06x'%struct.unpack_from('<I',payload,28)[0]
    meta = json.dumps(dict(width=w,height=h,actors=names,title=title,bounds=bounds,
                           matte=matte)).replace('<','\\u003c')
    original = ''
    if source:
        import cv2 as cv
        mime = {'.png':'image/png','.webp':'image/webp','.jpg':'image/jpeg','.jpeg':'image/jpeg'}
        if source.suffix.lower() not in mime:
            raise ValueError('comparison image must be PNG, WebP or JPEG')
        image = cv.imread(str(source),cv.IMREAD_UNCHANGED)
        if image is None or image.shape[:2]!=(h,w):
            raise ValueError('comparison image must match the original sheet dimensions')
        original = data_url(mime[source.suffix.lower()],source.read_bytes())
    html = (ASSETS/'viewer.html').read_text()
    for key, value in [('@CONFIG@',meta),('@BRIDGE@',bridge(root)),('@ORIGINAL@',original),
                       ('@WASM@',data_url('application/wasm',wasm.read_bytes())),
                       ('@CAST@',data_url('application/gzip',gzip.compress(payload,compresslevel=6,mtime=0)))]:
        if key not in html:
            raise ValueError(f'viewer missing {key}')
        html = html.replace(key,value)
    out.write_text(html)
    print(f"{out} ({out.stat().st_size:,} bytes)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root',type=Path,default=Path.cwd(),help='Flexscript checkout')
    parser.add_argument('--compiler',default='flexscript')
    parser.add_argument('--out',type=Path,required=True)
    parser.add_argument('--web',type=Path,metavar='CAST',help='also build viewer.html with this .fcast')
    parser.add_argument('--title',help='character or cast name')
    parser.add_argument('--compare',type=Path,help='explicitly include a copy of the source for comparison')
    parser.add_argument('--bundle-only',action='store_true',help='reuse previously built module')
    args = parser.parse_args()
    if not args.web and (args.bundle_only or args.compare):
        parser.error('--compare and --bundle-only require --web CAST')
    root = args.root.resolve()
    out = args.out.resolve()
    out.mkdir(parents=True,exist_ok=True)
    rig = root/'libs/human/rig.flex'
    source = rig.read_text() if rig.is_file() else ''
    if not all('fn '+name+'(' in source for name in ('human_attach_rig','human_joint_local','human_arm_swing')):
        parser.error('need a Flexscript checkout with human_attach_rig, human_joint_local and human_arm_swing')
    wasm = out/'viewer.wasm'
    if args.bundle_only and (not wasm.is_file() or b'look_period' not in wasm.read_bytes()):
        parser.error('rebuild the motion viewer once without --bundle-only')
    if not args.bundle_only:
        for name in ('likeness.flex','stage.flex','web.flex'):
            if (ASSETS/name).exists():
                shutil.copyfile(ASSETS/name,out/name)
        native = (ASSETS/'native.flex').read_text()
        lib = Path(os.path.relpath(root/'scripts/lib/build.flex', out)).as_posix()
        (out/'native.flex').write_text(native.replace('@BUILD_LIB@',lib))
        def compile_source(libs,*args_list):
            env = dict(os.environ,FLEXSCRIPT_LIB=str(libs))
            subprocess.run([args.compiler,*map(str,args_list)],env=env,check=True)
        compile_source(root/'libs',out/'native.flex','-o',out/'render')
        if args.web:
            with tempfile.TemporaryDirectory(dir=out) as tmp:
                sdk = Path(tmp)/'libs'
                shutil.copytree(root/'libs',sdk)
                shutil.copytree(root/'platform/wasm/libs',sdk,dirs_exist_ok=True)
                compile_source(sdk,'--target','wasm32',out/'web.flex','-o',wasm)
    if args.web:
        subprocess.run([out/'render','--cast',args.web,'--validate'],check=True)
        try:
            page(root,args.web,wasm,out/'viewer.html',
                 args.title or args.web.stem.replace('-',' ').title(),args.compare)
        except (ValueError,OSError) as exc:
            parser.error(str(exc))


if __name__ == '__main__':
    main()
