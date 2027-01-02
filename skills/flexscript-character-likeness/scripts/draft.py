#!/usr/bin/env python3
"""Measure a neutral, arms-down lineup and write an editable first-pass fitting guide."""
import argparse
from pathlib import Path

import cv2 as cv
import numpy as np

from fit import View, require, guide_text


def detect(view):
    # A slightly stricter matte drops soft ground shadows joining two people.
    mask = cv.morphologyEx(view.mask.astype('uint8'), cv.MORPH_OPEN, np.ones((3,3),'uint8'))
    _,_,boxes,_ = cv.connectedComponentsWithStats(mask)
    return sorted([(int(x),int(y),int(x+w),int(y+h)) for x,y,w,h,area in boxes[1:]
                   if h>.43*view.h and .14*h<w<.85*h and area>h*h*.044])


def draft_actor(view, name, box, unit):
    x0,y0,x1,y1 = box
    height = y1-y0
    require(0<=x0<x1<=view.w and 0<=y0<y1<=view.h and height>=210 and x1-x0>=50,
            f"invalid bounds for {name}, need at least 50×210 pixels")
    h = height/1000
    def y(t):
        return min(y1,y0+round(t*h))
    def runs(t):
        row = view.mask[min(y1-1,y(t)),x0:x1]
        edges = np.flatnonzero(np.diff(np.r_[False,row,False]))+x0
        return [(int(a),int(b)) for a,b in edges.reshape(-1,2) if b-a>4*h]
    def extent(t):
        spans = runs(t)
        if not spans:
            return (x0+x1)/2-12*h,(x0+x1)/2+12*h
        return spans[0][0],spans[-1][1]
    center = int(np.median([np.mean(extent(i)) for i in range(188,539,16)]))
    head = int(np.median([np.mean(extent(i)) for i in range(26,107,9)]))
    half = np.median([np.ptp(extent(i)) for i in range(31,94,6)])*.5
    half = float(np.clip(half,34*h,63*h))
    # Find the transition under the jaw. Hats and topknots add height above
    # the eyes, so a fixed fraction from the scalp drifts on those subjects.
    def central(t):
        return next(((a,b) for a,b in runs(t) if a<head<b),extent(t))
    chin = next((t for t in range(98,146) if
                 max(np.ptp(central(t+i)) for i in [0,2,4])<1.46*half),120)
    chin = min(149,max(108,chin+7))
    parts = []
    def add(label,bone,rows,material='cloth',bends=(),sample=None,**kwargs):
        out = {}
        for t,l,r,cz,rz in rows:
            l,r = max(x0,round(l)),min(x1,round(r))
            l = min(l,x1-2)
            out[y(t)] = [y(t),l,max(l+2,r),round(cz*h,2),round(rz*h,2)]
        if sample is None:
            sample = list(out.values())[len(out)//2]
            sample = [(sample[1]+sample[2])//2,sample[0]]
        size = max(3,round(16*h))
        swatch = [int(np.clip(sample[0]-size//2,x0,x1-size)),
                  int(np.clip(sample[1]-size//2,y0,y1-size)),size,size]
        item = dict(name=label,bone=bone,rows=list(out.values()),material=material,
                    swatch=swatch,snap=min(8,max(1,round(6*h))),**kwargs)
        if bends:
            item['blend'] = [[child,y(a),y(b)] for child,a,b in bends]
        parts.append(item)

    def head_row(t,cz,depth):
        a,b = extent(t)
        return t,max(head-half*1.08,a),min(head+half*1.08,b),cz,depth
    add('Head',3,[head_row(t,z,r) for t,z,r in
        [(1,-5,9),(12,-4,36),(29,-3,47),(chin-65,0,52),(chin-43,3,50),(chin-26,9,43)]]+
        [(chin-11,head-.7*half,head+.7*half,21,32),(chin,head-.32*half,head+.32*half,29,19),
         (chin+3,head-3*h,head+3*h,37,8)],'skin',face=True,power=.8,sample=[head,y(16)])
    add('Scalp',3,[head_row(t,z,r) for t,z,r in
        [(0,-9,6),(12,-10,32),(25,-15,39),(48,-18,36),(74,-22,27),(chin-13,-20,17),(chin,-17,9)]],
        'hair',sample=[head,y(15)],step=2)
    add('Neck',2,[(t,head-w*h,head+w*h,z,r) for t,w,z,r in
        [(chin-28,25,0,24),(chin+2,29,1,35),(chin+27,33,3,38),(190,43,2,43)]],
        'skin',[(3,chin-18,chin+26)],reverse=True)
    widths = [(171,12),(188,28),(209,49),(245,54),(290,67),(322,64),(354,62),
              (379,55),(405,49),(438,43),(472,35),(496,31),(515,36),(545,38),(566,25)]
    def arm_width(t):
        return np.interp(t,*zip(*widths))*h
    def torso(t):
        a,b = extent(t)
        mid = next(((l,r) for l,r in runs(t) if l<center<r), (a,b))
        if t<170:
            l,r = central(t)
            limit = (34+max(0,t-chin-8)*1.5)*h
            return max(l,head-limit),min(r,head+limit)
        inset = arm_width(t)*.77
        return (max(center-143*h,mid[0] if mid[0]>a+12*h else a+inset),
                min(center+143*h,mid[1] if mid[1]<b-12*h else b-inset))
    add('Top',2,[(t,*torso(t),-2,z) for t,z in
        [(138,32),(150,40),(160,46),(170,53),(180,59),(196,66),(220,68),(257,72),
         (290,74),(321,72),(340,70),(356,68),(370,66),(389,65),(405,64),(422,63),
         (438,63),(449,62),(462,60),(478,52)]],
        sample=[center-45*h,y(320)],power=.77)
    def pelvis(t):
        a,b = torso(t)
        return max(center-119*h,a),min(center+119*h,b)
    add('Seat',1,[(t,*pelvis(t),-3,d) for t,d in [(431,51),(461,57),(507,61),(543,55)]]+
        [(564,center-67*h,center+67*h,-1,48),(581,center-14*h,center+14*h,0,18)],
        sample=[center+38*h,y(510)],power=.71)
    for sign,arm,hip in [(-1,5,8),(1,11,14)]:
        side = 'Right' if sign<0 else 'Left'
        def arm_span(t,width):
            a,b = extent(t)
            seq = runs(t)
            if seq:
                l,r = seq[0 if sign<0 else -1]
                if (r-l)<width*1.18*h and (r-l)>width*.52*h:
                    return l,r
            return (a,a+h*width) if sign<0 else (b-h*width,b)
        sleeve = [(t,*arm_span(t,width),z,r) for t,width,z,r in
                  [(170,14,0,9),(180,26,0,15),(194,37,0,24),(209,49,0,27),(245,54,0,33),(290,67,0,37),
                   (322,64,-2,36),(354,62,-4,34),(379,57,-4,32),(405,52,-1,29),
                   (438,44,5,24),(472,37,10,20),(496,31,16,16),(508,29,19,15)]]
        add(side+' arm',arm,sleeve,bends=[(arm+1,308,372),(arm+2,468,503)])
        palm = []
        prev = None
        for t in range(485,596,5):
            l,r = arm_span(t,arm_width(t)/h)
            pos = l if sign<0 else r
            if t>521 and prev is not None and sign*(pos-prev)<-13*h:
                break
            prev = pos
            palm.append((t,l,r,23,min(18,max(4,(r-l)*.48/h))))
        if len(palm)>1:
            t,l,r,_,_ = palm[-1]
            palm.append((t+4,(l+r)/2-2*h,(l+r)/2+2*h,19,3))
        add(side+' hand',arm+2,palm,'skin',step=2)
        def leg_span(t):
            a,b = extent(t)
            cut = [(l,r) for l,r in runs(t) if (l+r-2*center)*sign>40*h and 23*h<r-l<151*h]
            if t>=562 and cut:
                return max(cut,key=lambda pair: pair[1]-pair[0])
            outer = next(((l,r) for l,r in runs(t) if l<center-26*h and r>center+26*h),(a,b))
            reach = np.interp(t,[440,556,590,700,844,926,1000],[106,123,129,130,135,133,141])*h
            edge = max(outer[0],center-reach) if sign<0 else min(outer[1],center+reach)
            inner = center+sign*np.interp(t,[440,520,570,684,820,910,1000],[21,-5,-3,25,40,55,50])*h
            return min(edge,inner),max(edge,inner)
        legs = [(t,*leg_span(t),z,r) for t,z,r in
                [(449,-1,27),(478,-1,44),(516,-2,53),(549,-2,54),(572,0,54),(603,0,53),
                 (639,0,51),(678,2,48),(704,3,45),(732,2,44),(755,1,43),(782,-1,42),
                 (805,-3,41),(839,-5,40),(860,-5,38),(884,-7,38),(902,-8,35),(917,-8,27)]]
        add(side+' leg',1,legs,bends=[(hip,462,538),(hip+1,665,739),(hip+2,875,917)])
        boot = [(t,*leg_span(t),z,r) for t,z,r in
                [(890,-7,24),(911,-5,32),(931,-4,36),(949,0,42)]]
        # Hold the last reliable width through the line of floor shadows.
        a,b = leg_span(965)
        if b-a>116*h:
            a,b = leg_span(949)
        for t,z,r in [(965,14,61),(978,27,73),(994,29,71),(1000,29,66)]:
            l,k = a,b
            # A contact shadow may connect the feet. Stop extrapolating
            # once that happens instead of building geometry out of it.
            if t>965:
                drift = sign*(9 if t<1000 else 8)*h
                l,k = min(a,a+drift),max(b,b+drift)
            if t==1000:
                l,k = l+h*4,k-h*4
            boot.append((t,l,k,z,r))
        add(side+' footwear',hip+2,boot,'rubber',step=2.7,power=.68)
    eyes = round(.33*half)
    face = [[head-eyes,y(chin-61)],[head+eyes,y(chin-61)],[head,y(chin-43)],
            [head,y(chin-26)],[head,y(chin)]]
    body_width = np.ptp(extent(244))-65*h
    frame = [int(np.clip(round(height*unit/1000),1450,2100)),
             int(np.clip(round(body_width*unit/1000),300,520)),326,509,972,285,209,275]
    return dict(name=name,x=center,foot=y1,frame=frame,portrait=[head,y(66),round(143*h)],
                face=face,swatch=parts[1]['swatch'],parts=parts)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sheet',type=Path,required=True)
    parser.add_argument('--out',type=Path,required=True)
    parser.add_argument('--box',action='append',metavar='X0,Y0,X1,Y1',
                        help='one rectangle per subject, scalp to soles')
    parser.add_argument('--names',help='comma-separated in sheet order, use - to skip a view')
    parser.add_argument('--background',help='matte R,G,B, defaults to border median')
    parser.add_argument('--height-mm',type=int,default=1750,help='height of tallest selected subject')
    args = parser.parse_args()
    try:
        rgb = cv.imread(str(args.sheet),cv.IMREAD_UNCHANGED)
        require(rgb is not None and rgb.ndim==3 and rgb.shape[2] in (3,4),
                'cannot read RGB or RGBA input image')
        border = np.vstack((rgb[:5],rgb[-5:]))[:,:,::-1]
        if args.background:
            color = [int(x) for x in args.background.split(',')]
        elif rgb.shape[2]==4 and rgb[:,:,3].min()<128:
            # Transparent pixels often store black RGB. A dark matte would
            # swallow shoes and hair when checking the opaque render.
            color = [246,237,226]
        else:
            color = np.median(border[:,:,-3:].reshape(-1,3),axis=0).astype(int).tolist()
        require(len(color)==3 and all(0<=v<=255 for v in color),'expected R,G,B matte')
        view = View(args.sheet,color,28)
        boxes = ([tuple(map(int,b.split(','))) for b in args.box] if args.box else
                 detect(View(args.sheet,color,62)))
        require(boxes,'no upright subjects found, use --box')
        names = args.names.split(',') if args.names else [f'Person {i+1}' for i in range(len(boxes))]
        require(len(names)==len(boxes),f'found {len(boxes)} bounds {boxes}, give one name per box')
        selected = [(name.strip(),b) for name,b in zip(names,boxes) if name.strip()!='-']
        require(1<=len(selected)<=12,'select between 1 and 12 people')
        require(len({n for n,_ in selected})==len(selected) and all(0<len(n.encode())<32 for n,_ in selected),
                'choose unique nonempty names of at most 31 UTF-8 bytes')
        require(all(len(b)==4 and b[3]>b[1] for _,b in selected), 'use --box X0,Y0,X1,Y1')
        require(1450<=args.height_mm<=2100,'--height-mm must be 1450..2100')
        unit = round(1000*args.height_mm/max(b[3]-b[1] for _,b in selected))
        guide = dict(size=[view.w,view.h],background=color,tolerance=28,microns=unit,
                     actors=[draft_actor(view,name,b,unit) for name,b in selected])
        args.out.parent.mkdir(parents=True,exist_ok=True)
        args.out.write_text(guide_text(guide)+'\n')
        for person,box in zip(guide['actors'],[b for _,b in selected]):
            print(person['name'],box,'estimated face',person['face'])
        print('Draft only. Inspect eye positions, body boundaries, overlaps and hidden materials before delivery.')
    except (ValueError,TypeError,IndexError,OSError,cv.error) as exc:
        parser.error(str(exc))


if __name__ == '__main__':
    main()
