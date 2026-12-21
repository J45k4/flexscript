import "flight-axis.flex";
// Interpolate 10 ms structural snapshots at the shutter sample time.
fn hull_sample(q,u) {return load64(q)+(load64(q+1728*40)-load64(q))*u/10;}
fn project_fragments(cam,src,events,n,data,tiles,w,h) {
    let count=0;let j=0;
    while j<n && count<16384 {
        let e=events+j*48;let id=load64(e+32);let age=load64(e+24);
        let d=load64(e+40);let focal=load64(cam+96)*h*256/1000;
        if id>=0 && d<62000 && age>0 {
            let i=0;let limit=1728;
            if d>26000 {limit=864;}
            while i<limit && count<16384 {
                let life=age-load64(src+i*8);
                if life>=0 {
                    let q=src+1728*8+(age/10*1728+i)*40;let u=age%10;
                    let a=hull_sample(q,u)/1000;let b=hull_sample(q+8,u)/1000;let c=hull_sample(q+16,u)/1000;
                    let x=hull_x(id,a,b,c);let y=hull_y(id,a,b);let z=hull_z(id,a,c);
                    let seed=(i*2617+137)&4095;
                    let size=94+seed/80;if i>=864 {size=30+seed/120;}
                    let depth=d+film_dot(cam+72,x,y,z);
                    if depth>350 {
                        let sx=w*128+((load64(e)-w*128)*d+film_dot(cam+24,x,y,z)*focal)/depth;
                        let sy=h*128+((load64(e+8)-h*128)*d-film_dot(cam+48,x,y,z)*focal)/depth;
                        let r=size*focal/depth;
                        if r>=95 && sx+r>=0 && sy+r>=0 && sx-r<w*256 && sy-r<h*256 {
                            let p=data+count*64;
                            let angle=seed*1534+hull_sample(q+24,u);
                            store64(p,sx);store64(p+8,sy);store64(p+16,r);
                            store64(p+24,cosine(angle));store64(p+32,sine(angle));
                            store64(p+40,sine(hull_sample(q+32,u)+seed*571));
                            store64(p+48,depth);store64(p+56,life*4096+seed);
                            bin_range(tiles,w,h,sx,sy,r,count);
                            count=count+1;
                        }
                    }
                }
                i=i+1;
            }
        }
        j=j+1;
    }
    return count;
}
