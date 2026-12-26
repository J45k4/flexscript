import "../../scripts/lib/host.flex";
import "../../libs/video/avc_search.flex";

fn search_noise(p,n,seed) {
    let i=0;
    while i<n {
        seed=seed*6364136223846793005+1442695040888963407;
        store8(p+i,seed>>48);i=i+1;
    }
    return 0;
}

// Generate a shifted source, or independently score it, using the decoder's
// 4x4 interpolator and a scalar SAD over every pixel in the partition.
fn search_oracle(src,ref,w,h,x,y,bw,bh,mv,buf,write) {
    let qx=4*x+avc_mv_dx(mv);let qy=4*y+avc_mv_dy(mv);let sad=0;let j=0;
    while j<bh {
        let i=0;
        while i<bw {
            avc_mc_luma_block(buf,ref,w,h,qx+4*i,qy+4*j);
            let k=0;
            while k<16 {
                let p=src+(y+j+(k>>2))*w+x+i+(k&3);let v=load8(buf+k);
                if write {store8(p,v);}
                let d=load8(p)-v;if d<0 {d= -d;}
                sad=sad+d;k=k+1;
            }
            i=i+4;
        }
        j=j+4;
    }
    return sad;
}
fn search_bits(d) {
    let code=2*d;if d<=0 {code=1-2*d;}
    let n=1;while code>1 {code=code>>1;n=n+2;}
    return n;
}
fn search_bounded(v,limit) {
    if v>limit {return limit;}if v< -limit {return -limit;}return v;
}
fn search_check(src,ref,w,h,x,y,bw,bh,pred,skip,qp,s,buf) {
    store64(s-8,0x76543210);store64(s+8192,0xfedcba98);
    bytes_fill(s,0xa5,8192);
    let v=avce_search(src,ref,w,h,x,y,bw,bh,pred|0xabcd000000001234,skip|0x567800000000ffff,qp,s);
    let dx=avc_mv_dx(v);let dy=avc_mv_dy(v);
    h_assert(v==avc_mv_xy(dx,dy),"motion vector carries flags");
    h_assert(dx>= -256 && dx<=256 && dy>= -128 && dy<=128,"search range");
    let sad=search_oracle(src,ref,w,h,x,y,bw,bh,v,buf,0);
    h_assert(load64(s)==sad,"full luma SAD differs from decoder");
    let bits=search_bits(dx-avc_mv_dx(pred))+search_bits(dy-avc_mv_dy(pred));
    let cost=sad+bits*avce_me_lambda(qp);
    h_assert(load64(s+8)==cost,"MVD cost");
    let i=0;
    while i<3 {
        let seed=0;if !i {seed=pred;}else if i==1 {seed=skip;}
        let sx=search_bounded(avc_mv_dx(seed),256);let sy=search_bounded(avc_mv_dy(seed),128);
        let alt=search_oracle(src,ref,w,h,x,y,bw,bh,avc_mv_xy(sx,sy),buf,0);
        let n=search_bits(sx-avc_mv_dx(pred))+search_bits(sy-avc_mv_dy(pred));
        h_assert(cost<=alt+n*avce_me_lambda(qp),"lost a predictor, skip or zero candidate");
        i=i+1;
    }
    bytes_fill(s,0x3c,8192);
    h_assert(avce_search(src,ref,w,h,x,y,bw,bh,pred,skip,qp,s)==v &&
             load64(s)==sad && load64(s+8)==cost,"dirty scratch or predictor flags");
    h_assert(load64(s-8)==0x76543210 && load64(s+8192)==0xfedcba98,"scratch guards");
    return v;
}

// Shift an entire picture independently of the 4x4 decoder. These pans
// fall between the coarse search points, with no useful starting vector.
fn search_pan(src,ref,w,h,dx,dy,s,buf) {
    let y=0;
    while y<h {
        let row=ref+w*avc_mc_edge(y+dy,h);let x=0;
        while x<w {store8(src+y*w+x,load8(row+avc_mc_edge(x+dx,w)));x=x+1;}
        y=y+1;
    }
    let v=search_check(src,ref,w,h,72,40,16,16,0,0,24,s,buf);
    h_assert(v==avc_mv_xy(4*dx,4*dy) && !load64(s),"recover off-grid pan");
    return 0;
}
fn search_shift(src,ref,w,h,x,y,bw,bh,dx,dy,pred,skip,s,buf) {
    let want=avc_mv_xy(dx,dy);
    search_oracle(src,ref,w,h,x,y,bw,bh,want,buf,1);
    let v=search_check(src,ref,w,h,x,y,bw,bh,pred,skip,18,s,buf);
    if v!=want || load64(s) {
        h_print(2,h_cat3("expected ",h_int(dx),h_cat(" ",h_int(dy))));
        h_print(2,h_cat3(" got ",h_int(avc_mv_dx(v)),h_cat(" ",h_int(avc_mv_dy(v)))));
        h_die(h_cat(" SAD ",h_int(load64(s))));
    }
    return 0;
}
// Check even the positions that lose the search or would be pruned.
// In particular, a supplied fractional seed can use the decoder directly,
// so checking just the winner would miss errors in the packed filters.
fn search_phases(src,ref,w,h,x,y,bw,bh,s,buf) {
    avce_search(src,ref,w,h,x,y,bw,bh,0,0,24,s);
    let tile=avce_me_planes(s,0,0);let dy= -3;
    while dy<=3 {
        let dx= -3;
        while dx<=3 {
            store64(s+8,2147483647);
            avce_me_phase(s,tile,0,0,dx,dy);
            let want=search_oracle(src,ref,w,h,x,y,bw,bh,avc_mv_xy(dx,dy),buf,0);
            h_assert(load64(s)==want,"packed quarter-sample interpolation");
            dx=dx+1;
        }
        dy=dy+1;
    }
    return 0;
}
fn search_edges(src,ref,s,buf) {
    // A one-macroblock surface has no interior filter position for this block.
    search_shift(src,ref,16,16,0,0,16,16,-7,11,0,avc_mv_xy(-7,11),s,buf);
    let w=48;let h=32;let shape=0;
    while shape<4 {
        let bw=8+8*(shape&1);let bh=8+8*(shape>>1);let corner=0;
        while corner<4 {
            let x=(w-bw)*(corner&1);let y=(h-bh)*(corner>>1);
            search_phases(src,ref,w,h,x,y,bw,bh,s,buf);
            search_shift(src,ref,w,h,x,y,bw,bh,24*(x!=0)-12,16*(y!=0)-8,0,0,s,buf);
            let i=0;
            while i<16 {
                let dx=(i&3)-4;let dy=(i>>2)-4;
                if x {dx= -dx;}if y {dy= -dy;}
                let mv=avc_mv_xy(dx,dy);
                search_shift(src,ref,w,h,x,y,bw,bh,dx,dy,mv,0,s,buf);
                i=i+1;
            }
            corner=corner+1;
        }
        shape=shape+1;
    }
    return 0;
}
fn search_cost(src,ref,s,buf) {
    let w=32;let h=16;
    h_assert(avce_me_lambda(0)==1 && avce_me_lambda(18)==2 && avce_me_lambda(25)==4 &&
             avce_me_lambda(26)==5 && avce_me_lambda(51)==91,"QP-dependent MVD weight");
    bytes_fill(src,255,w*h);bytes_fill(ref,0,w*h);
    let pred=avc_mv_xy(-253,125);
    h_assert(search_check(src,ref,w,h,0,0,16,16,pred,0,51,s,buf)==pred &&
             load64(s)==65280,"maximum SAD and predictor tie break");
    let y=0;
    while y<h {bytes_fill(ref+y*w+8,12,24);y=y+1;}
    let mv=avc_mv_xy(4,0);
    search_oracle(src,ref,w,h,0,0,16,16,mv,buf,1);
    h_assert(search_check(src,ref,w,h,0,0,16,16,0,mv,0,s,buf)==mv,"low QP edge");
    h_assert(!search_check(src,ref,w,h,0,0,16,16,0,mv,51,s,buf),"high QP rate penalty");
    return 0;
}
fn main() {
    let w=160;let h=96;let n=w*h;
    let src=h_take(n);let ref=h_take(n);let s=h_take(8208)+8;let buf=h_take(512);
    search_noise(ref,n,87);
    search_pan(src,ref,w,h,37,-19,s,buf);search_pan(src,ref,w,h,-53,13,s,buf);
    search_phases(src,ref,w,h,72,40,16,16,s,buf);
    search_shift(src,ref,w,h,72,40,16,16,-12,8,0,0,s,buf);
    search_shift(src,ref,w,h,72,40,8,16,16,-4,0,0,s,buf);
    search_shift(src,ref,w,h,72,40,16,8,256,-128,0,0,s,buf);
    search_shift(src,ref,w,h,72,40,8,8,-256,128,0,0,s,buf);
    search_shift(src,ref,w,h,72,40,16,16,179,-67,avc_mv_xy(176,-64),0,s,buf);
    search_shift(src,ref,w,h,72,40,8,8,-143,87,0,avc_mv_xy(-143,87),s,buf);
    let i=0;
    while i<16 {
        search_shift(src,ref,w,h,72,40,16,16,(i&3)-2,(i>>2)-2,0,0,s,buf);
        i=i+1;
    }
    search_edges(src,ref,s,buf);
    // Unrelated pictures force nonzero SAD, fractional refinement and
    // clipping of out-of-range predictors at all four picture edges.
    search_noise(src,n,797);i=0;
    while i<104 {
        let bw=8+8*(i&1);let bh=8+8*((i>>1)&1);
        let x=(w-bw)*((i>>2)&1);let y=(h-bh)*((i>>3)&1);
        if i>=52 {x=(17*i)%(w-bw);y=(53*i)%(h-bh);}
        let pred=avc_mv_xy(71*i-209,63-37*i);let skip=avc_mv_xy(31-i,2*i-13);
        search_check(src,ref,w,h,x,y,bw,bh,pred,skip,i%52,s,buf);
        i=i+1;
    }
    search_cost(src,ref,s,buf);
    h_print(1,"AVC integer and fractional motion search passed\n");
    return 0;
}
