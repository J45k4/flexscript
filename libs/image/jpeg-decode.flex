import "jpeg-scan.flex";
import "jpeg-color.flex";

// Decoder layout, in bytes. At 0..48 are cursor, end, reservoir, bit count,
// short-read flag, restart interval and EOB run. At 56..120 are width,
// height, max H/V, frame component count, progressive, Adobe transform + 1,
// JFIF and image context. The current scan has four component pointers at
// 128, then Ns, Ss, Se, Ah, Al at 160..192. 200..224 hold output row pointers.
// 232 records whether tables are present. The IDCT scratch block starts at
// 320. Huffman tables start at 6144.
//
// A component contains id, H/V, quantizer id, unpadded width/height, block
// columns/rows, data/size, DC/AC Huffman tables and DC predictor at 0..96.
// The mask at 104 records spectral indices with any nonzero AC coefficient.
// At 128 it tracks the last transmitted bit plane of each coefficient.
// The quantizer at 192 is captured on first use, as DQTs can change per scan.
fn jpeg_component(d,i) {return d+1024+i*768;}
fn jpeg_huffman(d,ac,id) {return d+6144+(ac*4+id)*2560;}
fn jpeg_find_component(d,id) {
    let i=0;
    while i<load64(d+88) {
        let t=jpeg_component(d,i);
        if load64(t)==id {return t;}
        i=i+1;
    }
    return 0;
}
fn jpeg_marker(d) {
    let p=load64(d);let end=load64(d+8);
    if p>=end || load8(p)!=255 {return 0;}
    while p<end && load8(p)==255 {p=p+1;}
    if p>=end {return 0;}
    store64(d,p+1);
    return load8(p);
}
fn jpeg_dqt(d,p,end) {
    if p==end {return 0;}
    while p<end {
        let info=load8(p);p=p+1;
        let size=1+(info>>4);let id=info&15;
        if id>3 || size>2 || end-p<64*size {return 0;}
        let q=jpeg_quant(d,id);let i=0;
        while i<64 {
            let value=load8(p);
            if size==2 {value=im_be16(p);}
            if !value {return 0;}
            store64(q+i*8,value);
            p=p+size;i=i+1;
        }
    }
    return 1;
}
fn jpeg_dht(d,p,end) {
    if p==end {return 0;}
    while p<end {
        if end-p<17 {return 0;}
        let info=load8(p);
        if (info&0xec)!=0 {return 0;}
        let t=jpeg_huffman(d,info>>4,info&15);
        bytes_fill(t+512,0,2048);
        let first=p+17;let symbols=first;let code=0;let len=1;
        while len<=16 {
            let n=load8(p+len);
            // JPEG reserves the all-ones code for padding. Reject an
            // oversubscribed tree before indexing the eight-bit prefix table.
            if code+n>=(1<<len) || n>end-symbols || symbols-first+n>256 {return 0;}
            store64(t+len*8,code+n);
            store64(t+128+len*8,symbols-code);
            if len<=8 {
                let i=0;
                while i<n {
                    let entry=(len<<8)|load8(symbols+i);
                    let j=(code+i)<<(8-len);let stop=j+(1<<(8-len));
                    while j<stop {store64(t+512+j*8,entry);j=j+1;}
                    i=i+1;
                }
            }
            symbols=symbols+n;code=(code+n)*2;len=len+1;
        }
        if symbols==first {return 0;}
        store64(t,symbols-first);
        p=symbols;
    }
    store64(d+232,1);
    return 1;
}
// Some motion JPEG cameras omit DHTs entirely and use the Annex K defaults.
// Keep their symbols in the gap between each table's length data and prefix
// lookup. Explicit DHTs always take precedence, including malformed ones.
fn jpeg_default_dht(d) {
    let i=0;
    while i<4 {
        let id=i>>1;let ac=i&1;let t=jpeg_huffman(d,ac,id);
        let p=t+264;let end=jpeg_huffman_segment(p,id,ac,t+512);
        if !jpeg_dht(d,p+4,end) {return 0;}
        i=i+1;
    }
    return 1;
}
fn jpeg_frame(d,p,end,progressive) {
    if load64(d+88) || end-p<6 {return 0;}
    if load8(p)!=8 {return im_fail(load64(d+120),"JPEG requires 8-bit samples");}
    let h=im_be16(p+1);let w=im_be16(p+3);let count=load8(p+5);
    if !im_valid(w,h) {return im_fail(load64(d+120),"Invalid JPEG dimensions");}
    if (count!=1 && count!=3 && count!=4) || end-p!=6+count*3 {return 0;}
    store64(d+56,w);store64(d+64,h);store64(d+96,progressive);
    p=p+6;
    let i=0;let max_h=0;let max_v=0;
    while i<count {
        let id=load8(p);let x=load8(p+1)>>4;let y=load8(p+1)&15;let q=load8(p+2);
        if !x || !y || x>4 || y>4 || q>3 || jpeg_find_component(d,id) {return 0;}
        if x>max_h {max_h=x;}
        if y>max_v {max_v=y;}
        let t=jpeg_component(d,i);
        store64(t,id);store64(t+8,x);store64(t+16,y);store64(t+24,q);
        bytes_fill(t+128,255,64);
        i=i+1;store64(d+88,i);p=p+3;
    }
    store64(d+72,max_h);store64(d+80,max_v);
    i=0;
    while i<count {
        let t=jpeg_component(d,i);
        let cw=(w*load64(t+8)+max_h-1)/max_h;
        let ch=(h*load64(t+16)+max_v-1)/max_v;
        store64(t+32,cw);store64(t+40,ch);
        store64(t+48,(cw+7)>>3);store64(t+56,(ch+7)>>3);
        i=i+1;
    }
    return 1;
}
fn jpeg_start_channel(d,t) {
    let q=jpeg_quant(d,load64(t+24));
    if !load64(q) {return 0;}
    bytes_copy(t+192,q,512);
    // Sequential scans go straight to padded 8-bit planes. Progressive
    // scans need signed 16-bit coefficients until the last refinement.
    let size=load64(t+48)*load64(t+56)*64*(1+load64(d+96));
    let data=alloc(size);
    if data<=0 {return im_fail(load64(d+120),"Cannot allocate JPEG component");}
    store64(t+64,data);store64(t+72,size);
    return 1;
}
fn jpeg_scan(d,p,end) {
    if end-p<6 {return 0;}
    let count=load8(p);let ss=load8(end-3);let se=load8(end-2);
    let ah=load8(end-1)>>4;let al=load8(end-1)&15;
    if !count || count>load64(d+88) || end-p!=4+count*2 {return 0;}
    if load64(d+96) {
        if ss>se || se>63 || (!ss && se) || (ss && count!=1) ||
           ah>13 || al>13 || (ah && ah!=al+1) {return 0;}
    }else if ss || se!=63 || ah || al {return 0;}
    else if !load64(d+232) && !jpeg_default_dht(d) {return 0;}
    store64(d+160,count);store64(d+168,ss);store64(d+176,se);
    store64(d+184,ah);store64(d+192,al);
    let i=0;let units=0;let skip_runs=ss!=0;p=p+1;
    while i<count {
        let t=jpeg_find_component(d,load8(p));
        if !t || (ss && load8(t+128)==255) {return 0;}
        // Each first transmission must cover new coefficients. A refinement
        // must immediately follow the previous bit plane for its whole band.
        let k=ss;let expected=255;
        if ah {expected=ah;}
        while k<=se {
            if load8(t+128+k)!=expected {return 0;}
            if ah && ((load64(t+104)>>k)&1) {skip_runs=0;}
            store8(t+128+k,al);k=k+1;
        }
        let dc=load8(p+1)>>4;let ac=load8(p+1)&15;
        if dc>3 || ac>3 {return 0;}
        let dt=jpeg_huffman(d,0,dc);let at=jpeg_huffman(d,1,ac);
        if (!ss && !ah && !load64(dt)) || (se && !load64(at)) {return 0;}
        if !load64(t+64) && !jpeg_start_channel(d,t) {return 0;}
        store64(t+80,dt);store64(t+88,at);store64(t+96,0);
        store64(d+128+i*8,t);
        units=units+load64(t+8)*load64(t+16);
        i=i+1;p=p+2;
    }
    if count>1 && units>10 {return 0;}
    return jpeg_scan_data(d,skip_runs);
}
fn jpeg_parse(d) {
    let end=load64(d+8);
    while load64(d)<end {
        let marker=jpeg_marker(d);
        if marker==0xd9 {
            if !load64(d+88) {return 0;}
            let i=0;
            while i<load64(d+88) {
                if load8(jpeg_component(d,i)+128)==255 {return 0;}
                i=i+1;
            }
            return jpeg_render(d);
        }
        let p=load64(d);
        if !marker || end-p<2 {return 0;}
        let n=im_be16(p);
        if n<2 || n>end-p {return 0;}
        let next=p+n;store64(d,next);p=p+2;
        if marker==0xdb {
            if !jpeg_dqt(d,p,next) {return 0;}
        }else if marker==0xc4 {
            if !jpeg_dht(d,p,next) {return 0;}
        }else if marker>=0xc0 && marker<=0xc2 {
            if !jpeg_frame(d,p,next,marker==0xc2) {return 0;}
        }else if marker==0xdd {
            if n!=4 {return 0;}
            store64(d+40,im_be16(p));
        }else if marker==0xda {
            if !jpeg_scan(d,p,next) {return 0;}
        }else if marker==0xee && n>=14 && bytes_load32(p)==0x626f6441 && load8(p+4)==101 {
            store64(d+104,1+load8(p+11));
        }else if marker==0xe0 && n>=7 && bytes_load32(p)==0x4649464a && !load8(p+4) {
            store64(d+112,1);
        }else if marker!=0xfe && (marker<0xe0 || marker>0xef) {
            return im_fail(load64(d+120),"Unsupported JPEG marker");
        }
    }
    return 0;
}
