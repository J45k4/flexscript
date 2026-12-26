// AV1 sample boundaries, shared by the muxer and random access reader.
// The muxer needs just the first 304 bytes of the sequence reader, with
// dimensions and a borrowed sequence OBU. It never allocates a decoder.
import "av1_dec_state.flex";
import "av1_dec_bits.flex";
import "av1_dec_config.flex";

fn vid_av1_config(d,p,n,w,h) {
    store64(d+128,w);store64(d+136,h);
    return n>=6 && av1d_record(d,p,n);
}
// Find a size-delimited in-band sequence in IVF or an MP4 sync sample.
fn vid_av1_sequence_obu(d,p,n) {
    let end=p+n;
    while p<end {
        let next=av1d_obu(d,p,end,1);if !next {return 0;}
        let kind=load64(d+32);
        if kind==1 {return p;}
        if kind==2 {if load64(d+40) {return 0;}}
        else if !av1d_opaque(d,kind) {return 0;}
        p=next;
    }
    return 0;
}
// Return 1 for an independent shown key, 2 for another picture, 0 on error.
// The writer emits a single complete OBU_FRAME and repeats the sequence
// at each key. The reader also accepts separate headers and tile groups.
fn vid_av1_picture(d,p,n,writing) {
    let end=p+n;let seq=0;let frame=0;let start=p;let hidden=0;
    while p<end {
        let next=av1d_obu(d,p,end,0);if !next {return 0;}
        let kind=load64(d+32);let data=load64(d);let len=load64(d+40);
        if kind==1 {
            if frame || hidden || seq || len!=load64(d+168) || bytes_common_prefix(data,load64(d+160),len)!=len {return 0;}
            seq=1;
        }else if kind==6 || (!writing && kind==3) {
            if frame || !len {return 0;}
            frame=1;
            if !load8(d+256) {
                let flags=load8(data)>>4;
                if writing {
                    if flags==3 {frame=2;}else if flags!=1 {return 0;}
                }else {
                    // A hidden reference can precede the displayed picture
                    // in the same sample. Never start a seek in such a unit.
                    if flags>=8 {
                        // show_existing_frame, the reference index and
                        // optional display_frame_id precede trailing bits.
                        av1d_bits(d,4+load8(d+280));
                        if kind!=3 || !av1d_trailing(d) {return 0;}
                        return 2;
                    }
                    // A switch frame refreshes all slots but predicts
                    // from the previous stream, so it is never a seek key.
                    if !(flags&1) {hidden=kind;frame=0;}
                    else if flags!=1 || hidden {frame=2;}
                }
            }
            if !writing && frame {return frame;}
            if writing && ((frame==1)!=seq || len<2) {return 0;}
        }else if kind==4 && hidden==3 {
            if !len {return 0;}
        }else if kind==2 {
            if writing || p!=start || len {return 0;}
        }else if !av1d_opaque(d,kind) {return 0;}
        p=next;
    }
    return frame;
}
