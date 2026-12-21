import "../../../lib/f64-math.flex";
// Host camera and world coordinates use thousandths of a world unit.
// The orthonormal basis uses Q16. Pixel centres and scales use Q8.
fn isqrt_host(x) {return f64_to_i64_nearest(f64_sqrt(f64_from_i64(x)));}
fn cosine(a) {return f64_to_i64_nearest(f64_mul(f64_from_i64(65536),f64_cos(f64_div(f64_from_i64(a),f64_from_i64(1000000)))));}
fn sine(a) {return cosine(1570796-a);}
fn pose(p,x,y,z,tx,ty,tz,zoom,roll) {
    store64(p,x);store64(p+8,y);store64(p+16,z);
    let dx=tx-x;let dy=ty-y;let dz=tz-z;
    let len=isqrt_host(dx*dx+dy*dy+dz*dz);
    let flat=isqrt_host(dx*dx+dz*dz);
    let co=cosine(roll);let si=sine(roll);
    let rx= -dz*65536/flat;let rz=dx*65536/flat;
    let ux= -dx*dy*65536/(flat*len);let uy=flat*65536/len;let uz= -dz*dy*65536/(flat*len);
    store64(p+24,(rx*co+ux*si)/65536);store64(p+32,uy*si/65536);store64(p+40,(rz*co+uz*si)/65536);
    store64(p+48,(ux*co-rx*si)/65536);store64(p+56,uy*co/65536);store64(p+64,(uz*co-rz*si)/65536);
    store64(p+72,dx*65536/len);store64(p+80,dy*65536/len);store64(p+88,dz*65536/len);
    store64(p+96,zoom);
    return 0;
}
fn camera_pose(p,t) {
    if t<9000 {return pose(p,-8000,1580,2100+t*52/100,9000,-1000,-9000+t*3/4,1070,110000-8*t);}
    if t<29000 {return pose(p,-4300,800,3800,600,-300,-500,1480,0);}
    let u=t-29000;
    if t<48000 {return pose(p,-2200-u*47/100,710+u*19/100,-2620+u*112/100,0,0,-1480+u*37/100,(1150+u*85/1000)*76/100,170000-50*u);}
    u=t-48000;
    if t<57000 {return pose(p,5900+u*57/100,1390+u*27/100,4000+u*98/100,u*43/100,0,50,1690-u*49/1000,130000-28*u);}
    u=t-57000;
    if t<68000 {
        let x=15000+u*15000/1150;
        return pose(p,x-9500+u*18/10,2600+u*37/100,8400+u*94/100,x+3000-u*67/100,-400,-1000,1120,140000-34*u);
    }
    u=t-68000;
    if t<80000 {return pose(p,305000-u*29/100,3800+u*77/100,12000+u*39/100,224000+u*55/10,-1400,-250,1540-u*46/1000,90000+14*u);}
    if t<92000 {return pose(p,294000,1000,6600,282000,-1800,-1000,1280,0);}
    u=t-92000;
    if t<98000 {return pose(p,322000-u*52/10,21000+u*64/10,39000+u*44/10,205000-u*14,-15000-u*55/10,-9000,1240-u*9/100,120000-48*u);}
    if t>=115000 {
        u=t-115000;
        return pose(p,-5800+u*7/10,930-u/5,-139000+u/3,2200,-450,-135000,1320,180000-u*32);
    }
    u=t-98000;
    return pose(p,-36000+u*43/10,13000+u*525/100,49000+u*34/10,142000,-46000,-23000-u*167/100,850+u*24/1000,210000-19*u);
}
fn native_route(route) {
    let i=0;
    while i<2000 {
        let p=route+i*40;
        let x=i%20;let y=i/20%10;let z=i/200;
        if (i/20)&1 {x=19-x;}if z&1 {y=9-y;}
        store64(p,x*15000);store64(p+8,-y*11000);store64(p+16,-z*15000);
        let hit=48000;
        if i>0 {hit=57000+(i-1)*1150;}
        if i>=20 {hit=89600+isqrt_host(5760000+691200000*(i-20)/1979);}
        store64(p+24,hit);
        store64(p+32,1150+((i*2654435761)&65535)*1970/65536);
        i=i+1;
    }
    return 0;
}
fn film_dot(p,x,y,z) {return (load64(p)*x+load64(p+8)*y+load64(p+16)*z)/65536;}
fn bin_range(tiles,w,h,x,y,r,index) {
    let l=(x-r)/8192;let right=(x+r)/8192;
    let top=(y-r)/8192;let bottom=(y+r)/8192;
    if l<0 {l=0;}if top<0 {top=0;}
    let nx=(w+31)/32;
    if right>=nx {right=nx-1;}
    if bottom>=(h+31)/32 {bottom=(h+31)/32-1;}
    let j=top;
    while j<=bottom {
        let i=l;
        while i<=right {
            let p=tiles+(j*nx+i)*520;let n=load64(p);
            if n<64 {store64(p+8+n*8,index);store64(p,n+1);}
            i=i+1;
        }
        j=j+1;
    }
    return 0;
}
fn local_age(p,i,t) {
    let age=t-load64(p+24);
    if i==0 {return age*29/100;}
    if i<20 {
        let slow=t-77700;if slow<0 {slow=0;}if slow>14300 {slow=14300;}
        return (age-slow*9/10)*64/100;
    }
    return age*load64(p+32)/1000;
}
// Incident flux from the previous impact along the flight path.
fn flash_lights(cam,route,t) {
    let i=1;
    while i<2000 {
        let q=cam+256+i*32;let p=route+i*40;
        let age=local_age(p-40,i-1,t);
        let x=load64(p-40)-load64(p);let y=load64(p-32)-load64(p+8);let z=load64(p-24)-load64(p+16);
        let d=isqrt_host(x*x+y*y+z*z);
        store64(q,x*4096/d);store64(q+8,y*4096/d);store64(q+16,z*4096/d);
        let power=0;
        if age>=0 && age<3000 {power=17000*160000/(160000+age*age)*225000000/(d*d);}
        store64(q+24,power);
        i=i+1;
    }
    return 0;
}
fn project_list(cam,route,data,tiles,w,h,t,effects) {
    let i=0;let count=0;let last=0;
    if effects {i= -17;}
    while i<2000 {
        let p=route+i*40;let delay=0;
        if i<0 {
            delay=(i+17)*9;if t>=92000 {delay=(i+17)/2;}
            let probe=route+80000;let time=t-delay;last=0;
            while last<1999 && load64(route+40*(last+1)+24)<=time {last=last+1;}
            p=route+last*40;let a=time-load64(p+24);let j=0;
            while j<24 {
                let v=load64(p+j);
                if time<48000 {v=0;if j==0 {v=(time-34000)*33/10;}}
                else if last<1999 {v=v+(load64(p+j+40)-v)*a/(load64(p+64)-load64(p+24));}
                else if j==0 {v=v-105*a;}
                store64(probe+j,v);j=j+8;
            }
            p=probe;
        }
        let age=(i+17)*9;
        if i>=0 {age=local_age(p,i,t);}
        if (effects && age>=0 && age<3900) || (!effects && age<1100) {
            let x=load64(p)-load64(cam);let y=load64(p+8)-load64(cam+8);let z=load64(p+16)-load64(cam+16);
            let d=film_dot(cam+72,x,y,z);
            if d>500 {
                let focal=load64(cam+96)*h*256;
                let sx=w*128+film_dot(cam+24,x,y,z)*focal/(d*1000);
                let sy=h*128-film_dot(cam+48,x,y,z)*focal/(d*1000);
                let scale=focal/d;
                let r=scale*126/100+256;
                if effects {r=12*scale;if i<0 {r=2*scale;}if r<4096 {r=4096;}}
                if sx+r>=0 && sy+r>=0 && sx-r<w*256 && sy-r<h*256 {
                    let e=data+count*48;
                    store64(e,sx);store64(e+8,sy);store64(e+16,scale);store64(e+24,age);if i<0 {store64(e+32,-1);}else {store64(e+32,i);}store64(e+40,d);
                    bin_range(tiles,w,h,sx,sy,r,count);
                    count=count+1;
                }
            }
        }
        i=i+1;
    }
    return count;
}
