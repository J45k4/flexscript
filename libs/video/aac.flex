// MPEG-4 AAC Low Complexity, mono SCE or stereo CPE. The input is the
// AudioSpecificConfig payload followed by individual raw access units,
// without ADTS headers. No file I/O or allocation occurs during decode.
import "aac_channel.flex";
import "aac_transform.flex";

// One 200 KiB mapping per decoder. Byte offsets:
// 0 bit reader, 32 rate, 40 channels, 48 rate index, 56 noise state,
// 64/72 long/short band counts, 80 common window, 88 optional PCE tag+1,
// 128 M/S mask,
// 256/672 long/short band offsets, 832 reflection coefficients,
// 1024 Huffman tables, 32768/53248 channel data, 73728 output,
// 77824/110592 long/short plans, 114688 overlap-add scratch,
// 131072 FFT scratch, 139264 inverse quantization cache.
fn aac_rate(a) {if a>0 {return load64(a+32);}return 0;}
fn aac_channels(a) {if a>0 {return load64(a+40);}return 0;}
fn aac_close(a) {
    if a>0 {syscall(11,a,204800,0,0,0,0);}
    return 0;
}
fn aac_frequency(index) {
    if index==0 {return 96000;}
    if index==1 {return 88200;}
    if index==2 {return 64000;}
    if index==3 {return 48000;}
    if index==4 {return 44100;}
    if index==5 {return 32000;}
    if index==6 {return 24000;}
    if index==7 {return 22050;}
    if index==8 {return 16000;}
    if index==9 {return 12000;}
    if index==10 {return 11025;}
    if index==11 {return 8000;}
    if index==12 {return 7350;}
    return 0;
}

// program_config_element for a single front SCE or CPE. Return the
// channel count and its element_instance_tag (biased by one, high byte).
fn aac_program(b,index) {
    aac_bits(b,4);
    if aac_bits(b,2)!=1 || aac_bits(b,4)!=index || aac_bits(b,4)!=1 {return 0;}
    if aac_bits(b,17) {return 0;} // side, back, LFE, associated data, coupling
    if aac_bit(b) {aac_bits(b,4);}
    if aac_bit(b) {aac_bits(b,4);}
    if aac_bit(b) {aac_bits(b,3);}
    let channels=1+aac_bit(b);let tag=aac_bits(b,4);
    aac_skip(b,aac_left(b)&7);
    let count=aac_bits(b,8);
    if aac_error(b) || !aac_skip(b,8*count) {return 0;}
    return channels|((tag+1)<<8);
}

fn aac_config(b,asc,n) {
    aac_reader(b,asc,n);
    if aac_bits(b,5)!=2 {return 0;}
    let index=aac_bits(b,4);
    if index==15 {
        let hz=aac_bits(b,24);index=0;
        while index<13 && aac_frequency(index)!=hz {index=index+1;}
    }
    let channels=aac_bits(b,4);
    if index>12 || channels>2 {return 0;}
    if aac_bits(b,2) {return 0;} // 1024 samples, no core dependency
    let extension=aac_bit(b);
    if !channels {
        let program=aac_program(b,index);if !program {return 0;}
        channels=program&255;store64(b+88,program>>8);
    }
    if extension && aac_bit(b) {return 0;}
    // FFmpeg commonly writes the sync extension with sbrPresentFlag=0.
    if aac_left(b)>=11 {
        let sync=aac_bits(b,11);
        if sync && (sync!=0x2b7 || aac_bits(b,5)!=5 || aac_bit(b)) {return 0;}
    }
    while aac_left(b) {if aac_bit(b) {return 0;}}
    if aac_error(b) {return 0;}
    store64(b+32,aac_frequency(index));store64(b+40,channels);
    store64(b+48,index);store64(b+56,0x1f2e3d4c);
    store64(b+64,aac_offsets(b+256,index,0));
    store64(b+72,aac_offsets(b+672,index,1));
    return 1;
}

// The decoder copies the configuration it needs. Release with aac_close.
fn aac_open(asc,n) {
    if asc<=0 || n<2 || n>65536 {return 0;}
    let b=alloc(204800);if b<=0 {return 0;}
    if !aac_config(b,asc,n) {return aac_close(b);}
    aac_books(b);aac_tns_init(b);
    aac_plan(b+77824,1024);aac_plan(b+110592,128);
    return b;
}

fn aac_pair(b,l,r) {
    let common=aac_bit(b);store64(b+80,common);
    if common {
        if !aac_info(b,l) {return 0;}
        bytes_copy(r,l,56);
        let mode=aac_bits(b,2);if mode==3 {return 0;}
        let count=load64(l+16)*load64(l+40);
        if mode==1 {
            let i=0;
            while i<count {store8(b+128+i,aac_bit(b));i=i+1;}
        }else {bytes_fill(b+128,mode==2,count);}
    }
    return aac_ics(b,l,common,0) && aac_ics(b,r,common,common);
}

fn aac_stereo(b,l,r) {
    let offsets=load64(l+32);let base=0;let group=0;let index=0;
    while group<load64(l+40) {
        let len=load8(l+48+group);let band=0;
        while band<load64(l+16) {
            let ms=load8(b+128+index);let book=load8(r+64+index);
            let gain=load64(r+192+8*index);
            if book>=14 && ((book==14)^ms) {gain=aac_neg(gain);}
            if book>=14 || (ms && book<13 && load8(l+64+index)<13) {
                let w=0;
                while w<len {
                    let i=1024*(base+w)+8*load64(offsets+8*band);
                    let end=1024*(base+w)+8*load64(offsets+8*band+8);
                    while i<end {
                        let p=l+4096+i;let q=r+4096+i;
                        let a=load64(p);let z=load64(q);
                        if book>=14 {store64(q,aac_mul(a,gain));}
                        else {
                            store64(p,aac_add(a,z));store64(q,aac_sub(a,z));
                        }
                        i=i+8;
                    }
                    w=w+1;
                }
            }
            band=band+1;index=index+1;
        }
        base=base+len;group=group+1;
    }
    return 0;
}

fn aac_data_stream(b) {
    aac_bits(b,4);let align=aac_bit(b);let count=aac_bits(b,8);
    if count==255 {count=count+aac_bits(b,8);}
    if align {aac_skip(b,aac_left(b)&7);}
    return aac_skip(b,count*8);
}
fn aac_fill(b) {
    let count=aac_bits(b,4);
    if count==15 {count=14+aac_bits(b,8);}
    if !count {return 1;}
    let kind=aac_bits(b,4);
    if kind==13 || kind==14 {return 0;} // SBR, with or without CRC
    return aac_skip(b,count*8-4);
}

fn aac_packet(b,l,r,channels) {
    let found=0;let tag=load64(b+88);
    while !aac_error(b) {
        let id=aac_bits(b,3);
        if id==7 {return found && aac_left(b)<8;}
        if id==6 {if !aac_fill(b) {return 0;}}
        else if id==5 {
            let program=aac_program(b,load64(b+48));
            if found || (program&255)!=channels || (tag && tag!=(program>>8)) {return 0;}
            tag=program>>8;
        }
        else if id==4 {if !aac_data_stream(b) {return 0;}}
        else {
            if found || id!=channels-1 {return 0;}
            let current=1+aac_bits(b,4);
            if tag && tag!=current {return 0;}
            if !id {if !aac_ics(b,l,0,0) {return 0;}}
            else if !aac_pair(b,l,r) {return 0;}
            found=1;
        }
    }
    return 0;
}

// Returns 1024 interleaved S16LE samples per channel, borrowed until
// the next decode or close. A malformed unit leaves overlap, previous
// window shapes, noise state and the last PCM block untouched.
fn aac_decode(a,packet,n) {
    if a<=0 || packet<=0 || n<1 || n>1048576 {return 0;}
    let channels=aac_channels(a);let l=a+32768;let r=a+53248;
    aac_reader(a,packet,n);
    if !aac_packet(a,l,r,channels) {return 0;}
    aac_dequantize(a,l);
    if channels==2 {
        aac_dequantize(a,r);
        if load64(a+80) {aac_stereo(a,l,r);}
        aac_tns_apply(r);
    }
    aac_tns_apply(l);
    aac_synthesize(a,l,a+73728,2*channels);
    if channels==2 {aac_synthesize(a,r,a+73730,4);}
    return a+73728;
}
