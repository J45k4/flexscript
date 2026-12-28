// Offline cache tests. The synthetic h layout mirrors server-config.flex.
// The independent Python peer also supplies entire ClientHello messages
// through the real negotiation and extension parser.
import "../server-cache.flex";

fn tsc_fill(p,n,value) {
    let i=0;
    while i<n {
        if load8(p+i)!=value {return 0;}
        i=i+1;
    }
    return 1;
}
fn tsc_matches(p,n,hex,tmp) {
    return crypto_unhex(hex,n*2,tmp,n)==n && crypto_equal(p,tmp,n);
}

// Python hashlib/hmac known answers. master = 00..(d-1), transcript digest
// starts at 30, nonce = 60..6f and truncated handshake bytes = 80..fe.
fn tsc_kat(p,d,rms,psk,binder) {
    let i=0;
    while i<256 {store8(p+i,i);i=i+1;}
    let w=p+256;
    let key=w+320;
    let tag=key+48;
    let tmp=tag+48;
    return ntsc_ticket_secret(w,d,p,p+48,p+96,key) &&
        tsc_matches(w+80,d,rms,tmp) && tsc_matches(key,d,psk,tmp) &&
        ntsc_binder(w,d,key,p+128,127,tag) && tsc_matches(tag,d,binder,tmp);
}
fn tsc_close_hello(h,end) {
    let m=nts_hello(h);
    let ext=nts_extensions(h);
    ct13_put16(ext-2,end-ext);
    store8(m,1);
    ct13_put24(m+1,end-m-4);
    store64(h+104,end-m);
    return 1;
}
fn tsc_hello(h,cache,version,suite) {
    cr_fill(h,0,2048);
    let config=h+1024;
    store64(config+80,cache);
    store64(h,config);store64(h+8,100);store64(h+16,h+1504);
    store64(h+24,version);store64(h+32,suite);store64(h+48,1);
    store64(h+56,29);store64(h+64,h+160);
    store64(h+72,"server.test");store64(h+80,11);
    let m=nts_hello(h);
    ct13_put16(m+4,0x0303);
    store8(m+38,32);
    cr_fill(nts_sid(h),13,32);
    ct13_put16(m+71,2);ct13_put16(m+73,suite);
    store8(m+75,1);store8(m+76,0);
    let p=m+79;
    store64(h+96,p);
    if version==0x0303 {return tsc_close_hello(h,nt_ext(p,23,0));}
    let modes=nt_ext(p,45,2);
    store8(modes,1);store8(modes+1,1);
    return tsc_close_hello(h,modes+2);
}

// Exercise a second, variable-length identity and SHA-384 binder before
// the ticket. Its obfuscated age, like all the IDs, is authenticated.
fn tsc_offer(h,id,key,d,w) {
    let p=nts_extensions(h)+6;
    let ids=nt_ext(p,41,2+9+38+2+49+1+d)+2;
    ct13_put16(ids-2,47);
    ct13_put16(ids,3);cr_copy(ids+2,"abc",3);
    cr_store32be(ids+5,0xaabbccdd);
    ct13_put16(ids+9,32);
    cr_copy(ids+11,id,32);
    cr_store32be(ids+43,0xffee1100);
    let cut=ids+47;
    ct13_put16(cut,50+d);
    store8(cut+2,48);
    cr_fill(cut+3,0xba,48);
    let b=cut+51;
    store8(b,d);
    tsc_close_hello(h,b+1+d);
    if !ntsc_binder(w,d,key,nts_hello(h),cut-nts_hello(h),b+1) {return 0;}
    return b+1;
}

fn tsc_capacity(h) {
    if nts_cache_new(0,5) || nts_cache_new(-1,5) || nts_cache_new(1025,5) ||
        nts_cache_new(1,0) || nts_cache_new(1,-1) || nts_cache_new(1,86401) ||
        nts_cache_free(0) {return 1;}
    let c=nts_cache_new(1024,86400);
    if !c || !tsc_fill(ntsc_slot(c,0),392*1024,0) || nts_cache_free(c) {return 2;}
    c=nts_cache_new(2,1);
    if !c {return 3;}
    tsc_hello(h,c,0x0303,0xc02f);
    let sid=nts_sid(h);
    let master=cr_fill(h+2048,0x44,48);
    let out=h+2112;
    if !nts_remember12(h,sid,master) || nts_remember12(h,sid,out) {return 4;}
    if !nts_resume12(h,out) || !tsc_fill(out,48,0x44) {return 5;}
    store8(sid,14);cr_fill(master,0x55,48);
    if !nts_remember12(h,sid,master) {return 6;}
    store8(sid,15);cr_fill(master,0x66,48);
    if !nts_remember12(h,sid,master) || !nts_resume12(h,out) || !tsc_fill(out,48,0x66) {return 7;}
    store8(sid,13);
    if nts_resume12(h,out) {return 8;}
    store8(sid,14);
    if !nts_resume12(h,out) || !tsc_fill(out,48,0x55) {return 9;}
    store64(h+8,101);
    if nts_resume12(h,out) || !tsc_fill(ntsc_slot(c,0),2*392,0) {return 10;}
    return nts_cache_free(c);
}
fn tsc_scope12(h) {
    let c=nts_cache_new(1,86400);
    if !c {return 1;}
    tsc_hello(h,c,0x0303,0xc02b);
    let sid=nts_sid(h);
    let master=cr_fill(h+2048,0x44,48);
    let out=cr_fill(h+2112,0xbb,49);
    let config=nts_config(h);
    let ext=nts_extensions(h);
    ct13_put16(ext,0xfefe);
    if nts_remember12(h,sid,master) || nts_resume12(h,out) {return 2;}
    ct13_put16(ext,23);
    if !nts_remember12(h,sid,master) {return 3;}
    // A different config cannot claim this entry, even with access to
    // the same cache and the same selected identity.
    store64(config+128+80,c);store64(h,config+128);
    if nts_resume12(h,out) {return 4;}
    store64(h,config);
    store64(h+16,h+1505);
    if nts_resume12(h,out) {return 5;}
    store64(h+16,h+1504);
    store64(h+24,0x0304);
    if nts_resume12(h,out) {return 6;}
    store64(h+24,0x0303);store64(h+32,0xc02c);
    if nts_resume12(h,out) {return 7;}
    store64(h+32,0xc02b);store64(h+48,2);
    if nts_resume12(h,out) {return 8;}
    store64(h+48,1);store64(h+72,"second.test");
    if nts_resume12(h,out) {return 9;}
    store64(h+72,0);store64(h+80,0);
    if nts_resume12(h,out) {return 10;}
    store64(h+72,"SERVER.TEST");store64(h+80,11);
    store64(config+64,h);
    if nts_resume12(h,out) || nts_remember12(h,master,master) {return 11;}
    store64(config+64,0);store64(h+8,99);
    if nts_resume12(h,out) {return 12;}
    store64(h+8,100);
    store8(sid-1,31);
    if nts_resume12(h,out) {return 13;}
    store8(sid-1,32);
    ct13_put16(ext,0xfefe);
    if nts_resume12(h,out) || !tsc_fill(out,49,0xbb) {return 14;}
    ct13_put16(ext,23);
    if !nts_resume12(h,out) || !crypto_equal(master,out,48) || load8(out+48)!=0xbb {return 15;}
    store64(h+8,86499);
    if !nts_resume12(h,out) {return 16;}
    store64(h+8,86500);
    if nts_resume12(h,out) || !tsc_fill(ntsc_slot(c,0),392,0) {return 17;}
    store64(h+8,100);
    if nts_resume12(h,out) || !nts_remember12(h,sid,master) {return 18;}
    nts_cache_free(c);
    c=nts_cache_new(1,86400);
    store64(config+80,c);
    if !c || nts_resume12(h,out) {return 19;}
    return nts_cache_free(c);
}

// No cache enabled. Neither malformed modes nor malformed identities
// and binders can disappear through the full-handshake fallback path.
fn tsc_malformed(h) {
    tsc_hello(h,0,0x0304,0x1301);
    let modes=nts_extensions(h);
    let ext=modes+6;
    let out=cr_fill(h+2048,0xcc,48);
    if !nts_psk_valid(h) || nts_resume13(h,out) {return 1;}
    store8(modes+4,0);
    if nts_psk_valid(h) || nts_resume13(h,out)!= -1 {return 2;}
    store8(modes+4,1);
    let p=nt_ext(ext,41,44);
    ct13_put16(p,7);ct13_put16(p+2,1);
    ct13_put16(p+9,33);store8(p+11,32);
    tsc_close_hello(h,p+44);
    if !nts_psk_valid(h) || nts_resume13(h,out) {return 3;}
    ct13_put16(modes,99);
    if nts_psk_valid(h) || nts_resume13(h,out)!= -1 {return 4;}
    ct13_put16(modes,45);store8(modes+5,0);
    if !nts_psk_valid(h) || nts_resume13(h,out) {return 5;}
    store8(modes+5,0xab);
    if !nts_psk_valid(h) || nts_resume13(h,out) {return 6;}
    store8(modes+5,1);
    let i=0;
    while i<44 {
        if ntsc_vectors(p,i) {return 7;}
        i=i+1;
    }
    // Both vectors and both entries must exactly fill their containers.
    i=0;
    while i<256 {
        store8(p+1,i);
        if nts_psk_valid(h)!=(i==7) {return 8;}
        store8(p+1,7);store8(p+3,i);
        if nts_psk_valid(h)!=(i==1) {return 9;}
        store8(p+3,1);store8(p+10,i);
        if nts_psk_valid(h)!=(i==33) {return 10;}
        store8(p+10,33);store8(p+11,i);
        if nts_psk_valid(h)!=(i==32) {return 11;}
        store8(p+11,32);
        i=i+1;
    }
    // Extra binder, then extra identity. Neither is paired.
    ct13_put16(ext+2,77);ct13_put16(p+9,66);store8(p+44,32);
    tsc_close_hello(h,p+77);
    if nts_resume13(h,out)!= -1 {return 12;}
    ct13_put16(ext+2,51);ct13_put16(p,14);ct13_put16(p+9,1);
    ct13_put16(p+16,33);store8(p+18,32);
    tsc_close_hello(h,p+51);
    if nts_resume13(h,out)!= -1 {return 13;}
    ct13_put16(ext+2,44);ct13_put16(p,7);ct13_put16(p+9,33);store8(p+11,32);
    tsc_close_hello(h,nt_ext(p+44,1234,0));
    if nts_resume13(h,out)!= -1 {return 14;}
    tsc_close_hello(h,nt_ext(ext,42,0));
    if nts_resume13(h,out)!= -1 || !tsc_fill(out,48,0xcc) {return 15;}
    tsc_close_hello(h,modes);
    if !nts_psk_valid(h) || nts_resume13(h,out) {return 16;}
    return 0;
}

fn tsc_tickets(h,suite,d) {
    let c=nts_cache_new(2,10);
    if !c {return 1;}
    tsc_hello(h,c,0x0304,suite);
    let w=h+2048;
    let master=cr_fill(w+384,23,48);
    let hash=cr_fill(w+432,42,48);
    let wire=cr_fill(w+480,0x77,80);
    let key=w+560;
    let out=cr_fill(w+608,0xdd,49);
    let modes=nts_extensions(h);
    let config=nts_config(h);
    tsc_close_hello(h,modes);
    if nts_ticket13(h,master,hash,wire,65) {return 2;}
    tsc_close_hello(h,modes+6);
    store8(modes+5,0);
    if nts_ticket13(h,master,hash,wire,65) {return 3;}
    store8(modes+5,1);
    store64(config+64,h);
    if nts_ticket13(h,master,hash,wire,65) {return 4;}
    store64(config+64,0);
    if nts_ticket13(h,master,hash,wire,64)!= -1 || nts_ticket13(h,master,hash,master,65)!= -1
        || !tsc_fill(wire,80,0x77) || !tsc_fill(ntsc_slot(c,0),784,0) {return 5;}
    if nts_ticket13(h,master,hash,wire,65)!=65 || cr_load32be(wire)!=0x0400003d ||
        cr_load32be(wire+4)!=10 || load8(wire+12)!=16 || ct13_u16(wire+29)!=32 ||
        ct13_u16(wire+63) || !tsc_fill(wire+65,15,0x77) {return 6;}
    if !ntsc_ticket_secret(w,d,master,hash,wire+13,key) {return 7;}
    let tag=tsc_offer(h,wire+31,key,d,w);
    if !tag || !nts_psk_valid(h) {return 8;}
    let e=ntsc_slot(c,0);
    if !crypto_equal(ntsc_secret(e),key,d) || !tsc_fill(ntsc_secret(e)+d,48-d,0) {return 9;}
    // Neither identity contents nor any transcript octet before the
    // binders vector can be changed without invalidating the binder.
    let p=nts_extension(h,41);
    store8(p+10,load8(p+10)^1);
    if nts_resume13(h,out)!= -1 {return 10;}
    store8(p+10,load8(p+10)^1);
    store8(nts_random(h),1);
    if nts_resume13(h,out)!= -1 {return 11;}
    store8(nts_random(h),0);
    let i=0;
    while i<d {
        store8(tag+i,load8(tag+i)^1);
        if nts_resume13(h,out)!= -1 {return 12;}
        store8(tag+i,load8(tag+i)^1);
        i=i+1;
    }
    store64(h+32,0x1301+(suite==0x1301)*2);
    if nts_resume13(h,out) {return 13;}
    store64(h+32,suite);store64(h+48,2);
    if nts_resume13(h,out) {return 14;}
    store64(h+48,1);store64(config+64,h);
    if nts_resume13(h,out) {return 15;}
    store64(config+64,0);store64(h+8,99);
    if nts_resume13(h,out) {return 16;}
    store64(h+8,109);
    if !tsc_fill(out,49,0xdd) || nts_resume13(h,out)!=2 || !crypto_equal(out,key,d) ||
        !tsc_fill(out+d,49-d,0xdd) || !tsc_fill(e,392,0) {return 17;}
    cr_fill(out,0xcc,49);
    if nts_resume13(h,out) || !tsc_fill(out,49,0xcc) {return 18;}
    if nts_ticket13(h,master,hash,wire,65)!=65 || !ntsc_ticket_secret(w,d,master,hash,wire+13,key)
        || !tsc_offer(h,wire+31,key,d,w) {return 19;}
    store64(h+8,119);
    if nts_resume13(h,out) || !tsc_fill(e,784,0) {return 20;}
    return nts_cache_free(c);
}

fn main() {
    let h=cr_alloc(4096);
    if !h {return 1;}
    if !tsc_kat(h,32,"1a08216b89817bbbc1594fb4712056c6a8cd1cc9bfdc2915499c130d2d2bca20",
        "726498f839a7ce005479c504ea930e444719a709842984999f5c58e27199a9a6",
        "d358f946a47ae9aa4417651e932bbbb9d34c1ef6f8991323c1cd8583eb0455b3") {return 2;}
    if !tsc_kat(h,48,"80f509314531f1cc0a3e79791c71c7ace5c0878787e265dc242d44979ca77d5ebd79c0c263468546fac91f2d6fb59bd2",
        "c3ce392e7835db8baae0493dc5377f39833768be69b729f8192d6276a0f45fa830579618130d46b95e5d3d9c374d7ece",
        "8fa60577c712ff42fdf5861476684570e297135d983ee343f8fbe0003be6570e449e450a41d583d498d7291dbbd829e4") {return 3;}
    let rc=tsc_capacity(h);if rc {return 10+rc;}
    rc=tsc_scope12(h);if rc {return 30+rc;}
    rc=tsc_malformed(h);if rc {return 50+rc;}
    let suite=0x1301;
    while suite<=0x1303 {
        rc=tsc_tickets(h,suite,32+16*(suite==0x1302));
        if rc {return 70+25*(suite-0x1301)+rc;}
        suite=suite+1;
    }
    return cr_free(h,4096);
}
