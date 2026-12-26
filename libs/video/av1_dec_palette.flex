// AV1 palette prediction. Section 9 default size and index CDFs in
// Y, UV order. Five colour contexts per palette size from 2 through 8.
fn av1d_palette_cdfs(p) {
    p=av1t_rows(p,7,"7952 13000 18149 21478 25527 29241 7139 11421 16195 19544 23666 28073 7788 12741 17325 20500 24315 28530 8271 14064 18246 21564 25071 28533 12725 19180 21863 24839 27535 30120 9711 14888 16923 21052 25661 27875 14940 20797 21678 24186 27033 28999");
    p=av1t_rows(p,7,"8713 19979 27128 29609 31331 32272 5839 15573 23581 26947 29848 31700 4426 11260 17999 21483 25863 29430 3228 9464 14993 18089 22523 27420 3768 8886 13091 17852 22495 27207 2464 8451 12861 21632 25525 28555 1269 5435 10433 18963 21700 25865");
    p=av1t_rows(p,2,"28710 16384 10553 27036 31603");
    p=av1t_rows(p,3,"27877 30490 11532 25697 6544 30234 23018 28072 31915 32385");
    p=av1t_rows(p,4,"25572 28046 30045 9478 21590 27256 7248 26837 29824 19167 24486 28349 31400 31825 32250");
    p=av1t_rows(p,5,"24779 26955 28576 30282 8669 20364 24073 28093 4255 27565 29377 31067 19864 23674 26716 29530 31646 31893 32147 32426");
    p=av1t_rows(p,6,"23132 25407 26970 28435 30073 7443 17242 20717 24762 27982 6300 24862 26944 28784 30671 18916 22895 25267 27435 29652 31270 31550 31808 32059 32353");
    p=av1t_rows(p,7,"23105 25199 26464 27684 28931 30318 6950 15447 18952 22681 25567 28563 7560 23474 25490 27203 28921 30708 18544 22373 24457 26195 28119 30045 31198 31451 31670 31882 32123 32391");
    p=av1t_rows(p,8,"21689 23883 25163 26352 27506 28827 30195 6892 15385 17840 21606 24287 26753 29204 5651 23182 25042 26518 27982 29392 30900 19349 22578 24418 25994 27524 29031 30448 31028 31270 31504 31705 31927 32153 32392");
    p=av1t_rows(p,2,"29089 16384 8713 29257 31610");
    p=av1t_rows(p,3,"25257 29145 12287 27293 7033 27960 20145 25405 30608 31639");
    p=av1t_rows(p,4,"24210 27175 29903 9888 22386 27214 5901 26053 29293 18318 22152 28333 30459 31136 31926");
    p=av1t_rows(p,5,"22980 25479 27781 29986 8413 21408 24859 28874 2257 29449 30594 31598 19189 21202 25915 28620 31844 32044 32281 32518");
    p=av1t_rows(p,6,"22217 24567 26637 28683 30548 7307 16406 19636 24632 28424 4441 25064 26879 28942 30919 17210 20528 23319 26750 29582 30674 30953 31396 31735 32207");
    p=av1t_rows(p,7,"21239 23168 25044 26962 28705 30506 6545 15012 18004 21817 25503 28701 3448 26295 27437 28704 30126 31442 15889 18323 21704 24698 26976 29690 30988 31204 31479 31734 31983 32325");
    p=av1t_rows(p,8,"21442 23288 24758 26246 27649 28980 30563 5863 14933 17552 20668 23683 26411 29273 3415 25810 26877 27990 29223 30394 31618 17965 20084 22232 23974 26274 28402 30390 31190 31329 31516 31679 31825 32026 32322");
    return 1;
}
// Counts and sorted Y/U values occupy 18 bytes per available 4x4
// neighbour. Only the current bottom and right edges need to persist.
fn av1d_palette_top(d,x) {return d+1343488+18*(x>>2);}
fn av1d_palette_left(d,y) {return d+1417216+18*(y>>2);}
fn av1d_palette_cache(d,uv,colors,n,x,y) {
    let a=av1d_palette_top(d,x);let l=av1d_palette_left(d,y);
    let an=0;let ln=0;
    if y&63 {an=load8(a+uv);}
    if x>av1d_x0(d) {ln=load8(l+uv);}
    a=a+2+8*uv;l=l+2+8*uv;
    let prev=-1;let i=0;
    while i<n && (an || ln) {
        let v=0;
        if !ln || (an && load8(a)<load8(l)) {v=load8(a);a=a+1;an=an-1;}
        else {v=load8(l);l=l+1;ln=ln-1;}
        if v!=prev && av1d_bool(d,16384) {store8(colors+i,v);i=i+1;}
        prev=v;
    }
    return i;
}
fn av1d_palette_colors(d,b,uv,size_ctx,x,y) {
    let n=2+av1d_symbol(d,AV1D_PALETTE_SIZE+448*uv+64*size_ctx,7);
    store8(b+72+uv,n);
    let colors=b+74+8*uv;let i=av1d_palette_cache(d,uv,colors,n,x,y);
    if i<n {store8(colors+i,av1d_literal(d,8));i=i+1;}
    if i<n {
        let bits=5+av1d_literal(d,2);
        while i<n {
            let v=vid_min(255,load8(colors+i-1)+av1d_literal(d,bits)+1-uv);
            store8(colors+i,v);i=i+1;
            let left=255+uv-v;
            if left<=1 {bits=0;}else {bits=vid_min(bits,av1d_ceil_log(left));}
        }
    }
    i=1;
    while i<n {
        let j=i;let v=load8(colors+i);
        while j && load8(colors+j-1)>v {store8(colors+j,load8(colors+j-1));j=j-1;}
        store8(colors+j,v);i=i+1;
    }
    if uv {
        colors=colors+8;
        if av1d_bool(d,16384) {
            let bits=4+av1d_literal(d,2);store8(colors,av1d_literal(d,8));i=1;
            while i<n {
                let v=av1d_literal(d,bits);if v && av1d_bool(d,16384) {v=-v;}
                store8(colors+i,(load8(colors+i-1)+v)&255);i=i+1;
            }
        }else {i=0;while i<n {store8(colors+i,av1d_literal(d,8));i=i+1;}}
    }
    return !av1d_error(d);
}
fn av1d_palette_mode(d,b,w,h) {
    let x=load64(b+40);let y=load64(b+48);
    let size_ctx=word_high_bit(w)+word_high_bit(h)-6;
    if !load8(b+3) {
        let ctx=(y>av1d_y0(d) && load8(av1d_palette_top(d,x))>0);
        ctx=ctx+(x>av1d_x0(d) && load8(av1d_palette_left(d,y))>0);
        if av1d_symbol(d,AV1D_PALETTE_Y+72*size_ctx+24*ctx,2) &&
           !av1d_palette_colors(d,b,0,size_ctx,x,y) {return 0;}
    }
    if load8(b+17) && !load8(b+16) &&
       av1d_symbol(d,AV1D_PALETTE_UV+24*(load8(b+72)>0),2) {
        return av1d_palette_colors(d,b,1,size_ctx,x,y);
    }
    return !av1d_error(d);
}

// Equivalent to sorting the palette by 2*left + 2*above + corner
// matches (stable for ties). At most three colours have a nonzero score.
fn av1d_palette_index(d,off,n,p,x,y,stride) {
    let a=0;let b=8;let c=8;let ctx=0;
    if !y {a=load8(p-1);}
    else if !x {a=load8(p-stride);}
    else {
        let up=load8(p-stride);let left=load8(p-1);let ul=load8(p-stride-1);
        if up==left {
            a=up;ctx=4;if a!=ul {b=ul;ctx=3;}
        }else if ul==up || ul==left {
            a=ul;b=up+left-ul;ctx=2;
        }else {a=vid_min(up,left);b=av1d_max(up,left);c=ul;ctx=1;}
    }
    let rank=av1d_symbol(d,off+8*(n+1)*ctx,n);
    if !rank {return a;}
    if rank==1 && b<8 {return b;}
    if rank==2 && c<8 {return c;}
    rank=rank-1-(b<8)-(c<8);
    let i=0;
    while i<n {
        if i!=a && i!=b && i!=c {
            if !rank {return i;}rank=rank-1;
        }
        i=i+1;
    }
    return av1d_fail(d);
}
fn av1d_palette_map(d,uv,n,w,h,nx,ny) {
    let map=d+237568+4096*uv;
    store8(map,av1d_range_ns(d,n));
    let off=AV1D_PALETTE_COLOR+1680*uv+20*(n-2)*(n+3);
    let k=1;
    while k<nx+ny-1 {
        let x=vid_min(k,nx-1);let stop=av1d_max(0,k-ny+1);
        while x>=stop {
            let y=k-x;let p=map+y*w+x;
            store8(p,av1d_palette_index(d,off,n,p,x,y,w));x=x-1;
        }
        if av1d_error(d) {return 0;}
        k=k+1;
    }
    let j=0;
    while j<ny {bytes_fill(map+nx,load8(map+nx-1),w-nx);map=map+w;j=j+1;}
    while j<h {bytes_copy(map,map-w,w);map=map+w;j=j+1;}
    return !av1d_error(d);
}
fn av1d_palette_tokens(d,b,x,y,w,h) {
    let nx=vid_min(w,av1d_cols(d)-x);let ny=vid_min(h,av1d_rows(d)-y);
    if load8(b+72) && !av1d_palette_map(d,0,load8(b+72),w,h,nx,ny) {return 0;}
    if load8(b+73) && !av1d_palette_map(d,1,load8(b+73),av1d_max(4,w>>1),av1d_max(4,h>>1),
                                      av1d_max(4,nx>>1),av1d_max(4,ny>>1)) {return 0;}
    let i=0;let count=2;if load8(b+72) || load8(b+73) {count=18;}
    while i<w {bytes_copy(av1d_palette_top(d,x+i),b+72,count);i=i+4;}
    i=0;while i<h {bytes_copy(av1d_palette_left(d,y+i),b+72,count);i=i+4;}
    return 1;
}
fn av1d_palette_predict(d,b,c,x,y,w,h,dst,stride) {
    let uv=c!=0;let width=av1d_max(4,load8(b)>>uv);
    let dx=x-((load64(b+40)>>uv)&(-4));let dy=y-((load64(b+48)>>uv)&(-4));
    let map=d+237568+4096*uv+dy*width+dx;
    let colors=b+74+8*c;let j=0;
    while j<h {
        let i=0;
        while i<w {store8(dst+i,load8(colors+load8(map+i)));i=i+1;}
        map=map+width;dst=dst+stride;j=j+1;
    }
    return 1;
}
