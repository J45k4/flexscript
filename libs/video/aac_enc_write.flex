// One bounded, byte-aligned MPEG-4 AAC raw_data_block. All spectral
// tables are shared with the bit counter used in rate control.
import "aac_enc_quant.flex";

fn aace_put(e,value,n) {
    let w=e+61440;let pos=load64(w);
    if n<0 || n>24 || pos+n>6144*load64(e+8) || (value>>n) {
        store64(w+16,1);return 0;
    }
    let bits=(load64(w+8)<<n)|value;
    let p=e+63488+(pos>>3);store64(w,pos+n);
    n=n+(pos&7);
    while n>=8 {n=n-8;store8(p,bits>>n);p=p+1;}
    store64(w+8,bits);return 1;
}
fn aace_code(e,book,symbol) {
    let v=load64(e+1024+2560*book+8*symbol);
    return aace_put(e,v>>8,v&255);
}
fn aace_escape(e,x) {
    let width=word_high_bit(x);let n=2*width-3;
    return aace_put(e,(1<<n)-(2<<width)+x-(1<<width),n);
}
fn aace_spectral(e,q,n,book) {
    let end=q+n;
    let dim=2;let radix=3;let bias=0;
    if book<=4 {dim=4;if book<=2 {bias=1;}}
    else if book<=6 {radix=9;bias=4;}
    else if book<=8 {radix=8;}
    else if book<=10 {radix=13;}
    else {radix=17;}
    while q<end {
        let value=0;let signs=0;let count=0;let j=0;
        while j<dim {
            let x=load64(q+8*j);
            if bias {x=x+bias;}
            else if x {
                signs=2*signs+(x<0);count=count+1;
                x=aace_abs(x);if x>16 {x=16;}
            }
            if x<0 || x>=radix {return 0;}
            value=value*radix+x;j=j+1;
        }
        aace_code(e,book,value);
        if count {aace_put(e,signs,count);}
        // All signs precede both escapes, even for (-16,+16).
        if book==11 {
            let a=aace_abs(load64(q));let b=aace_abs(load64(q+8));
            if a>=16 {aace_escape(e,a);}
            if b>=16 {aace_escape(e,b);}
        }
        q=q+8*dim;
    }
    return 1;
}

fn aace_info(e) {
    let seq=load64(e+56);
    aace_put(e,2*seq+1,4); // reserved bit, window sequence, KBD shape
    if seq==2 {
        aace_put(e,load64(e+152),4);aace_put(e,load64(e+96),7);
    }else {aace_put(e,2*load64(e+152),7);} // prediction absent
    return 0;
}
fn aace_write_sections(e,c,group,max) {
    let width=5-2*(load64(e+56)==2);let escape=(1<<width)-1;
    let b=aace_band(e,c,group*load64(e+80));let i=0;
    while i<max {
        let start=i;let book=load64(b+4096*i+48);
        while i<max && load64(b+4096*i+48)==book {i=i+1;}
        let n=i-start;aace_put(e,book,4);
        while n>=escape {aace_put(e,escape,width);n=n-escape;}
        aace_put(e,n,width);
    }
    return 0;
}
fn aace_ics(e,c) {
    let ch=aace_channel(e,c);let prev=load64(ch+24);
    let max=load64(e+152);let groups=load64(e+88);let bands=load64(e+80);
    aace_put(e,prev,8);
    if load64(e+8)==1 {aace_info(e);}
    let g=0;
    while g<groups {aace_write_sections(e,c,g,max);g=g+1;}
    g=0;
    while g<groups {
        let i=0;
        while i<max {
            let b=aace_band(e,c,g*bands+i);
            if load64(b+48) {
                let sf=load64(b+56);let symbol=60+sf-prev;
                if symbol<0 || symbol>120 {return 0;}
                aace_code(e,0,symbol);prev=sf;
            }
            i=i+1;
        }
        g=g+1;
    }
    let order=load64(ch+40);
    aace_put(e,order!=0,2); // no pulse, tns_data_present
    if order {
        aace_put(e,3,3); // one long filter, four-bit coefficients
        aace_put(e,bands-load64(ch+48),6);aace_put(e,order,5);
        aace_put(e,0,2); // forward, uncompressed
        let j=0;
        while j<order {aace_put(e,load8(ch+64+j),4);j=j+1;}
    }
    aace_put(e,0,1); // gain control absent
    g=0;
    while g<groups {
        let i=0;
        while i<max {
            let b=aace_band(e,c,g*bands+i);let book=load64(b+48);
            if book {
                let pos=load64(b);let n=load64(b+8);
                let q=ch+45056+pos;
                if load64(b+40)==b+256 {bytes_fill(q,0,n);}
                else if aace_quantize(e,ch,pos,n,load64(b+56),0)<0 {return 0;}
                if !aace_spectral(e,q,n,book) {return 0;}
            }
            i=i+1;
        }
        g=g+1;
    }
    return 1;
}
fn aace_packet(e,expected) {
    let w=e+61440;bytes_fill(w,0,24);
    let pair=load64(e+8)==2;
    aace_put(e,pair<<4,7); // ID_SCE or ID_CPE, element tag zero
    if pair {
        aace_put(e,1,1);aace_info(e);
        let mode=load64(e+144);aace_put(e,mode,2);
        if mode==1 {
            let g=0;
            while g<load64(e+88) {
                let i=0;
                while i<load64(e+152) {
                    aace_put(e,load64(aace_band(e,0,g*load64(e+80)+i)+16),1);
                    i=i+1;
                }
                g=g+1;
            }
        }
    }
    if !aace_ics(e,0) || (pair && !aace_ics(e,1)) {return 0;}
    aace_put(e,7,3);aace_put(e,0,(0-load64(w))&7);
    if load64(w+16) || load64(w)!=expected {return 0;}
    return load64(w)>>3;
}
