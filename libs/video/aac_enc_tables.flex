// The encoder and decoder use the same ISO tables and transform plans.
import "aac_tables.flex";
import "aac_transform.flex";

fn aace_channel(e,c) {return e+204800+65536*c;}
fn aace_band(e,c,i) {return e+335872+4096*(120*c+i);}
fn aace_abs(x) {if x<0 {return 0-x;}return x;}
fn aace_power34(x) {return aac_sqrt(aac_mul(x,aac_sqrt(x)));}

// Invert one canonical prefix table at a time in the opening scratch.
// The resulting entry indexed by tuple number has length in its low
// byte and codeword above it, including the 19-bit scalefactor codes.
fn aace_books(e) {
    aac_books(e);
    let b=0;
    while b<12 {
        let t=e+1024+2560*b;
        bytes_copy(e+32768,t,2560);
        let p=e+32800;let code=0;let n=1;
        while n<=19 {
            let count=load8(e+32768+n);
            while count {
                store64(t+8*load64(p),(code<<8)|n);
                code=code+1;p=p+8;count=count-1;
            }
            code=code*2;n=n+1;
        }
        b=b+1;
    }
    return 0;
}

// Book 11 codes a pair of magnitudes capped at 16, followed by sign
// and escape bits. A finer gain cannot decrease either magnitude. Build
// the minimum cost over every such pair, including the five-bit minimum
// extension at 16. Use the gain search scratch only during initialization.
fn aace_escape_bounds(e) {
    let i=288;
    while i>=0 {
        let p=e+112000+8*i;let x=i/17;let y=i%17;
        let n=load8(e+1024+2560*11+8*i)+(x!=0)+(y!=0)+5*((x==16)+(y==16));
        if x<16 && load64(p+136)<n {n=load64(p+136);}
        if y<16 && load64(p+8)<n {n=load64(p+8);}
        store64(p,n);i=i-1;
    }
    return 0;
}

// Accumulate the costs of four books in parallel, one unsigned 16-bit
// field per book. All signs are included. Escape extensions for 16..8191
// are added separately. The caller excludes books below the required
// magnitude range, so an unavailable field can be zero. The spare top
// field of the second word tracks the lower bound for finer gains.
// Subtract the minimum extensions already present in the bound since
// aace_costs adds the actual escape widths to both fields.
fn aace_two_lengths(e,book,symbol,signs) {
    let p=e+1024+2560*book+8*symbol;
    return (load8(p)+signs)|((load8(p+2560)+signs)<<16);
}
fn aace_pair_lengths(e,a,b) {
    let dst=e+32768+16*((a+16)*33+b+16);
    let x=aace_abs(a);let y=aace_abs(b);let signs=(x!=0)+(y!=0);
    let bound=load64(e+112000+8*(x*17+y))-5*((x==16)+(y==16));
    let lo=0;let hi=((load8(e+1024+2560*11+8*(x*17+y))+signs)<<32)|(bound<<48);
    if x<=12 && y<=12 {hi=hi|aace_two_lengths(e,9,x*13+y,signs);}
    if x<=7 && y<=7 {lo=aace_two_lengths(e,7,x*8+y,signs)<<32;}
    if x<=4 && y<=4 {lo=lo|aace_two_lengths(e,5,(a+4)*9+b+4,0);}
    store64(dst,lo);store64(dst+8,hi);return 0;
}
fn aace_quad_lengths(e,key) {
    let i=0;let signed=0;let unsigned=0;let signs=0;let v=key;
    let valid=1;let place=1;
    while i<4 {
        let a=v%5-2;v=v/5;
        if aace_abs(a)>1 {valid=0;}
        signed=signed+(a+1)*place;unsigned=unsigned+aace_abs(a)*place;
        signs=signs+(a!=0);place=3*place;i=i+1;
    }
    let cost=aace_two_lengths(e,3,unsigned,signs)<<32;
    if valid {cost=cost|aace_two_lengths(e,1,signed,0);}
    store64(e+51200+8*key,cost);
    return 0;
}
fn aace_tables(e) {
    aace_books(e);aace_escape_bounds(e);
    let i= -16;
    while i<=16 {
        let j= -16;
        while j<=16 {aace_pair_lengths(e,i,j);j=j+1;}
        i=i+1;
    }
    i=0;
    while i<625 {aace_quad_lengths(e,i);i=i+1;}
    i=0;
    while i<256 {
        let gain=aac_power(i-100);
        store64(e+57344+16*i,gain);
        store64(e+57352+16*i,aace_power34(aac_power(100-i)));
        i=i+1;
    }
    // aac_invq populates the cache beginning at 139264. Reuse its
    // binary64 reconstruction values for all distortion measurements.
    i=1;
    while i<=8191 {aac_invq(e,i);i=i+1;}
    aac_plan(e+65536,1024);aac_plan(e+98304,128);
    return 0;
}
