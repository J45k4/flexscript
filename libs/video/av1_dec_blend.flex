// Inter-intra and compound wedge blending, sections 7.11.3.11–14.
fn av1d_blend_cdfs(p) {
    p=av1t_rows(p,4,"1875 11082 27332 2473 9996 26388 4238 11537 25926");
    p=av1t_rows(p,2,"20036 24957 26704 27530 29564 29444 26872");
    p=av1t_rows(p,16,"2438 4440 6599 8663 11005 12874 15751 18094 20359 22362 24127 25702 27752 29450 31171");
    p=av1t_rows(p,16,"806 3266 6005 6738 7218 7367 7771 14588 16323 17367 18452 19422 22839 26127 29629");
    p=av1t_rows(p,16,"2779 3738 4683 7213 7775 8017 8655 14357 17939 21332 24520 27470 29456 30529 31656");
    p=av1t_rows(p,16,"1684 3625 5675 7108 9302 11274 14429 17144 19163 20961 22884 24471 26719 28714 30877");
    p=av1t_rows(p,16,"1142 3491 6277 7314 8089 8355 9023 13624 15369 16730 18114 19313 22521 26012 29550");
    p=av1t_rows(p,16,"2742 4195 5727 8035 8980 9336 10146 14124 17270 20533 23434 25972 27944 29570 31416");
    p=av1t_rows(p,16,"1727 3948 6101 7796 9841 12344 15766 18944 20638 22038 23963 25311 26988 28766 31012");
    p=av1t_rows(p,16,"154 987 1925 2051 2088 2111 2151 23033 23703 24284 24985 25684 27259 28883 30911");
    p=av1t_rows(p,16,"1135 1322 1493 2635 2696 2737 2770 21016 22935 25057 27251 29173 30089 30960 31933");
    return 1;
}
fn av1d_weight_byte(p,i) {return 10*load8(p+3*i)+load8(p+3*i+1)-528;}
fn av1d_intra_weight(i) {
    return av1d_weight_byte("60 58 56 54 52 50 48 47 45 44 42 41 39 38 37 35 34 33 32 31 30 29 28 27 26 25 24 23 22 22 21 20 19 19 18 18 17 16 16 15 15 14 14 13 13 12 12 12 11 11 10 10 10 09 09 09 08 08 08 08 07 07 07 07 06 06 06 06 06 05 05 05 05 05 04 04 04 04 04 04 04 04 03 03 03 03 03 03 03 03 03 02 02 02 02 02 02 02 02 02 02 02 02 02 02 02 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01 01",i);
}
fn av1d_wedge_index(d,size) {
    let idx=size-3;if size>=18 {idx=size-11;}
    return av1d_symbol(d,AV1D_WEDGE_INDEX+136*idx,16);
}
fn av1d_wedge_value(dir,x,y) {
    if dir<2 {
        let i=x;if !dir {i=y;}
        if i<29 {return 0;}if i>34 {return 64;}
        return av1d_weight_byte("02 07 21 43 57 62",i-29);
    }
    if dir==2 || dir==5 {let t=x;x=y;y=t;}
    if dir>=4 {x=63-x;}
    let i=x-16+((y+1)>>1);let v=0;
    if i>35 {v=64;}
    else if i>=28 {
        if y&1 {v=av1d_weight_byte("01 02 06 18 37 53 60 63",i-28);}
        else {v=av1d_weight_byte("01 04 11 27 46 58 62 63",i-28);}
    }
    if dir>=4 {return 64-v;}return v;
}
fn av1d_wedge_mask(mask,w,h,index,sign) {
    // Each codebook triplet is direction, horizontal and vertical offset
    // in eighths of the current block dimensions.
    let book="244344444544042046124164242246542546324364424464";
    if h>w {book="244344444544042044046144242246542546324364424464";}
    else if w>h {book="244344444544124144164044242246542546324364424464";}
    let p=book+3*index;let dir=load8(p)-48;
    let dx=32-((load8(p+1)-48)*w>>3);let dy=32-((load8(p+2)-48)*h>>3);
    let sum=0;let j=0;
    while j<h {
        let i=0;
        while i<w {
            let v=av1d_wedge_value(dir,dx+i,dy+j);store8(mask+j*w+i,v);
            if !i || !j {sum=sum+v;}i=i+1;
        }
        j=j+1;
    }
    let count=w+h-1;
    if ((sum+count/2)/count<32)!=sign {
        let i=0;
        while i<w*h {store8(mask+i,64-load8(mask+i));i=i+1;}
    }
    return 1;
}
fn av1d_mask_sample(mask,w,x,y,uv) {
    if !uv {return load8(mask+y*w+x);}
    let p=mask+2*(y*w+x);
    return (load8(p)+load8(p+1)+load8(p+w)+load8(p+w+1)+2)>>2;
}
fn av1d_interintra_mode(d,b,size) {
    let group=av1d_size_group(b)-1;
    if !av1d_symbol(d,AV1D_INTER_INTRA+24*group,2) {return 1;}
    store8(b+3,8);store8(b+23,1+av1d_symbol(d,AV1D_II_MODE+40*group,4));
    if av1d_symbol(d,AV1D_WEDGE_II+24*(size-3),2) {store8(b+98,1+av1d_wedge_index(d,size));}
    return !av1d_error(d);
}
fn av1d_blend_intra(d,b,c,x,y,w,h) {
    let uv=c!=0;let saved=d+8192;let stride=av1d_stride(d,c);
    x=x>>uv;y=y>>uv;w=w>>uv;h=h>>uv;
    let dst=av1d_dst(d,c,x,y);let j=0;
    while j<h {bytes_copy(saved+j*w,dst+j*stride,w);j=j+1;}
    let mode=load8(b+23)-1;let pred=mode;if mode==3 {pred=9;}
    store8(b+3,pred);store8(b+16,pred);store8(b+19+uv,3);
    if !av1d_predict(d,b,c,x,y,w,h) {return 0;}
    store8(b+3,8);
    let mask=d+237568;let scale=128/av1d_max(w,h);j=0;
    if !uv && load8(b+98) {av1d_wedge_mask(mask,w,h,load8(b+98)-1,0);}
    while j<h {
        let i=0;
        while i<w {
            let a=32;
            if load8(b+98) {a=av1d_mask_sample(mask,load8(b),i,j,uv);}
            else if mode==1 {a=av1d_intra_weight(j*scale);}
            else if mode==2 {a=av1d_intra_weight(i*scale);}
            else if mode==3 {a=av1d_intra_weight(vid_min(i,j)*scale);}
            store8(dst+i,(a*load8(dst+i)+(64-a)*load8(saved+i)+32)>>6);i=i+1;
        }
        j=j+1;dst=dst+stride;saved=saved+w;
    }
    return 1;
}
