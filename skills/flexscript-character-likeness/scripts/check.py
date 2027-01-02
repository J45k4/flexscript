#!/usr/bin/env python3
"""Measure a registered native render. Use only guide view 0, mode 0, in rest pose."""
import argparse
import json
from pathlib import Path

import cv2 as cv
import numpy as np

from fit import View, require


def ssim(x,y):
    # Local luminance structure. Average only after masking the background.
    def mean(a):
        return cv.GaussianBlur(a,(11,11),1.5)
    x,y = (cv.cvtColor(z,cv.COLOR_RGB2GRAY).astype(np.float32) for z in (x,y))
    a,b = mean(x),mean(y)
    cov = mean(x*y)-a*b
    var = mean(x*x)+mean(y*y)-a*a-b*b
    return ((2*a*b+6.5025)*(2*cov+58.5225))/((a*a+b*b+6.5025)*(var+58.5225))


def scores(guide, sheet, render, only=None):
    color = guide.get('background',[246,237,226])
    tol = guide.get('tolerance',28)
    orig = View(sheet,color,tol)
    result = View(render,color,tol)
    require(orig.rgb.shape==result.rgb.shape and guide['size']==[orig.w,orig.h],
            'render must be the same resolution as the original and the guide')
    actors = guide['actors']
    centers = sorted([a['x'] for a in actors]+[a['showBack'][0] for a in actors if a.get('showBack',[0])[0]])
    if only is not None:
        # Keep the original neighbors when cropping a single exported person.
        actors = [a for a in actors if a['name']==only]
        require(len(actors)==1, "--only needs one matching actor")
    require(actors, "the guide needs at least one actor")
    results = []
    for actor in actors:
        x = actor['x']
        i = centers.index(x)
        rows = [([r[1],r[0],r[0]] if p.get('axis')=='x' else r[:3])
                for p in actor['parts'] for r in p['rows']]
        x0 = max(0, int(min(r[1] for r in rows)-.04*orig.h), (centers[i-1]+x)//2 if i else 0)
        x1 = min(orig.w, int(max(r[2] for r in rows)+.04*orig.h),
                 (centers[i+1]+x)//2 if i+1<len(centers) else orig.w)
        top = min(r[0] for r in rows)
        # Exclude ground contact and soft shadows without trimming fingers or hair.
        y0 = max(0,int(top-.015*orig.h))
        y1 = int(actor['foot']-.035*(actor['foot']-top))
        rect = np.s_[y0:y1,x0:x1]
        a,b = orig.mask[rect],result.mask[rect]
        require(a.any() and b.any(), 'empty actor region, check registration')
        ma,mb = orig.rgb[rect],result.rgb[rect]
        interior = cv.erode((a&b).astype('uint8'),np.ones((5,5),'uint8'))>0
        diff = cv.absdiff(ma,mb).mean(axis=-1)
        sim = ssim(ma,mb)
        (left,ly),(right,ry),_,_,(_,chin) = actor['face']
        eyes = right-left
        iy,ix = np.mgrid[y0:y1,x0:x1]
        face = ((ix>left-.48*eyes)&(ix<right+.48*eyes)&
                (iy>min(ly,ry)-.5*eyes)&(iy<chin)&a)
        require(face.any() and interior.any(),'missing face or visible interior')
        item = {'actor':actor['name'],'silhouette_iou':float((a&b).sum()/(a|b).sum()),
                'interior_mae_255':float(diff[interior].mean()),'interior_ssim':float(sim[interior].mean()),
                'face_mae_255':float(diff[face].mean()),'face_ssim':float(sim[face].mean()),
                'face_pixels':int(face.sum())}
        results.append(item)
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ('sheet','guide','render'):
        parser.add_argument('--'+key,type=Path,required=True)
    parser.add_argument('--out',type=Path)
    parser.add_argument('--only',help='check a single actor in the original sheet coordinates')
    parser.add_argument('--min-iou',type=float,default=0)
    parser.add_argument('--max-face-mae',type=float,default=255)
    args = parser.parse_args()
    try:
        require(0<=args.min_iou<=1 and 0<=args.max_face_mae<=255, "invalid score threshold")
        results = scores(json.loads(args.guide.read_text()),args.sheet,args.render,args.only)
    except (ValueError, KeyError, OSError, IndexError, TypeError, cv.error) as err:
        parser.error(str(err))
    for r in results:
        print('{actor:16s} IoU {silhouette_iou:.3f}  interior MAE {interior_mae_255:.2f}  '
              'SSIM {interior_ssim:.3f}  face MAE {face_mae_255:.2f}  face SSIM {face_ssim:.3f}'.format(**r))
    if args.out:
        args.out.write_text(json.dumps(results,indent=2)+'\n')
    if any(r['silhouette_iou']<args.min_iou or r['face_mae_255']>args.max_face_mae for r in results):
        raise SystemExit('outside requested tolerance')


if __name__ == '__main__':
    main()
