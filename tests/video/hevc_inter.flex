import "../../scripts/lib/host.flex";
import "../../libs/video/hevc_inter.flex";

// Supply individual CABAC decisions to check syntax order independently of
// the arithmetic decoder. A context-coded bit has its two-digit ID in front
// of it. Bypass bits are written as ordinary binary strings.
fn inter_script(b,s) {store64(b,s);store64(b+24,0);return 0;}
fn hevc_bin(b,ctx) {
    let p=load64(b);
    if hevc_error(b) || !load8(p) {return hevc_fail(b);}
    if ctx>=0 {
        h_assert(ctx==10*(load8(p)-48)+load8(p+1)-48,"inter CABAC context");
        p=p+2;
    }
    let bit=load8(p)-48;
    h_assert(bit==0 || bit==1,"script syntax");
    p=p+1;if load8(p)==32 {p=p+1;}
    store64(b,p);return bit;
}
fn hevc_bypass(b) {return hevc_bin(b,-1);}
fn hevc_bypass_n(b,n) {
    let v=0;
    while n {v=2*v+hevc_bypass(b);n=n-1;}
    return v;
}
fn inter_state() {
    let b=alloc(HEVC_STATE_BYTES);
    store64(b+48,64);store64(b+56,64);store64(b+64,10);store64(b+72,6);
    store64(b+456,2);store64(b+496,b+1024);store64(b+504,alloc(2048));store64(b+528,4096);
    store64(b+568,4);store64(b+608,4);store64(b+616,3);store64(b+656,5);
    let i=0;
    while i<6 {
        let pic=alloc(16384);let p=b+1024+32*i;
        store64(p,pic);
        let j=0;
        while j<4096 {store64(pic+12288+j,2147483647);j=j+8;}
        i=i+1;
    }
    // POC 4, L0 = [2,0,-2,2], L1 = [8,6,2].
    i=0;
    while i<3 {
        let p=b+1056+32*i;
        store64(hevc_ref(b,0,i),p);store64(p+8,2-2*i);i=i+1;
    }
    store64(hevc_ref(b,0,3),b+1056);
    store64(hevc_ref(b,1,0),b+1152);store64(b+1160,8);
    store64(hevc_ref(b,1,1),b+1184);store64(b+1192,6);
    store64(hevc_ref(b,1,2),b+1056);
    return b;
}
fn inter_shapes() {
    let b=inter_state();store64(b+576,1);store64(b+656,1);
    let part=0;
    while part<8 {
        let x=(part&3)*16;let y=(part>>2)*16;
        let sx=16;let sy=16;
        if part==1 || part==3 {sy=8;}if part==2 || part==3 {sx=8;}
        if part==4 {sy=4;}if part==5 {sy=12;}
        if part==6 {sx=4;}if part==7 {sx=12;}
        let s="201 201";if !part {s="201";}if part==3 {s="201 201 201 201";}
        inter_script(b,s);
        store8(hevc_meta(b,x,y)+2,64);
        h_assert(hevc_inter(b,x,y,4,part,0)==1+(!part) && !load8(load64(b)),"partition bins");
        let j=0;
        while j<16 {
            let i=0;
            while i<16 {
                let m=hevc_meta(b,x+i,y+j);
                let expected=(!i || i==sx)+2*(!j || j==sy)+64*(!i && !j);
                h_assert(load8(m+2)==expected,"PU edges");
                h_assert(load8(m+6)==1 && !load8(m+7) && load64(hevc_mv(b,x+i,y+j))==2,"MV fill");
                i=i+4;
            }
            j=j+4;
        }
        part=part+1;
    }
    inter_script(b,"");
    h_assert(hevc_inter(b,0,32,4,0,1)==2,"skip infers merge");
    return 0;
}
fn inter_candidates() {
    let b=inter_state();let a=hevc_ip_pack(0,-16,11);let d=hevc_ip_pack(0,7,-9);
    let dup=hevc_ip_pack(3,-16,11);
    hevc_ip_store(b,12,28,4,4,a,0);
    hevc_ip_store(b,28,12,4,4,a,0);
    hevc_ip_store(b,32,12,4,4,dup,0);
    hevc_ip_store(b,12,32,4,4,0,d);
    hevc_ip_store(b,12,12,4,4,a,0);
    let q=hevc_ip_merge(b,16,16,16,16,4,0,0,1);
    h_assert(load64(q)==dup && !load64(q+8),"distinct indices with equal POC");
    q=hevc_ip_merge(b,16,16,16,16,4,0,0,3);
    h_assert(load64(q)==a && load64(q+8)==d,"combined merge candidate");
    hevc_ip_store(b,12,32,4,4,hevc_ip_pack(1,11,19),0);
    hevc_ip_store(b,12,28,4,4,0,hevc_ip_pack(2,-3,2));
    hevc_ip_store(b,32,12,4,4,hevc_ip_pack(1,-11,19),0);
    h_assert(hevc_ip_amvp(b,16,16,16,16,0,0,0)==hevc_ip_pack(0,-3,2),"opposite-list match");
    h_assert(hevc_ip_amvp(b,16,16,16,16,0,0,1)==a,"second spatial MVP");
    hevc_ip_store(b,12,32,4,4,0,0);
    h_assert(hevc_ip_amvp(b,16,16,16,16,0,0,1)==a,"A1 alone disables upper scaling");
    hevc_ip_store(b,12,28,4,4,0,0);
    h_assert(hevc_ip_amvp(b,16,16,16,16,0,0,0)==a,"exact upper MVP");
    h_assert(hevc_ip_amvp(b,16,16,16,16,0,0,1)==hevc_ip_pack(0,-5,9),"scaled upper MVP");
    store64(b+624,1);store64(b+632,1);
    let br=hevc_ref_mv(b,1,0,32,32);let center=hevc_ref_mv(b,1,0,16,16);
    store64(br,hevc_ip_field(b,0,hevc_ip_pack(1,12,-19)));
    store64(br+8,hevc_ip_field(b,1,hevc_ip_pack(1,60,8)));
    store64(center+8,hevc_ip_field(b,1,hevc_ip_pack(1,7,-3)));
    h_assert(hevc_ip_temporal(b,16,16,16,16,0,0)==hevc_ip_pack(0,3,-5),"C0 scaling");
    h_assert(hevc_ip_temporal(b,16,16,16,16,1,0)==hevc_ip_pack(0,-6,9),"C0 reverse direction");
    store64(b+72,5);
    h_assert(hevc_ip_temporal(b,16,16,16,16,0,0)==hevc_ip_pack(0,7,-3),"C1 across CTB row");
    return 0;
}
fn inter_explicit() {
    let b=inter_state();store64(b+648,1);store64(b+664,1);store64(b+672,2);store64(b+680,2);
    let c=0;
    while c<3 {
        let a=hevc_ref(b,0,3)+8+c*16;let d=hevc_ref(b,1,1)+8+c*16;
        store64(a,3);store64(a+8,-4);store64(d,5);store64(d+8,8);
        let i=0;
        while i<hevc_stride(b,c)*hevc_stride(b,c) {
            hevc_put16(hevc_ref_dst(b,0,3,c,0,0)+2*i,160);
            hevc_put16(hevc_ref_dst(b,1,1,c,0,0)+2*i,300);i=i+1;
        }
        c=c+1;
    }
    // B, L0[3] MVD (-5,3), L1[1] zero MVD inferred, both MVP flags present.
    inter_script(b,"200 241 271 281 1 311 311 331 331 10011 010 350 291 300 351");
    h_assert(hevc_inter(b,0,0,4,0,0)==1 && !load8(load64(b)),"bi syntax");
    let p=hevc_mv(b,12,12);
    h_assert(hevc_ip_x(load64(p))== -5 && hevc_ip_y(load64(p))==3 && load64(p+8)==6,"MVD and references");
    c=0;
    while c<3 {h_assert(hevc_get16(hevc_dst(b,c,1,1))==250,"weighted bi prediction");c=c+1;}
    // 8x4 cannot use bi prediction. First PU is L1 only, so mvd_l1_zero
    // cannot suppress MVD syntax. Second PU merges the bi neighbour as L0.
    inter_script(b,"200 261 291 300 310 310 350 201 210");
    h_assert(hevc_inter(b,16,0,3,1,0)==1 && !load8(load64(b)),"8x4 syntax");
    h_assert(hevc_get16(hevc_dst(b,0,16,0))==383 && hevc_get16(hevc_dst(b,0,16,4))==116,"weighted uni");
    inter_script(b,"200 241 270 311 310 331 111111111111111");
    h_assert(!hevc_inter(b,32,0,4,0,0) && hevc_error(b),"oversized MVD");
    inter_script(b,"200 241 270 311");
    h_assert(!hevc_inter(b,32,0,4,0,0) && hevc_error(b),"truncated MVD");
    return 0;
}
fn inter_fractional(b,c,expected) {
    let src=hevc_ref_dst(b,0,0,c,0,0);let n=hevc_stride(b,c);
    let j=0;
    while j<n*n {
        hevc_put16(src+2*j,(173*j*j+107*j+(j>>2)*113+129)&1023);
        j=j+1;
    }
    hevc_ip_predict(b,c,0,0,4,4,hevc_ip_pack(0,-3,5),0);
    let row=h_unhex(expected);j=0;
    while j<4 {
        h_assert(bytes_common_prefix(hevc_dst(b,c,0,j),row+8*j,8)==8,"fractional border prediction");
        j=j+1;
    }
    return 0;
}
fn main() {
    inter_shapes();inter_candidates();inter_explicit();
    let b=inter_state();
    inter_fractional(b,0,"0002e4015602bc0200009a0019024f01cb02e5021b028801450319032a031703");
    inter_fractional(b,1,"ec005e01fb01da02f501bf01f8021e0258036b023502ca022d01d901ef01e102");
    return 0;
}
