// Self-contained raw AAC packet tests. With a file argument, decode the
// length-prefixed configuration and packets used by aac.py.
import "../../scripts/lib/host.flex";
import "../../libs/video/aac.flex";

fn check_aac_sample(p,i) {
    let v=load8(p+2*i)|(load8(p+2*i+1)<<8);
    return (v<<48)>>48;
}
fn check_aac_bad_config(s) {
    h_assert(!aac_open(h_unhex(s),h_len(s)/2),"accepted invalid AudioSpecificConfig");
    return 0;
}
fn check_aac_bad_frame(a,s) {
    h_assert(!aac_decode(a,h_unhex(s),h_len(s)/2),"accepted invalid raw_data_block");
    return 0;
}
fn check_aac_config(s,rate,channels) {
    let a=aac_open(h_unhex(s),h_len(s)/2);
    h_assert(a && aac_channels(a)==channels && aac_rate(a)==rate,"AAC configuration");
    return a;
}
fn check_aac_stereo(s,left,right) {
    let a=check_aac_config("119056e500",48000,2);
    let p=aac_decode(a,h_unhex(s),h_len(s)/2);
    h_assert(p && check_aac_sample(p,510)==left && check_aac_sample(p,511)==right,"stereo PCM");
    return aac_close(a);
}

// Enumerate the prefix tree through the bit reader, independently of
// the table layout. A leading one preserves the code length in a word.
// The Python test uses this inverse mapping to exercise every symbol
// with FFmpeg as a second decoder.
fn check_aac_books(a,emit) {
    let codes=h_take(289*8);let data=h_take(3);let book=0;
    while book<=11 {
        let n=81;
        if !book {n=121;}
        else if book==7 || book==8 {n=64;}
        else if book==9 || book==10 {n=169;}
        else if book==11 {n=289;}
        bytes_fill(codes,0,n*8);
        let prefix=0;let count=0;
        while prefix<0x80000 {
            store8(data,prefix>>11);store8(data+1,prefix>>3);store8(data+2,prefix<<5);
            aac_reader(a,data,3);
            let symbol=aac_huff(a,book);let bits=load64(a+8);
            h_assert(!aac_error(a) && bits>=1 && bits<=19 && symbol<n,"invalid AAC prefix");
            h_assert(!load64(codes+8*symbol),"duplicate AAC symbol");
            store64(codes+8*symbol,(1<<bits)|(prefix>>(19-bits)));
            prefix=prefix+(1<<(19-bits));count=count+1;
        }
        h_assert(count==n && prefix==0x80000,"incomplete AAC codebook");
        if emit {h_assert(h_write(1,codes,n*8)==n*8,"codeword output");}
        book=book+1;
    }
    return 0;
}

fn check_aac() {
    check_aac_bad_config("11");check_aac_bad_config("0990"); // truncated, Main
    check_aac_bad_config("1690");check_aac_bad_config("11b0"); // reserved rate, 5.1
    check_aac_bad_config("1194");check_aac_bad_config("119056e580"); // 960, SBR
    check_aac_bad_config("1200050400002001"); // truncated PCE comment
    aac_close(check_aac_config("17805dc008",48000,1)); // explicit frequency
    aac_close(check_aac_config("1200050400000000",44100,1)); // PCE with one SCE
    let pair=check_aac_config("1200050400002000",44100,2); // PCE with one CPE
    check_aac_bad_frame(pair,"230045808421602108f0"); // inconsistent element tag
    check_aac_bad_frame(pair,"21005d808421602108f0"); // reserved M/S mask mode
    h_assert(aac_decode(pair,h_unhex("210045808421602108f0"),10),"PCE stereo");
    aac_close(pair);
    let mono=h_unhex("1188");
    let a=aac_open(mono,2);let b=aac_open(mono,2);
    h_assert(a && b && aac_channels(a)==1 && aac_rate(a)==48000,"mono config");
    check_aac_books(a,0);

    // One long sine window, one nonzero coefficient at line 0, gain 176.
    // The IMDCT gives 512*sin(t)*cos(t+pi/4) for t=pi*(i+1/2)/2048.
    let packet=h_unhex("01600084210e");
    let p=aac_decode(a,packet,6);
    h_assert(p && check_aac_sample(p,127)==55 && check_aac_sample(p,255)==75 &&
             check_aac_sample(p,767)== -181 && check_aac_sample(p,1023)== -362,"long IMDCT");
    // Pulse raises 1 to 8. Its inverse quantization factor of 16 exactly
    // compensates for the 16-step reduction in global gain.
    let q=aac_decode(b,h_unhex("0140008428001c87"),8);
    h_assert(q && h_bytes(p,q,2048),"pulse and inverse quantization");
    let c=aac_open(mono,2);
    let d=aac_decode(c,h_unhex("810355555501600084210e"),11);
    h_assert(d && h_bytes(p,d,2048),"skip byte-aligned data stream");
    aac_close(c);
    let short=h_unhex("0138a3fc48421084210870");let i=0;
    while i<11 {
        h_assert(!aac_decode(a,short,i),"truncated eight-short packet");i=i+1;
    }
    check_aac_bad_frame(a,"0160008400e0"); // zero-length section
    check_aac_bad_frame(a,"0160008440e0"); // section crosses group
    check_aac_bad_frame(a,"016000b020e0"); // reserved codebook
    check_aac_bad_frame(a,"0140008429f81c87"); // pulse start outside bands
    check_aac_bad_frame(a,"016000842562d124924924921c"); // TNS order 13
    check_aac_bad_frame(a,"012000ac2047fe0001c0"); // oversized escape
    check_aac_bad_frame(a,"014c00b43001c000"); // PNS followed by extra byte
    check_aac_bad_frame(a,"c5aaaa02c0000e"); // SBR payload
    h_assert(h_bytes(p,q,2048),"failed packet changed borrowed PCM");
    let noise=h_unhex("014c00b43001c0");
    p=aac_decode(a,noise,7);q=aac_decode(b,noise,7);
    h_assert(p && q && h_bytes(p,q,2048),"failed packet changed overlap or noise state");
    aac_close(a);aac_close(b);

    // Independent and shared windows, mid/side, then opposite/same
    // intensity polarity. Each input has one active band.
    check_aac_stereo("20b0004210858002108478",75,-75);
    check_aac_stereo("210045808421602108f0",75,-75);
    check_aac_stereo("210055808421602108f0",0,150);
    check_aac_stereo("21004580842161c10e",75,-75);
    check_aac_stereo("21004580842161e10e",75,75);
    return 0;
}

fn main(argc,argv) {
    h_environment(argc,argv);
    if argc==1 {return check_aac();}
    if h_equal(load64(argv+8),"--codewords") {
        let a=check_aac_config("1188",48000,1);
        check_aac_books(a,1);return aac_close(a);
    }
    let p=h_read(load64(argv+8));let end=p+h_file_size;
    h_assert(end-p>=4,"missing ASC size");
    let size=bytes_load32(p);p=p+4;
    h_assert(size<=end-p,"truncated ASC");
    let a=aac_open(p,size);h_assert(a,"bad ASC");p=p+size;
    let bytes=2048*aac_channels(a);
    while p<end {
        h_assert(end-p>=4,"missing AAC packet size");size=bytes_load32(p);p=p+4;
        h_assert(size<=end-p,"truncated AAC packet");
        let block=aac_decode(a,p,size);h_assert(block,"AAC decode failed");
        h_assert(h_write(1,block,bytes)==bytes,"PCM output");p=p+size;
    }
    return aac_close(a);
}
