#!/usr/bin/env python3
"""Fit textured, closed garment and body surfaces to calibrated character views."""
import argparse
import json
import math
import struct
from collections import defaultdict
from pathlib import Path

import cv2 as cv
import numpy as np


def require(test, message):
    if not test:
        raise ValueError(message)


def guide_text(value, level=0):
    """Keep the rows for one part together for pixel-level hand corrections."""
    pad = '  '*level
    if isinstance(value,dict):
        body = [pad+'  '+json.dumps(k)+': '+guide_text(v,level+1) for k,v in value.items()]
        return '{\n'+',\n'.join(body)+'\n'+pad+'}'
    if isinstance(value,list) and value and isinstance(value[0],dict):
        return '[\n'+',\n'.join(pad+'  '+guide_text(v,level+1) for v in value)+'\n'+pad+']'
    return json.dumps(value,separators=(',',':'),allow_nan=False)


def smooth(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


def curve(keys, y, cubic=False):
    """Shape-preserving interpolation. Keep measured extrema and avoid overshoot."""
    k = np.asarray(keys, float)
    require(k.ndim == 2 and k.shape[1] > 1 and len(k) and np.isfinite(k).all(),
            "need finite rows [height, ...]")
    t, v = k[:, 0], k[:, 1:]
    require(np.all(np.diff(t) > 0), "row heights must increase")
    if len(k) < 3 or not cubic:
        return np.stack([np.interp(y, t, a) for a in v.T])
    i = np.clip(t.searchsorted(y) - 1, 0, len(k) - 2)
    d = np.diff(v, axis=0) / np.diff(t)[:, None]
    m = np.zeros_like(v)
    m[0], m[-1] = d[0], d[-1]
    a, b = d[:-1], d[1:]
    np.divide(2 * a * b, a + b, out=m[1:-1], where=a * b > 0)
    dy = (t[i + 1] - t[i])[:, None]
    u = np.clip((y - t[i])[:, None] / dy, 0, 1)
    return (v[i] + smooth(u) * (v[i+1] - v[i]) +
            dy*u*(1-u)*((1-u)*m[i]-u*m[i+1])).T


class View:
    def __init__(self, path, color, tolerance):
        image = cv.imread(str(path), cv.IMREAD_UNCHANGED)
        require(image is not None and image.ndim == 3 and image.shape[2] in (3,4) and image.dtype == np.uint8,
                f"expected 8-bit RGB or RGBA image at {path}")
        self.rgb = image[:, :, :3][:, :, ::-1].copy()
        self.h, self.w = self.rgb.shape[:2]
        if image.shape[2] == 4 and image[:, :, 3].min() < 128:
            self.mask = image[:, :, 3] >= 128
        else:
            diff = self.rgb.astype(np.float32) - np.array(color, np.float32)
            self.mask = np.sum(diff * diff, axis=2) > tolerance**2
            # Close bright highlights and lettering inside an otherwise solid fabric.
            kernel = cv.getStructuringElement(cv.MORPH_ELLIPSE, (5, 5))
            self.mask = cv.morphologyEx(self.mask.astype('uint8'), cv.MORPH_CLOSE, kernel) > 0
        self.make_edges()
        # A silhouette texel can already contain antialiased background.
        # Keep it for fitting, but never stretch it around a tangent.
        self.interior = cv.erode(self.mask.astype('uint8'),np.ones((5,5),'uint8'))>0
        self.gray = cv.cvtColor(self.rgb, cv.COLOR_RGB2GRAY).astype(np.float32)
        self.rim = 1-cv.erode(self.interior.astype('uint8'),np.ones((7,7),'uint8'))
        self.relief = cv.GaussianBlur(self.gray, (0,0), 1.4) - cv.GaussianBlur(self.gray, (0,0), 5)

    def make_edges(self):
        self.edges = np.diff(np.pad(self.mask.astype(np.int8), ((0,0),(1,1))), axis=1)

    def clockwise(self):
        # Use the same loft, visibility test and UV layout for horizontal trim.
        rotated = object.__new__(View)
        rotated.w, rotated.h = self.h, self.w
        for field in ('rgb','mask','interior','gray','rim','relief'):
            setattr(rotated,field,np.rot90(getattr(self,field),-1).copy())
        rotated.make_edges()
        return rotated

    def snap(self, y, left, right, radius):
        """Nudge only a nearby silhouette edge of the expected polarity."""
        iy = np.clip(y.astype(int), 0, self.h-1)
        for x, side in ((left, 1), (right, -1)):
            offsets = np.arange(-radius, radius+1)
            cols = np.clip(np.round(x).astype(int)[:, None]+offsets, 0, self.w)
            dist = np.abs(cols - x[:, None])
            dist[self.edges[iy[:, None], cols] != side] = 1e5
            best = dist.argmin(axis=1)
            ok = dist.min(axis=1) < radius
            x[ok] = cols[np.where(ok)[0], best[ok]]

    @staticmethod
    def read(data, x, y):
        return cv.remap(data, (x-.5).astype('float32'), (y-.5).astype('float32'),
                        cv.INTER_LINEAR, borderMode=cv.BORDER_REPLICATE)

    def sample(self, x, y, valid=None, fallback=None):
        """Extend each piece's own visible texels into concealed seam allowances."""
        ix = np.clip(x.astype(int), 0, self.w-1)
        iy = np.clip(y.astype(int), 0, self.h-1)
        ok = self.interior[iy, ix]
        if not ok.any():
            ok = self.mask[iy, ix]
        if valid is not None and (fallback is not None or np.any(valid & ok)):
            ok &= valid
        image = self.read(self.rgb, x, y)
        if ok.any() and not ok.all():
            distance, label = cv.distanceTransformWithLabels((~ok).astype('uint8'), cv.DIST_L2, 5,
                                                             labelType=cv.DIST_LABEL_PIXEL)
            image[~ok] = image[ok][label[~ok]-1]
            if fallback is not None:
                w = smooth((distance-2)/11)[:,:,None]
                image = image*(1-w)+fallback*w
        elif not ok.any() and fallback is not None:
            return fallback
        return image.astype(np.float32)


def face_relief(points, x, y):
    """Local coordinates estimated from eye corners, nose tip, lips and chin."""
    (lx, ly), (rx, ry), nose, lips, chin = np.array(points, float)
    dist = math.hypot(rx - lx, ry - ly)
    require(dist > 2 and rx > lx, "put eyes in image left-to-right order")
    dx, dy = (rx-lx)/dist, (ry-ly)/dist
    def mound(c, sx, sy, height, shift=0):
        u, v = (x-c[0])/dist, (y-c[1])/dist
        return height*dist*np.exp(-.5*(((u*dx+v*dy)/sx)**2+((v*dx-u*dy-shift)/sy)**2))
    h = np.zeros_like(x)
    for sign, eye in zip((-1,1),points[:2]):
        h += mound(eye, .28, .17, -.157) + mound(eye, .20, .09, .092)
        h += mound(eye, .29, .105, .102, -.188) + mound(eye, .29, .21, .109, .36)
        # A curved lid and a shallower crease wrap the rounded eyeball.
        u = ((x-eye[0])*dx+(y-eye[1])*dy)/dist
        v = ((y-eye[1])*dx-(x-eye[0])*dy)/dist
        arch = np.maximum(0,1-(u/.254)**2)
        h += dist*arch*(.035*np.exp(-((v+.078*arch)/.038)**2) -
                        .029*np.exp(-((v+.078*arch+.049)/.032)**2) +
                        .019*np.exp(-((v-.072*arch)/.046)**2))
        wing = np.asarray(nose)+dist*np.array([sign*.138, .042])
        h += mound(wing, .068, .064, .059) - mound(wing, .053, .042, .041, .063)
    bridge = (np.array([(lx+rx)*.5, (ly+ry)*.5])+nose)*.5
    h += mound(bridge, .15, .31, .155) + mound(nose, .15, .166, .186, -.048)
    h += mound(nose, .24, .093, .057, .044) - mound(nose, .20, .052, .021, .16)
    h += mound(lips, .36, .26, .101) + mound(lips, .22, .052, .047, -.055)
    h += mound(lips, .23, .057, .061, .069) - mound(lips, .27, .031, .028)
    h -= mound(lips, .205, .071, .032, .175)
    return h + mound(chin, .33, .207, .093, -.21)


class Portrait:
    """Map supplementary detail onto the measured features of a front chart."""
    def __init__(self, view, settings):
        anchors = np.asarray(settings['anchors'],float)
        require(anchors.ndim==2 and anchors.shape[1]==4 and len(anchors)>=6 and
                np.isfinite(anchors).all(), "portrait needs at least six landmark correspondences")
        # Thin plate spline in normalized sheet coordinates. Regularize subpixel
        # registration error so nearby eyelid and pupil anchors stay well behaved.
        xy = anchors[:,:2]
        self.origin = xy.mean(axis=0)
        self.unit = max(1,np.ptp(xy,axis=0).max())
        self.xy = (xy-self.origin)/self.unit
        self.view = view
        self.gain = settings.get('gain',.92)
        require(0<=self.gain<=1,"portrait gain out of range")
        n = len(xy)
        affine = np.column_stack((np.ones(n), self.xy))
        mat = np.block([[self.basis(self.xy)+np.eye(n)*.0004,affine],
                        [affine.T,np.zeros((3,3))]])
        try:
            self.weights = np.linalg.solve(mat,np.vstack((anchors[:,2:],np.zeros((3,2)))))
        except np.linalg.LinAlgError as exc:
            raise ValueError("portrait anchors must span a face") from exc

    def basis(self, xy):
        squared = ((xy[:,None,:]-self.xy[None,:,:])**2).sum(axis=-1)
        return squared*np.log(squared+1e-14)

    def coordinates(self,x,y):
        q = (np.stack((x,y),axis=-1).reshape(-1,2)-self.origin)/self.unit
        points = self.basis(q)@self.weights[:-3]+q@self.weights[-2:]+self.weights[-3]
        return points.astype('float32').reshape(*x.shape,2)

    def add(self, surface, rgb, density):
        w,h = surface.w,surface.h
        require(1<density<=6 and w*density<=4090 and h*density<=4090 and w*h<500000,
                "portrait chart too large")
        def up(a):
            return cv.resize(a,(w*density,h*density),interpolation=cv.INTER_CUBIC)
        v,u = np.mgrid[0:h,0:w].astype('float32')+.5
        x,y = u+surface.umin,v+surface.vmin
        mapping = up(self.coordinates(x,y))
        detail = self.view.read(self.view.rgb,mapping[:,:,0],mapping[:,:,1]).astype('float32')
        # Preserve the master sheet's expression, complexion and lighting.
        # An optional small extra band restores eyelids and individual hairs.
        low = cv.resize(detail,(w,h),interpolation=cv.INTER_AREA)
        high = detail-up(low)
        a,b,_,_ = surface.shape(y[:,0])
        extent = np.abs((2*x-a-b)/np.maximum(1,b-a))
        confidence = 1-smooth((extent-.75)/.21)
        # A feature on a separate volume must not reappear in the fine detail.
        for x0,y0,x1,y1 in surface.p.get('exclude',{}).get('front',[]):
            distance = np.maximum(np.maximum(x0-x,x-x1),np.maximum(y0-y,y-y1))
            confidence *= smooth(distance/3)
        inside = self.view.read(self.view.interior.astype('float32'),mapping[:,:,0],mapping[:,:,1])
        gain = self.gain*up(confidence.astype('float32')).clip(0,1)*inside
        base = up(rgb.astype('float32'))
        result = base+np.clip(high,-80,80)*gain[:,:,None]
        # Reconcile the block means after texture filtering, including thin rims.
        result += up(rgb-cv.resize(result,(w,h),interpolation=cv.INTER_AREA))
        amount = surface.p.get('band',0)
        if amount:
            shift = low-rgb
            result += amount*up(shift-cv.GaussianBlur(shift,(0,0),1.25))*gain[:,:,None]
        return np.clip(result+.5,0,255).astype('uint8')


# Joint numbers follow libs/human/rig.flex. Each transition blends a child
# relative to its immediate parent. Rigid spans need no per-frame vertex writes.
PARENT = [-1,0,1,2,3,2,5,6,1,8,9,2,11,12,1,14,15]
MATERIALS = ['cloth', 'skin', 'hair', 'leather', 'metal', 'rubber']


class Surface:
    def __init__(self, part, person, front, quality):
        self.horizontal = part.get('axis','y')=='x'
        require(part.get('axis','y') in ('x','y'), "choose axis x or y")
        if self.horizontal:
            require(not any(k in part for k in ('blend','back','right','left','face','exclude','detail','reliefs')),
                    "horizontal trim supports a rigid front and swatch only")
            height = front.w
            x,y,w,h = part.get('swatch',person['swatch'])
            part = dict(part,rows=[[u,height-b,height-a,z,r] for u,a,b,z,r in part['rows']],
                        swatch=[height-y-h,x,h,w], snap=0)
            person = dict(person,x=height-person['foot'],foot=person['x'])
        self.p, self.actor, self.source = part, person, front
        self.material = MATERIALS.index(part.get('material', 'cloth'))
        self.face = person.get('face') if part.get('face') else None
        require(not part.get('face') or self.face, "face surface needs five measured landmarks")
        self.joint = part['bone']
        self.bends = part.get('blend', [])
        self.reverse = part.get('reverse',False)
        require(not self.reverse or len(self.bends)==1, "reverse needs one joint transition")
        joint, previous = self.joint, -1
        require(isinstance(joint,int) and 0 <= joint < 17, "bad bone")
        for child, start, end in self.bends:
            require(isinstance(child,int) and 0 < child < 17 and PARENT[child] == joint and previous <= start < end,
                    "blends must follow the joint tree in order and never overlap")
            joint, previous = child, end
        keys = np.asarray(part['rows'], float)
        require(keys.ndim == 2 and keys.shape[1] == 5 and len(keys) >= 2 and np.isfinite(keys).all(),
                "rows are [y, left, right, depth center, depth radius]")
        require(np.all(np.diff(keys[:,0])>0), "row heights must increase")
        require(keys[0,0] >= 0 and keys[-1,0] <= front.h and (keys[:,1] >= 0).all()
                and (keys[:,2] <= front.w).all() and (keys[:,2] > keys[:,1]).all()
                and (keys[:,4] > 0).all(), "surface outside sheet or empty")
        self.y0, self.y1 = keys[0,0], keys[-1,0]
        self.keys = keys
        self.power = part.get('power', .93 if self.face else .83)
        require(0 < self.power <= 4 and 0 <= part.get('edge',0) < (.92 if self.face else .994)
                and 0 <= part.get('temple',0) < .994,
                "invalid cross-section power or side blend threshold")
        require(isinstance(part.get('detail',1),int) and 1<=part.get('detail',1)<=6
                and 0<=part.get('band',0)<=1, "detail must be 1..6 and band must be 0..1")
        require(part.get('step',1)>0 and part.get('segments',1)>0, "invalid ring spacing or subdivisions")
        sx,sy,sw,sh = part.get('swatch',person['swatch'])
        require(sw>0 and sh>0 and 0<=sx<=front.w-sw and 0<=sy<=front.h-sh,
                "choose a positive swatch inside the sheet")
        self.scale = person['scale']
        self.width = max(keys[:,2] - keys[:,1])
        self.depth = 2*max(keys[:,4])
        self.pad = max(3, round(.22*self.depth))
        self.umin = int(np.floor(keys[:,1].min()))-self.pad-10
        self.vmin = int(np.floor(self.y0))
        self.w = int(np.ceil(keys[:,2].max()))+self.pad+10-self.umin
        self.h = int(np.ceil(self.y1))-self.vmin
        require(max(self.h,self.w)<=4088, "piece exceeds the 4096-pixel atlas limit")
        self.step = max(1, part.get('step', 1.25 if self.face else 5.2)*self.scale/quality)
        self.n = int(np.clip(round(part.get('segments', 42 if self.face else
                            max(self.width, self.depth)*.125+6)*quality), 7, 85))
        self.relief = part.get('relief', 0 if self.face else .044 if self.material == 0 else .015)
        required = np.unique(np.r_[keys[:,0],
                         [y for _,a,b in self.bends for y in [a,b] if self.y0<y<self.y1]])
        grid = np.arange(self.y0,self.y1,self.step)
        grid = grid[np.min(np.abs(grid[:,None]-required),axis=1)>.32*self.step]
        self.rings = np.sort(np.r_[required,grid])
        # Snap at image resolution first. The same contour drives texture baking and geometry.
        sample_y = np.unique(np.r_[self.rings, np.arange(self.y0, self.y1, 1), self.y1])
        left, right, z, r = curve(keys, sample_y, True)
        snap = part.get("snap", 5)
        require(isinstance(snap,int) and 0<=snap<=front.w, "snap must be a nonnegative pixel radius")
        if snap:
            a, b = left.copy(), right.copy()
            front.snap(sample_y, a, b, snap)
            valid = (sample_y < person['foot']-22*self.scale) & (b-a > .42*(right-left))
            if self.face:
                # Hair, ears and cap have their own edges.
                valid &= sample_y < self.face[3][1]
            left[valid], right[valid] = a[valid], b[valid]
        require((right>left).all(), "interpolated edges cross, add a row at the narrowest point")
        self.contour = np.stack([sample_y,left,right,z,r], axis=1)

    def shape(self, y):
        return [col[:,None] for col in curve(self.contour, y)]

    def positions(self, y, theta, front):
        left, right, z, r = self.shape(y)
        side = np.sin(theta)
        x = .5*(left+right)+.5*(right-left)*side
        v = np.broadcast_to(y[:,None], x.shape)
        z = z + self.p.get('skew',0)*(x-.5*(left+right))
        cs = np.maximum(0, np.cos(theta))
        offset = r*cs**self.power
        if self.face and front:
            offset += face_relief(self.face,x,v)*cs**.65
        if front:
            for cx,cy,sx,sy,d in self.p.get('reliefs',[]):
                offset += d*np.exp(-.5*(((x-cx)/sx)**2+((v-cy)/sy)**2))*cs
            if self.relief:
                wrinkles = self.source.read(self.source.relief,x,v)
                offset += np.clip(wrinkles*self.relief,-2.3,2.3)*cs
        return np.stack([x,v,z+offset if front else z-offset], axis=-1)

    def project_depth(self, owner, depth, index):
        if self.horizontal:
            owner,depth = np.rot90(owner,-1),np.rot90(depth,-1)
        y = self.vmin + np.arange(self.h)+.5
        a, b, _, _ = self.shape(y)
        x0, x1 = max(0, int(a.min())), min(self.source.w, int(np.ceil(b.max())))
        x = np.arange(x0,x1)[None,:]+.5
        t = 2*(x-a)/np.maximum(.001,b-a)-1
        z = self.positions(y,np.arcsin(t.clip(-1,1)),True)[:,:,2]
        window = np.s_[self.vmin:self.vmin+self.h,x0:x1]
        update = (np.abs(t)<=1) & (z > depth[window])
        depth[window][update] = z[update]
        owner[window][update] = index

    def chart_u(self, x, theta):
        # The central chart uses exact sheet coordinates. Expand grazing
        # angles into a side allowance to avoid a single stretched texel.
        extra = np.clip((np.abs(theta)-.88)/(math.pi/2-.88),0,1)
        return x-self.umin+np.sign(theta)*self.pad*extra**1.55

    def chart_image(self, front, views, owner, index):
        y = self.vmin + np.arange(self.h)+.5
        a,b,_,_ = self.shape(y)
        t = np.linspace(-math.pi/2, math.pi/2, 161)
        locations = (a+b)*.5 + (b-a)*.5*np.sin(t)
        cols = self.chart_u(locations, t)
        theta = np.array([np.interp(np.arange(self.w)+.5,row,t) for row in cols])
        if 'tint' in self.p:
            # Thin wires, strands and trim can be smaller than one source pixel.
            tint = np.asarray(self.p['tint'],float)
            require(tint.shape==(3,) and ((tint>=0)&(tint<=255)).all(), "tint needs three RGB bytes")
            value = .87+.2*np.cos(1.7*theta+.85)
            if self.material==4:
                value += .61*np.cos(theta+.19)**18+.15*np.sin(y[:,None]*.82)
            return np.clip(value[:,:,None]*tint+.5,0,255).astype('uint8')
        u = np.sin(theta)
        # Fold the last few texels inward at an unobserved tangent. Avoid
        # carrying the adjacent arm or a contact shadow onto a trouser leg.
        fold = smooth((np.abs(u)-.91)/.09)
        # A face turned inside the front photo may have an eye close to
        # its contour. Preserve that chart almost to the physical tangent.
        allowance = .8 if front and self.face else 16
        edge = u - np.sign(u)*fold*np.minimum(.22,allowance/np.maximum(b-a,1))
        x = (a+b)*.5 + (b-a)*.5*edge
        v = np.broadcast_to(y[:,None],x.shape)
        ix = np.clip(x.astype(int),0,self.source.w-1)
        iy = v.astype(int)
        visible = owner[iy,ix] == index
        limit = self.p.get('lumaMax',255)
        def swatch():
            sx, sy, w, h = self.p.get('swatch', self.actor['swatch'])
            def tile(coord, span):
                return np.abs((coord%(2*span))-span)
            return self.source.sample(sx+tile(np.broadcast_to(np.arange(self.w),x.shape),w),
                                      sy+tile(v,h))
        fill = swatch() if 'swatch' in self.p and not self.face else None
        def image(name, fraction):
            source, cal = views[name]
            sy = curve(cal['y'],y)[0][:,None]
            l,r = (row[:,None] for row in curve(self.p[name], y))
            sx = l + np.clip(fraction,0,1)*(r-l)
            allow = np.ones_like(sx,dtype=bool)
            for x0,y0,x1,y1 in self.p.get('exclude',{}).get(name,[]):
                allow &= ~((sx>=x0)&(sx<=x1)&(sy>=y0)&(sy<=y1))
            sy = np.broadcast_to(sy,sx.shape)
            if limit<255:
                allow &= (source.read(source.gray,sx,sy)<=limit) | (source.read(source.rim,sx,sy)==0)
            return source.sample(sx,sy,allow,fill)
        if front and not self.p.get('hiddenFront'):
            if limit<255:
                visible &= (self.source.read(self.source.gray,x,v)<=limit) | (self.source.rim[iy,ix]==0)
            for x0,y0,x1,y1 in self.p.get('exclude',{}).get('front',[]):
                visible &= ~((x>=x0)&(x<=x1)&(v>=y0)&(v<=y1))
            color = self.source.sample(x,v,visible,fill)
        elif 'back' in views and 'back' in self.p:
            color = image('back', (.5-.5*edge))
        else:
            # Never repeat a face, logo or buckle around the back of a volume.
            color = fill if fill is not None else swatch()
        for name, sign in [('right',-1),('left',1)]:
            if name in views and name in self.p:
                z = np.maximum(np.cos(theta),0)**self.power * (1 if front else -1)
                if self.face:
                    # Restrict the side projection to temple, ear and cheek.
                    # Never carry a second profile eye into the front chart.
                    fraction = .5-sign*(.33*z-.026)
                    cutoff = self.p.get('edge',.57)
                    if front:
                        cutoff = self.p.get('temple',max(.86,cutoff))
                    amount = smooth((sign*u-cutoff)/((.994 if front else .92)-cutoff))
                    if front:
                        # The far eye can sit very close to the visible contour
                        # on an asymmetric face. Preserve the measured features.
                        (lx,ly),(rx,ry),_,mouth,_ = self.face
                        dist = rx-lx
                        raw = (a+b)*.5+(b-a)*.5*u
                        d = np.maximum(lx-raw,raw-rx)
                        preserve = (1-smooth((d/dist-.32)/.31))
                        preserve *= smooth((v-min(ly,ry)+.78*dist)/(.34*dist))
                        preserve *= 1-smooth((v-mouth[1])/(.58*dist))
                        # The cheek below an eye meets the ear. Let the profile
                        # carry that tangent rather than stretching one pixel.
                        preserve *= 1-smooth((sign*u-.85)/.115)*smooth(((v-max(ly,ry))/dist-.18)/.32)
                        amount *= 1-preserve
                else:
                    fraction = .5-.5*sign*z
                    cutoff = self.p.get('edge',.89 if front else .73)
                    amount = smooth((sign*u-cutoff)/(.994-cutoff))
                other = image(name,fraction)
                if 'sideFade' in self.p:
                    amount *= curve(self.p['sideFade'],y)[0][:,None]
                color += (other-color)*amount[:,:,None]
        return np.clip(color+.5,0,255).astype('uint8')


    def bake(self, views, owner, index, portrait):
        if self.horizontal:
            owner = np.rot90(owner,-1)
        self.charts = [self.chart_image(f, views, owner, index) for f in (True, False)]
        # Meet at a shared seam even if only one image was supplied.
        for sign in (-1, 1):
            y = self.vmin + np.arange(self.h)+.5
            edge = self.shape(y)[int(sign>0)]-self.umin+sign*self.pad
            weight = np.clip(1 - sign*(edge-(np.arange(self.w)+.5))/max(2,self.pad*.45),0,1)
            seam = .5*(self.charts[0].astype(float)+self.charts[1])
            for chart in self.charts:
                chart[:] = chart+(seam-chart)*weight[:,:,None]
        density = self.p.get('detail',1)
        if portrait and density>1:
            self.charts[0] = portrait.add(self,self.charts[0],density)

    def meshes(self, groups, size):
        t = np.linspace(-math.pi/2,math.pi/2,self.n+1)[None,:]
        y = self.rings
        grids = []
        for f, origin in zip((True, False), self.origins):
            pos = self.positions(y,t,f)
            u = self.chart_u(pos[:,:,0],t)
            v = pos[:,:,1]-self.vmin
            density = self.charts[int(not f)].shape[1]/self.w
            uv = (np.stack([u,v], axis=-1)*density+origin)/size
            pos -= (self.actor['x'],self.actor['foot'],0.)
            pos *= (1,-1,1)
            if self.horizontal:
                pos = pos[:,:,[1,0,2]]
                pos[:,:,0] *= -1
            normal = np.cross(np.gradient(pos,-y,axis=0), np.gradient(pos,axis=1))
            if f:
                normal *= -1
            normal /= np.maximum(1e-8,np.linalg.norm(normal,axis=-1,keepdims=True))
            grids.append(np.concatenate([pos,normal,uv], axis=2))
        front, back = grids
        for edge in (0,-1):
            n = front[:,edge,3:6]+back[:,edge,3:6]
            n /= np.maximum(1e-8,np.linalg.norm(n,axis=1,keepdims=True))
            front[:,edge,3:6] = back[:,edge,3:6] = n
            back[:,edge,:3] = front[:,edge,:3]
        start = 0
        j = self.joint
        def add_span(i,k,bone,child,weight):
            if k <= i:
                return
            stride = self.n+1
            a = (np.arange(k-i)[:,None]*stride+np.arange(self.n)).reshape(-1)
            tris = a[:,None]+np.array([0,stride,stride+1, 0,stride+1,1])
            for f, grid in zip((True,False),grids):
                pts = grid[i:k+1].reshape(-1,8)
                w = np.repeat(weight, stride)
                groups[bone,child,self.material].append((np.column_stack([pts,w]),
                    tris.ravel() if f else tris.ravel()[::-1]))
        top = self.joint
        if self.reverse:
            top, low, high = self.bends[0]
            require(self.y0<=low<high<=self.y1, "place the reverse transition inside the piece")
            i,k = np.searchsorted(y,[low,high])
            add_span(0,i,top,0,np.zeros(i+1))
            add_span(i,k,j,top,1-smooth((y[i:k+1]-low)/(high-low)))
            add_span(k,len(y)-1,j,0,np.zeros(len(y)-k))
        else:
            for child, low, high in self.bends:
                if low>=self.y1:
                    break
                if high<=self.y0:
                    j = top = child
                    continue
                low,high = max(low,self.y0),min(high,self.y1)
                i,k = np.searchsorted(y,[low,high])
                add_span(start,i,j,0,np.zeros(i-start+1))
                add_span(i,k,j,child,smooth((y[i:k+1]-low)/(high-low)))
                start = k
                j = child
            add_span(start,len(y)-1,j,0,np.zeros(len(y)-start))
        # Cap each end with a triangle fan. Duplicate the rim to keep a hard
        # edge on boot soles and cuffs. The cap uses the adjacent strip's UVs.
        for row, sign, bone in [(0,1,top),(-1,-1,j)]:
            rim = np.concatenate([front[row,:-1],back[row,:0:-1]],axis=0).copy()
            # Keep each cap inside one chart. Interpolating a triangle across
            # the two unrelated UV islands drags other garments into the rim.
            rim[self.n:,6:8] = front[row,:0:-1,6:8]
            rim[:,3:6] = (-sign,0,0) if self.horizontal else (0,sign,0)
            center = rim.mean(axis=0)
            pts = np.vstack((center,rim))
            i = np.arange(len(rim))
            triangles = np.stack((i*0,i+1,(i+1)%len(rim)+1),axis=1)
            if sign<0:
                triangles = triangles[:,::-1]
            groups[bone,0,self.material].append((np.column_stack([pts,np.zeros(len(pts))]),
                                                 triangles.ravel()))


def atlas(surfaces):
    # Align charts to the four-texel mip footprint of the portrait maps.
    items = sorted([((chart.shape[0]+11)//4*4,(chart.shape[1]+11)//4*4,i,j)
                    for i,s in enumerate(surfaces) for j,chart in enumerate(s.charts)], reverse=True)
    total = sum(w*h for h,w,_,_ in items)
    require(total<=4096**2, "more than 4096² texture pixels per actor, reduce sheet scale")
    best = None
    for width in range(max(256,(max(w for _,w,_,_ in items)+63)//64*64),4097,64):
        x, y, height, places = 0,0,0,[]
        for h,w,i,j in items:
            if x+w>width:
                x,y,height = 0,y+height,0
            places.append((x,y,i,j))
            x += w
            height = max(height,h)
        h = (y+height+3)//4*4
        if h<=4096 and (best is None or h*width<best[0]):
            best = h*width,width,h,places
    require(best is not None, "charts do not fit in a 4096² atlas")
    _,w,h,places = best
    pixels = np.zeros((h,w,4),'uint8')
    pixels[:,:,3] = 255
    for s in surfaces:
        s.origins = [None,None]
    for x,y,i,j in places:
        part = surfaces[i]
        part.origins[j] = (x+4,y+4)
        ch,cw = part.charts[j].shape[:2]
        pixels[y:y+ch+8,x:x+cw+8,:3] = np.pad(part.charts[j],((4,4),(4,4),(0,0)),mode='edge')
    return pixels


def pack_mesh(key, pieces, scale):
    offsets = np.cumsum([0]+[len(v) for v,_ in pieces])
    indices = np.concatenate([tri+base for base,(_,tri) in zip(offsets,pieces)]).astype('<u4')
    vertices = np.concatenate([pts for pts,_ in pieces])
    n = len(vertices)
    require(np.isfinite(vertices).all() and np.abs(vertices[:,:3]).max()*scale < 10000000,
            "non-finite or oversized mesh")
    require((vertices[:,6:]>=0).all() and (vertices[:,6:]<=1).all(),"UV or weight outside [0,1]")
    require(len(indices)<=786432, "too many triangles in one draw, lower --quality")
    packed = np.zeros(n, dtype=[('xyz','<i4',3), ('normal','<i2',3), ('uvw','<u2',3)])
    packed['xyz'] = np.rint(vertices[:,:3]*scale)
    packed['normal'] = np.rint(vertices[:,3:6]*32767)
    packed['uvw'] = np.rint(vertices[:,6:]*65535)
    return (struct.pack('<6I',*key,n,len(indices),0)+packed.tobytes()+indices.tobytes(),
            len(indices)//3)


def actor_record(actor, sources, scale, quality, debug):
    name = actor['name'].encode('utf-8')
    require(0 < len(name) < 32 and 0 not in name, "name must fit in 31 UTF-8 bytes")
    front = sources['sheet']
    x, y = actor['x'], actor['foot']
    bx,by = actor.get('showBack',[0,0])
    px,py,ph = actor['portrait']
    require(all(isinstance(v,int) for v in (x,y,bx,by,px,py,ph)) and
            0<=x<front.w and 0<y<=front.h and 0<=bx<front.w and 0<=by<=front.h and
            0<=px<front.w and 0<=py<front.h and 0<ph<=front.h,
            f"{actor['name']}: position or portrait outside the sheet")
    if 'face' in actor:
        face = np.asarray(actor['face'],float)
        require(face.shape==(5,2) and (face>=0).all() and (face<[front.w,front.h]).all(),
                f"{actor['name']}: expected five face points inside the sheet")
    actor['scale'] = 2200/scale
    views = {k:(sources[g['image']],g) for k,g in actor.get('views',{}).items() if g['image'] in sources}
    settings = actor.get('detailMap',{})
    portrait = Portrait(sources[settings['image']],settings) if settings.get('image') in sources else None
    surfaces = []
    owner = np.full((front.h,front.w),-1,'int32')
    depth = np.full_like(owner,-np.inf,dtype=float)
    rotated = None
    for i, part in enumerate(actor['parts']):
        try:
            horizontal = part.get('axis')=='x'
            if horizontal and rotated is None:
                rotated = front.clockwise()
            s = Surface(part,actor,rotated if horizontal else front,quality)
            s.project_depth(owner,depth,i)
            surfaces.append(s)
        except (ValueError, KeyError) as err:
            raise ValueError(f"{actor['name']} part {i} {part.get('name','')}: {err}") from err
    require(surfaces, "actor needs surfaces")
    for i,s in enumerate(surfaces):
        try:
            s.bake(views,owner,i,portrait)
        except (ValueError, KeyError) as err:
            raise ValueError(f"{actor['name']} part {i} {s.p.get('name','')}: {err}") from err
    pixels = atlas(surfaces)
    h,w = pixels.shape[:2]
    groups = defaultdict(list)
    for s in surfaces:
        s.meshes(groups,(w,h))
    meshes, triangles = zip(*(pack_mesh(k,v,scale) for k,v in sorted(groups.items())))
    require(len(groups)<=128,"excessive draw groups")
    if debug:
        debug.mkdir(parents=True,exist_ok=True)
        cv.imwrite(str(debug/(str(actor['x'])+'-uv.png')), pixels[:,:,[2,1,0,3]])
    frame = actor["frame"]
    require(len(frame)==8 and all(lo<=val<=hi for val,lo,hi in
            zip(frame,[1450,300,270,475,850,0,0,0],[2100,520,480,575,1150,1000,1000,1000])),
            "frame exceeds human body limits")
    portrait = actor['portrait']
    swing = actor.get('armSwing',[1000,1000])
    require(isinstance(swing,list) and len(swing)==2 and all(type(v) is int and 0<=v<=1000 for v in swing),
            "armSwing needs right and left factors from 0 to 1000")
    # Store reductions in the reserved word so existing casts keep full swing.
    reductions = (1000-swing[0]) | ((1000-swing[1]) << 16)
    appearance = [actor['x'],actor['foot'],*actor.get('showBack',[0,0]),*portrait,reductions]
    # Undo the engine film curve for the reference material only. Studio
    # lighting always gets the original texture and zero emission.
    level = np.arange(256)
    radiance = (level/255)**2.2 * 2.25
    film = radiance*(2.51*radiance+.03)/(radiance*(2.43*radiance+.59)+.14)
    inverse = np.interp(level,255*film**(1/2.2),level).round().astype('uint8')
    body = inverse.tobytes()+pixels.tobytes()+b''.join(meshes)
    record = struct.pack('<20I32s',112+len(body),w,h,len(groups),*frame,*appearance,name) + body
    print(f"{actor['name']:<16} {len(surfaces):2} pieces  {sum(triangles):6} triangles  "
          f"{w}×{h} atlas  {len(groups):2} meshes  {len(record):,} bytes  {', '.join(views) or 'front only'}")
    return record


def compile_cast(guide, files, quality=1, debug=None):
    require(.3 <= quality <= 2, "quality must be 0.3 to 2")
    color = guide.get('background',[246,237,226])
    tol = guide.get('tolerance',28)
    require(len(color)==3 and all(isinstance(v,int) and 0<=v<=255 for v in color)
            and 0<=tol<=442, "invalid RGB background or tolerance")
    sources = {k:View(path,color,tol) for k,path in files.items()}
    front = sources['sheet']
    require(guide['size']==[front.w,front.h], "guide and sheet resolutions differ")
    scale = guide['microns']
    require(isinstance(scale,int) and 100<=scale<=20000 and 1<=len(guide['actors'])<=12,
            "invalid pixel scale or cast size")
    require(len({p['name'] for p in guide['actors']})==len(guide['actors']),"use a unique name for each person")
    for label, src in sources.items():
        if label!='sheet':
            require(label in guide.get('sources',{}),f"no calibration for {label}")
            require([src.w,src.h]==guide['sources'][label]['size'],f"wrong image size for {label}")
    records = [actor_record(a,sources,scale,quality,debug) for a in guide['actors']]
    rgb = color[0]*65536 + color[1]*256 + color[2]
    payload = b''.join(records)
    require(len(payload)+32<=1073741800, "cast exceeds the format limit, export fewer actors with --only")
    return struct.pack('<4s7I',b'FLCH',1,32+len(payload),len(records),front.w,front.h,scale,rgb)+payload


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sheet',required=True,type=Path)
    parser.add_argument('--guide',required=True,type=Path)
    parser.add_argument('--view',action='append',default=[],metavar='NAME=PATH')
    parser.add_argument('--out',required=True,type=Path)
    parser.add_argument('--only',help='export a single actor by name')
    parser.add_argument('--quality',type=float,default=1)
    parser.add_argument('--debug',type=Path,help='write UV inspection atlases')
    args = parser.parse_args()
    try:
        guide = json.loads(args.guide.read_text())
        if args.only:
            guide['actors'] = [p for p in guide['actors'] if p['name']==args.only]
            require(len(guide['actors'])==1,"--only needs one matching actor")
        files = dict(x.split('=',1) for x in args.view)
        require(len(files)==len(args.view) and 'sheet' not in files,"use a unique label per supplementary view")
        files['sheet'] = args.sheet
        data = compile_cast(guide,files,args.quality,args.debug)
        args.out.parent.mkdir(parents=True,exist_ok=True)
        args.out.write_bytes(data)
    except (ValueError, KeyError, OSError, TypeError, IndexError, AttributeError, struct.error, cv.error) as err:
        parser.error(str(err))


if __name__ == '__main__':
    main()
