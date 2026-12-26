// Native MPEG-4 AAC-LC. Supply exactly 1024 interleaved S16LE samples
// per channel on each call. Pad the last partial hop with zeros, then
// submit one more zero hop to drain the 1024-sample analysis delay.
import "aac.flex";
import "aac_enc_analysis.flex";
import "aac_enc_rate.flex";
import "aac_enc_write.flex";

// One mapping per encoder. No allocation or I/O on the frame path.
// 0 rate, 8 channels, 16 bits/s, 24 packet bytes, 32 fractional budget,
// 40 saved bits, 48 rate index, 56 window sequence, 64/72 band counts,
// 80 current bands, 88 groups, 96 grouping mask, 104/112 attacks,
// 120 first active hop seen, 128 ASC, 144 M/S mode, 152 max_sfb, 160/168 average
// and current rate/distortion multipliers, 176 previous shape, 184 error,
// 192 group lengths, 200 isolated attack, 208 estimated bits, 256/672
// offsets, 1024 Huffman codes, 32768/51200 packed tuple lengths, 57344
// gains, 61440 writer, 63488 packet, 65536/98304 plans, 102400 FFT,
// 110592 section costs, 111488 runs, 112000 gain search and 112128 trial
// costs (both reused for escape bounds during initialization), 139264 inverse
// quantization. Channels at 204800/270336, 240 band records at 335872.
//
// Within a channel, 0/8 high-pass history, 16 envelope, 24 global_gain,
// 32 previous attack, 40 TNS order, 48 bottom band, 56 filter gain,
// 64 reflection indices, 128 correlations, 256/384 predictor scratch,
// 4096 PCM, 20480 MDCT, 28672 grouped lines, 36864 powers, 45056 levels.
fn video_aac_open(rate,channels,bitrate_bps) {
    if channels<1 || channels>2 {return 0;}
    let index=0;
    while index<13 && aac_frequency(index)!=rate {index=index+1;}
    if index==13 || bitrate_bps<8000*channels || bitrate_bps>6*rate*channels {return 0;}
    let e=alloc(1318912);if e<=0 {return 0;}
    store64(e,rate);store64(e+8,channels);store64(e+16,bitrate_bps);
    store64(e+48,index);
    store64(e+64,aac_offsets(e+256,index,0));
    store64(e+72,aac_offsets(e+672,index,1));
    let asc=(2<<11)|(index<<7)|(channels<<3);
    store8(e+128,asc>>8);store8(e+129,asc);
    aace_tables(e);aac_tns_init(e);return e;
}
fn video_aac_config(e) {if e<=0 {return 0;}return e+128;}
fn video_aac_config_size(e) {if e<=0 {return 0;}return 2;}
fn video_aac_delay(e) {if e<=0 {return 0;}return 1024;}
fn video_aac_size(e) {if e<=0 {return 0;}return load64(e+24);}
fn video_aac_close(e) {
    if e>0 {syscall(11,e,1318912,0,0,0,0);}
    return 0;
}

// The nominal bit rate is an exact rational. Estimate how many bits
// this frame needs at the recent operating point and blend toward that
// budget. The integral of the rate error brings the stream back to the
// target. A short-block MDCT has eight times less energy per line.
fn aace_budget(e) {
    let rate=load64(e);let channels=load64(e+8);
    let numerator=1024*load64(e+16)+load64(e+32);
    let base=numerator/rate;store64(e+32,numerator%rate);
    let saved=load64(e+40);let budget=base;let avg=load64(e+160);
    if avg {
        let lambda=avg-((3*(load64(e+56)==2))<<52);
        let estimate=aace_measure(e,lambda);store64(e+208,estimate);
        budget=base+(estimate-base)*5/8;
    }
    if load64(e+112) || load64(e+56)==2 {
        if budget<base+base/5 {budget=base+base/5;}
    }
    if load64(e+200) && load64(e+56)!=2 {
        let burst=2*base;
        if saved<0 {burst=burst+saved/4;}
        if budget<burst {budget=burst;}
    }
    budget=budget+saved/24;
    if budget<base/2 {budget=base/2;}
    if budget>base*5/2 {budget=base*5/2;}
    // Taper both borrowing and repayment as the eight-hop balance
    // approaches its limit. Repeated attacks cannot erase rate debt.
    let limit=8192*load64(e+16)/rate;
    if budget>base+(limit+saved)/2 {budget=base+(limit+saved)/2;}
    if budget<base-(limit-saved)/2 {budget=base-(limit-saved)/2;}
    if budget>6144*channels {budget=6144*channels;}
    store64(e+40,saved+base);return budget;
}
fn aace_spend(e,bits) {
    let saved=load64(e+40)-bits;let limit=8192*load64(e+16)/load64(e);
    if saved>limit {saved=limit;}
    if saved<0-limit {saved=0-limit;}
    let lambda=load64(e+168)+((3*(load64(e+56)==2))<<52);
    if load64(e+152) && lambda>0x3f30000000000000 {
        let avg=load64(e+160);
        if avg {store64(e+160,avg+(lambda-avg)/8);}
        else if load64(e+120) {store64(e+160,lambda);}
        store64(e+120,1);
    }
    store64(e+40,saved);return 0;
}

// The packet remains valid until the next call or close. The two-byte
// AudioSpecificConfig is stable for the entire lifetime of the handle.
fn video_aac_frame(e,pcm) {
    if e<=0 || load64(e+184) {return 0;}
    store64(e+24,0);if pcm<=0 {return 0;}
    store64(e+184,1);
    let channels=load64(e+8);let c=0;let attack=0;
    while c<channels {
        attack=attack|aace_input(aace_channel(e,c),pcm+2*c,2*channels);c=c+1;
    }
    let seq=aace_sequence(e,attack);
    c=0;
    while c<channels {
        let ch=aace_channel(e,c);aace_transform(e,ch,seq);aace_tns(e,ch,attack);c=c+1;
    }
    aace_groups(e);aace_gather(e);
    c=0;
    while c<channels {
        let ch=aace_channel(e,c);let i=0;
        while i<load64(e+80)*load64(e+88) {
            aace_prepare_band(e,ch,aace_band(e,c,i));i=i+1;
        }
        c=c+1;
    }
    let budget=aace_budget(e);let bits=aace_allocate(e,budget);
    if bits>budget {return 0;}
    let bytes=aace_packet(e,bits);if !bytes {return 0;}
    aace_spend(e,bits);
    store64(e+24,bytes);store64(e+176,1);store64(e+184,0);
    return e+63488;
}
