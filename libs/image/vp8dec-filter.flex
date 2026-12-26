// RFC 6386 section 15. Each edge sample spans p3 p2 p1 p0 | q0 q1 q2 q3.
// A stride of one crosses a vertical edge, the plane stride a horizontal one.
fn ivp8_abs(v) {if v<0 {return -v;}return v;}
fn ivp8_signed(v) {if v< -128 {return -128;}if v>127 {return 127;}return v;}
fn ivp8_adjust(p,k,interior,hev,outer,simple,p1,p0,q0,q1) {
    let high=simple;
    if !simple {
        let a=ivp8_abs(p1-p0);let b=ivp8_abs(q1-q0);
        if a>interior || b>interior {return 0;}
        let p2=load8(p-3*k);let q2=load8(p+2*k);
        if ivp8_abs(p2-p1)>interior || ivp8_abs(q2-q1)>interior ||
           ivp8_abs(load8(p-4*k)-p2)>interior || ivp8_abs(load8(p+3*k)-q2)>interior {
            return 0;
        }
        high=a>hev || b>hev;
    }
    let f=3*(q0-p0);
    if high || outer {f=f+ivp8_signed(p1-q1);}
    f=ivp8_signed(f);
    if outer && !high {
        let a=(27*f+63)>>7;let b=(18*f+63)>>7;let c=(9*f+63)>>7;
        store8(p-k,ivp8_clip(p0+a));store8(p,ivp8_clip(q0-a));
        store8(p-2*k,ivp8_clip(p1+b));store8(p+k,ivp8_clip(q1-b));
        store8(p-3*k,ivp8_clip(load8(p-3*k)+c));store8(p+2*k,ivp8_clip(load8(p+2*k)-c));
    }else {
        let a=ivp8_signed(f+4)>>3;let b=ivp8_signed(f+3)>>3;
        store8(p-k,ivp8_clip(p0+b));store8(p,ivp8_clip(q0-a));
        if !high {
            let c=(a+1)>>1;
            store8(p-2*k,ivp8_clip(p1+c));store8(p+k,ivp8_clip(q1-c));
        }
    }
    return 0;
}
fn ivp8_edge(p,k,step,n,limit,interior,hev,outer,simple) {
    while n {
        let p1=load8(p-k*2);let p0=load8(p-k);let q0=load8(p);let q1=load8(p+k);
        if 2*ivp8_abs(p0-q0)+(ivp8_abs(p1-q1)>>1)<=limit {
            ivp8_adjust(p,k,interior,hev,outer,simple,p1,p0,q0,q1);
        }
        p=p+step;n=n-1;
    }
    return 0;
}
fn ivp8_filter_plane(p,s,n,mx,my,inner,limit,interior,hev,simple) {
    if mx {ivp8_edge(p,1,s,n,limit+4,interior,hev,1,simple);}
    if inner {
        let k=4;
        while k<n {ivp8_edge(p+k,1,s,n,limit,interior,hev,0,simple);k=k+4;}
    }
    if my {ivp8_edge(p,s,1,n,limit+4,interior,hev,1,simple);}
    if inner {
        let k=4;
        while k<n {ivp8_edge(p+k*s,s,1,n,limit,interior,hev,0,simple);k=k+4;}
    }
    return 0;
}

// Prediction references unfiltered pixels. Run this pass in raster order
// only after reconstructing the frame, including incomplete macroblocks.
fn ivp8_filter(d,map,cols,rows,yp,up,vp,ys,us) {
    let sharp=load8(d+438);let simple=load8(d+437);
    let my=0;
    while my<rows {
        let mx=0;
        while mx<cols {
            let flags=load8(map);let level=flags&63;
            if level {
                let inner=flags&64;let interior=level;
                if sharp {
                    interior=level>>(1+(sharp>4));
                    if interior>9-sharp {interior=9-sharp;}
                    if !interior {interior=1;}
                }
                let hev=(level>=15)+(level>=40);
                let limit=2*level+interior;
                ivp8_filter_plane(yp+16*mx,ys,16,mx,my,inner,limit,interior,hev,simple);
                if !simple {
                    ivp8_filter_plane(up+8*mx,us,8,mx,my,inner,limit,interior,hev,0);
                    ivp8_filter_plane(vp+8*mx,us,8,mx,my,inner,limit,interior,hev,0);
                }
            }
            map=map+1;mx=mx+1;
        }
        yp=yp+16*ys;up=up+8*us;vp=vp+8*us;my=my+1;
    }
    return 0;
}

// WebP uses limited-range BT.601. Truncate each scaled product before
// combining it with the Q6 offsets (which include half a unit of rounding).
fn ivp8_rgb(y,uv) {
    let u=(uv>>4)&255;let v=uv>>20;
    let l=(y*19077)>>8;
    let r=ivp8_clip((l+((v*26149)>>8)-14234)>>6);
    let g=ivp8_clip((l-((u*6419)>>8)-((v*13320)>>8)+8708)>>6);
    let b=ivp8_clip((l+((u*33050)>>8)-17685)>>6);
    return r|(g<<8)|(b<<16)|0xff000000;
}
fn ivp8_uv(u,v,other) {
    return (3*load8(u)+load8(u+other))|((3*load8(v)+load8(v+other))<<16);
}

// Chroma samples are centered between luma samples on both axes. Apply the
// 3:1 weights vertically, then horizontally, rounding just once after both.
// The packed U and V sums stay below 4096 in each 16-bit lane.
fn ivp8_convert(image,yp,up,vp,ys,us) {
    let w=image_width(image);let h=image_height(image);let dst=image_pixels(image);
    let row=0;
    while row<h {
        let u=up+(row>>1)*us;let v=vp+(row>>1)*us;
        let other=-us;if row&1 {other=us;}
        if !row || ((row&1) && row==h-1) {other=0;}
        let prev=ivp8_uv(u,v,other);
        bytes_store32(dst,ivp8_rgb(load8(yp),4*prev+0x80008));
        let x=1;
        while x+1<w {
            u=u+1;v=v+1;let next=ivp8_uv(u,v,other);
            bytes_store32(dst+4*x,ivp8_rgb(load8(yp+x),3*prev+next+0x80008));
            bytes_store32(dst+4*x+4,ivp8_rgb(load8(yp+x+1),prev+3*next+0x80008));
            prev=next;x=x+2;
        }
        if x<w {bytes_store32(dst+4*x,ivp8_rgb(load8(yp+x),4*prev+0x80008));}
        dst=dst+4*w;yp=yp+ys;row=row+1;
    }
    return image;
}
