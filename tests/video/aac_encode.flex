// Standalone native AAC-LC checks. With arguments, emit a packet stream
// and the native decoder's PCM for the independent aac_encode.py oracle.
import "../../scripts/lib/host.flex";
import "../../libs/video/aac_encode.flex";

fn check_aace_sample(p,i) {
    let v=load8(p+2*i)|(load8(p+2*i+1)<<8);
    return (v<<48)>>48;
}
fn check_aace_pair(p,i,v) {
    store8(p+2*i,v);store8(p+2*i+1,v>>8);return 0;
}
fn check_aace_decode(e,d,pcm) {
    let p=video_aac_frame(e,pcm);let size=video_aac_size(e);
    h_assert(p && size>0 && size<=768*aac_channels(d),"AAC packet bounds");
    let out=aac_decode(d,p,size);h_assert(out,"native AAC-LC decode");
    return out;
}
fn check_aace_config(rate,channels,bps) {
    let e=video_aac_open(rate,channels,bps);
    h_assert(e && !video_aac_size(e) && video_aac_delay(e)==1024,"open AAC encoder");
    h_assert(video_aac_config(e) && video_aac_config_size(e)==2,"AAC config size");
    let d=aac_open(video_aac_config(e),video_aac_config_size(e));
    h_assert(d && aac_rate(d)==rate && aac_channels(d)==channels,"AAC config round-trip");
    let pcm=h_take(4096);
    let out=check_aace_decode(e,d,pcm);
    h_assert(h_bytes(pcm,out,channels*2048),"nonzero decoded silence");
    h_assert(video_aac_size(e)==2+channels*2,"silent AAC size");
    h_assert(!video_aac_frame(e,0) && !video_aac_size(e),"null PCM");
    aac_close(d);return video_aac_close(e);
}
fn check_aace_transition(channels) {
    let e=video_aac_open(48000,channels,128000*channels);
    let d=aac_open(video_aac_config(e),2);let pcm=h_take(4096);
    let i=715*channels;
    check_aace_pair(pcm,i,24000);
    if channels==2 {check_aace_pair(pcm,i+1,-24000);}
    check_aace_decode(e,d,pcm);
    h_assert(load64(d+32768)==1,"AAC long start");
    bytes_fill(pcm,0,4096);let out=check_aace_decode(e,d,pcm);
    h_assert(load64(d+32768)==2 && check_aace_sample(out,i)>21000,"AAC short impulse");
    if channels==2 {
        h_assert(check_aace_sample(out,i+1)< -21000,"AAC M/S polarity");
    }
    check_aace_decode(e,d,pcm);
    h_assert(load64(d+32768)==3,"AAC long stop");
    out=check_aace_decode(e,d,pcm);
    h_assert(!load64(d+32768) && h_bytes(out,pcm,channels*2048),"AAC return to silence");
    aac_close(d);return video_aac_close(e);
}

// An early attack cannot switch the previous packet to a start window.
// Check the in-band filter and the exact peak position after priming.
fn check_aace_early() {
    let e=video_aac_open(44100,1,112000);let d=aac_open(video_aac_config(e),2);
    let pcm=h_take(2048);check_aace_pair(pcm,61,25000);
    check_aace_decode(e,d,pcm);
    h_assert(!load64(d+32768) && load64(d+32768+1224)==1,"AAC temporal noise shaping");
    bytes_fill(pcm,0,2048);
    let out=check_aace_decode(e,d,pcm);
    h_assert(check_aace_sample(out,61)>22000 && aace_abs(check_aace_sample(out,60))<1000 &&
             aace_abs(check_aace_sample(out,62))<1000,"AAC early attack position");
    aac_close(d);return video_aac_close(e);
}

// Each stream owns its tables, overlap, bit budget and borrowed data.
fn check_aace_independent() {
    let a=video_aac_open(48000,2,192000);let b=video_aac_open(48000,2,192000);
    let pcm=h_take(4097)+1;let copy=h_take(1536);
    let config=video_aac_config(a);let i=0;
    h_assert(a && b && config!=video_aac_config(b),"AAC stream allocation");
    while i<4 {
        let j=0;
        while j<4096 {store8(pcm+j,(i+17)*j+(j>>5));j=j+1;}
        let p=video_aac_frame(a,pcm);let size=video_aac_size(a);
        h_assert(p && size>0 && size<=1536,"AAC unaligned input");
        bytes_copy(copy,p,size);
        let q=video_aac_frame(b,pcm);
        h_assert(q && q!=p && size==video_aac_size(b) && h_bytes(p,copy,size) &&
                 h_bytes(q,copy,size),"AAC independent stream state");
        h_assert(video_aac_config(a)==config && load8(config)==0x11 &&
                 load8(config+1)==0x90,"AAC stable config");
        i=i+1;
    }
    video_aac_close(a);return video_aac_close(b);
}

// Compare the packed length tables with real writer output for every
// signed quad in [-2,2] and every signed pair through the escape value.
fn check_aace_lengths(e,d,q,out,t,max) {
    aace_costs(e,t,q,32,max,100);let book=load8(t+17);
    h_assert((load64(t+40)>>48)<=aace_bits_for(t,11),"AAC escape book lower bound");
    if !book {book=1;}
    while book<=11 {
        bytes_fill(e+61440,0,24);
        h_assert(aace_spectral(e,q,32,book) && !load64(e+61456) &&
                 load64(e+61440)==aace_bits_for(t,book),"AAC spectral length");
        aace_put(e,0,(0-load64(e+61440))&7);
        aac_reader(d,e+63488,load64(e+61440)/8);
        h_assert(aac_coefficients(d,book,out,out+32) && h_bytes(q,out,32) &&
                 aac_left(d)<8,"AAC spectral tuple");
        book=book+1;
    }
    return 0;
}

// Independent exhaustive section search over every legal start and book.
// Check every prefix, including lengths 7, 14 and 31 where an extra
// increment is required. The encoder normally reuses a saved minimum.
fn check_aace_sections(e) {
    let ref=h_take(52*8);let q=h_take(32);let mode=0;
    while mode<8 {
        let short=mode&1;let width=5-2*short;let escape=(1<<width)-1;
        let count=51;if short {count=15;}
        store64(e+56,short*2);store64(e+80,count);store64(ref,0);
        let i=0;
        while i<count {
            let b=aace_band(e,0,i);store64(b+40,b+256);
            let level=mode/2;
            if mode>=4 && i%5==1 {level=0;}
            if mode>=6 && i%11==4 {level=20;}
            store64(q,level);store64(q+16,0-level);
            aace_costs(e,b+256,q,32,level,100);
            let best=0x7fffffff;let book=0;
            while book<=11 {
                let j=i;let bits=0;
                while j>=0 && book>=load8(aace_band(e,0,j)+256+17) {
                    let t=aace_band(e,0,j)+256;
                    if book {bits=bits+aace_bits_for(t,book)+(!load8(t+17));}
                    let cost=load64(ref+8*j)+bits+4+width*(1+(i+1-j)/escape);
                    if cost<best {best=cost;}
                    j=j-1;
                }
                book=book+1;
            }
            i=i+1;store64(ref+8*i,best);
            h_assert(aace_sections(e,0,0,i)==best,"AAC section search");
        }
        mode=mode+1;
    }
    return 0;
}

// Check every lower bound against all finer magnitude pairs. Extensions
// beyond 16 all use the same symbol and can only add escape bits.
fn check_aace_escape_bounds(e) {
    let i=0;
    while i<289 {
        let a=i/17;let b=i%17;
        let pair=e+32768+16*((a+16)*33+b+16);
        let bound=(load64(pair+8)>>48)+5*((a==16)+(b==16));
        let minimum=65535;let x=a;
        while x<=16 {
            let y=b;
            while y<=16 {
                let bits=load8(e+1024+2560*11+8*(x*17+y))+(x!=0)+(y!=0)+5*((x==16)+(y==16));
                if bits<minimum {minimum=bits;}
                y=y+1;
            }
            x=x+1;
        }
        h_assert(bound==minimum,"AAC escape bound over finer pairs");
        i=i+1;
    }
    return 0;
}

// Exercise the encoder's canonical codes through the native prefix
// reader, including both orderings of sign bits and escape extensions.
fn check_aace_books() {
    let e=video_aac_open(48000,2,256000);
    let d=aac_open(video_aac_config(e),2);
    let book=0;
    while book<12 {
        let count=81;
        if !book {count=121;}
        else if book==7 || book==8 {count=64;}
        else if book==9 || book==10 {count=169;}
        else if book==11 {count=289;}
        bytes_fill(e+61440,0,24);
        let i=0;
        while i<count {aace_code(e,book,i);i=i+1;}
        aace_put(e,0,(0-load64(e+61440))&7);
        aac_reader(d,e+63488,load64(e+61440)/8);
        i=0;
        while i<count {h_assert(aac_huff(d,book)==i,"AAC encoder codeword");i=i+1;}
        h_assert(!aac_error(d) && aac_left(d)<8,"AAC code lengths");
        book=book+1;
    }
    let q=h_take(32);let out=h_take(32);let t=h_take(48);let i=0;
    while i<625 {
        let value=i;let j=0;let max=0;
        while j<4 {
            let x=value%5-2;value=value/5;
            if aace_abs(x)>max {max=aace_abs(x);}
            store64(q+8*j,x);j=j+1;
        }
        check_aace_lengths(e,d,q,out,t,max);i=i+1;
    }
    i=0;
    while i<1089 {
        let a=i/33-16;let b=i%33-16;
        store64(q,a);store64(q+8,b);store64(q+16,0-b);store64(q+24,0-a);
        let max=aace_abs(a);if aace_abs(b)>max {max=aace_abs(b);}
        check_aace_lengths(e,d,q,out,t,max);i=i+1;
    }
    store64(q,-16);store64(q+8,8191);store64(q+16,31);store64(q+24,-4096);
    check_aace_lengths(e,d,q,out,t,8191);
    check_aace_escape_bounds(e);check_aace_sections(e);
    aac_close(d);return video_aac_close(e);
}

fn check_aace() {
    h_assert(!video_aac_open(44099,2,192000) && !video_aac_open(0,1,96000),"AAC bad rate");
    h_assert(!video_aac_open(44100,0,96000) && !video_aac_open(48000,3,192000),"AAC bad channels");
    h_assert(!video_aac_open(48000,2,15999) && !video_aac_open(44100,1,264601),"AAC bad bitrate");
    h_assert(!video_aac_frame(0,0) && !video_aac_size(0) && !video_aac_config(0) &&
             !video_aac_config_size(0) && !video_aac_delay(0) && !video_aac_close(0),"AAC null handle");
    let i=0;
    while i<13 {
        let channels=1+(i&1);let rate=aac_frequency(i);
        check_aace_config(rate,channels,2*rate*channels);i=i+1;
    }
    check_aace_books();check_aace_independent();check_aace_early();
    check_aace_transition(1);check_aace_transition(2);
    return 0;
}

fn check_aace_write(p,n) {h_assert(h_write(1,p,n)==n,"AAC fixture output");return 0;}
fn check_aace_file(rate,channels,bps,path) {
    let e=video_aac_open(rate,channels,bps);h_assert(e,"bad test configuration");
    let d=aac_open(video_aac_config(e),video_aac_config_size(e));
    h_assert(d && aac_rate(d)==rate && aac_channels(d)==channels,"bad encoded ASC");
    let p=h_read(path);let end=p+h_file_size;
    h_assert(p<end && !((end-p)%(2*channels)),"bad S16LE input");
    let word=h_take(4);
    bytes_store32(word,video_aac_delay(e));check_aace_write(word,4);
    check_aace_write(video_aac_config(e),video_aac_config_size(e));
    let size=2048*channels;let pcm=h_take(size);
    while p<end+size {
        let n=size;if end-p<n {n=end-p;}if n<0 {n=0;}
        bytes_fill(pcm,0,size);if n {bytes_copy(pcm,p,n);}
        let packet=video_aac_frame(e,pcm);let bytes=video_aac_size(e);
        h_assert(packet && bytes>0 && bytes<=768*channels,"encode AAC file");
        let out=aac_decode(d,packet,bytes);h_assert(out,"native AAC decoder rejected packet");
        bytes_store32(word,bytes);check_aace_write(word,4);
        check_aace_write(packet,bytes);check_aace_write(out,size);
        p=p+size;
    }
    aac_close(d);return video_aac_close(e);
}
fn main(argc,argv) {
    h_environment(argc,argv);
    if argc==1 {return check_aace();}
    h_assert(argc==5,"aac_encode rate channels bitrate input.s16le");
    return check_aace_file(h_number(load64(argv+8)),h_number(load64(argv+16)),
                           h_number(load64(argv+24)),load64(argv+32));
}
