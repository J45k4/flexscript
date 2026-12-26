// RFC 6386 section 7. A writer holds range, low endpoint, significant bits
// in low (including the 8-bit interval), start, cursor, end and error.
// Retaining at least 24 bits after emitting a byte makes carries infrequent.
fn ivp8e_writer(w,p,end) {
    store64(w,255);store64(w+8,0);store64(w+16,8);
    store64(w+24,p);store64(w+32,p);store64(w+40,end);store64(w+48,0);
    return w;
}
fn ivp8e_byte(w,v) {
    let p=load64(w+32);
    if p>=load64(w+40) {store64(w+48,1);return 0;}
    if v>=256 {
        let q=p;let start=load64(w+24);
        while q>start && load8(q-1)==255 {q=q-1;store8(q,0);}
        if q==start {store64(w+48,1);return 0;}
        store8(q-1,load8(q-1)+1);
    }
    store8(p,v);store64(w+32,p+1);return 0;
}
fn ivp8e_put(w,prob,bit) {
    let range=load64(w);let split=1+(((range-1)*prob)>>8);
    let low=load64(w+8);
    if bit {low=low+split;range=range-split;}else {range=split;}
    if range<128 {
        let shift=7-word_high_bit(range);
        let bits=load64(w+16)+shift;
        range=range<<shift;low=low<<shift;
        if bits>=32 {
            bits=bits-8;ivp8e_byte(w,low>>bits);
            low=low&((1<<bits)-1);
        }
        store64(w+16,bits);
    }
    store64(w,range);store64(w+8,low);return 0;
}
fn ivp8e_literal(w,v,n) {
    while n {n=n-1;ivp8e_put(w,128,(v>>n)&1);}
    return 0;
}
fn ivp8e_finish(w) {
    let v=load64(w+8)<<(32-load64(w+16));
    ivp8e_byte(w,v>>24);ivp8e_byte(w,(v>>16)&255);
    ivp8e_byte(w,(v>>8)&255);ivp8e_byte(w,v&255);
    if load64(w+48) {return -1;}
    return load64(w+32)-load64(w+24);
}

// Extra bits for the six DCT coefficient categories, MSB first. Packed
// bytes are the fixed probabilities from section 13.2.
fn ivp8e_extra(w,v) {
    let n=1;let probs=159;
    if v<=6 {v=v-5;}
    else if v<=10 {v=v-7;n=2;probs=0xa591;}
    else if v<=18 {v=v-11;n=3;probs=0xad948c;}
    else if v<=34 {v=v-19;n=4;probs=0xb09b8c87;}
    else if v<=66 {v=v-35;n=5;probs=0xb49d8d8682;}
    else {
        v=v-67;n=8;probs=0xe6c4b1998c858281;
        ivp8e_put(w,254,(v>>10)&1);ivp8e_put(w,254,(v>>9)&1);
        ivp8e_put(w,243,(v>>8)&1);
    }
    while n {n=n-1;ivp8e_put(w,(probs>>(n*8))&255,(v>>n)&1);}
    return 0;
}

// The first traversal counts decisions for each adaptive node, the second
// writes them. Sign and category bits have fixed probabilities.
fn ivp8e_node(w,probs,node,bit) {
    if probs {return ivp8e_put(w,load8(probs+node),bit);}
    let p=w+node*16+bit*8;
    store64(p,load64(p)+1);return 0;
}
fn ivp8e_magnitude(w,probs,node,v) {
    ivp8e_node(w,probs,node+3,v>4);
    if v<=4 {
        ivp8e_node(w,probs,node+4,v>2);
        if v>2 {ivp8e_node(w,probs,node+5,v==4);}
    }else {
        ivp8e_node(w,probs,node+6,v>10);
        if v<=10 {ivp8e_node(w,probs,node+7,v>6);}
        else {
            ivp8e_node(w,probs,node+8,v>34);
            if v<=34 {ivp8e_node(w,probs,node+9,v>18);}
            else {ivp8e_node(w,probs,node+10,v>66);}
        }
        if probs {ivp8e_extra(w,v);}
    }
    return 0;
}
fn ivp8e_tokens(w,probs,p,end) {
    let bands="0123645666666667";
    while p<end {
        let key=load8(p);p=p+1;
        let count=key%17;let kind=key/51;let ctx=(key/17)%3;
        let i=kind==0;let plane=kind*264;
        let node=plane+i*33+ctx*11;
        while count {
            let pair=im_le16(p);p=p+2;
            let pos=pair>>12;let value=(pair<<52)>>52;
            // EOB is impossible immediately after a zero. The first
            // decision covers the entire run up to this nonzero value.
            ivp8e_node(w,probs,node,1);
            while i<pos {
                ivp8e_node(w,probs,node+1,0);i=i+1;
                node=plane+(load8(bands+i)-48)*33;
            }
            ivp8e_node(w,probs,node+1,1);
            let v=value;if v<0 {v=-v;}
            ivp8e_node(w,probs,node+2,v>1);
            if v>1 {ivp8e_magnitude(w,probs,node,v);}
            if probs {ivp8e_put(w,128,value<0);}
            i=i+1;count=count-1;
            if i<16 {node=plane+(load8(bands+i)-48)*33+11+(v>1)*11;}
        }
        if i<16 {ivp8e_node(w,probs,node,0);}
    }
    return 0;
}

// -log2(p/256) in Q8 bits, extracting fractional bits by repeated squaring.
fn ivp8e_cost(p) {
    let exp=word_high_bit(p);let x=p<<(24-exp);
    let cost=(8-exp)*256;let bit=128;
    while bit {
        x=(x*x)>>24;
        if x>=(1<<25) {cost=cost-bit;x=x>>1;}
        bit=bit>>1;
    }
    return cost;
}
fn ivp8e_probability(zeros,total) {
    let p=(zeros*256+total/2)/total;
    if p<1 {return 1;}if p>255 {return 255;}return p;
}
fn ivp8e_updates(w,probs,updates,hist) {
    let i=0;
    while i<1056 {
        let update=load8(updates+i);let old=load8(probs+i);
        let zeros=load64(hist+i*16);let ones=load64(hist+i*16+8);
        let p=old;
        if zeros+ones>2 {
            let trial=ivp8e_probability(zeros,zeros+ones);
            if trial!=old {
                let gain=zeros*(ivp8e_cost(old)-ivp8e_cost(trial))+
                         ones*(ivp8e_cost(256-old)-ivp8e_cost(256-trial));
                // Pay for the rarer branch and eight literal bits only
                // when they cost less than keeping the default model.
                if gain>2048+ivp8e_cost(256-update)-ivp8e_cost(update) {p=trial;}
            }
        }
        ivp8e_put(w,update,p!=old);
        if p!=old {ivp8e_literal(w,p,8);store8(probs+i,p);}
        i=i+1;
    }
    return 0;
}

// Key-frame prediction trees, RFC 6386 sections 11.2 and 11.4.
fn ivp8e_luma_mode(w,mode) {
    ivp8e_put(w,145,mode!=4);
    if mode!=4 {
        ivp8e_put(w,156,mode>=2);
        if mode<2 {ivp8e_put(w,163,mode);}
        else {ivp8e_put(w,128,mode&1);}
    }
    return 0;
}
fn ivp8e_chroma_mode(w,mode) {
    ivp8e_put(w,142,mode!=0);
    if mode {
        ivp8e_put(w,114,mode!=1);
        if mode>1 {ivp8e_put(w,183,mode==3);}
    }
    return 0;
}
