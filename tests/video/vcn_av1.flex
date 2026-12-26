// Device-free checks of the VA-API AV1 headers and VCN packet conversion.
import "../../scripts/lib/host.flex";
import "../../libs/video/vcn_av1.flex";
import "../../libs/video/av1_decode.flex";

fn test_vcn_av1_open(s,e,w,h,gop) {
    bytes_fill(e,0,8192+256);
    store64(s+56,gop);store64(e+48,w);store64(e+56,h);store64(e+80,256);
    let n=vcn_av1_sequence(s,e);
    h_assert(n>6 && n<256 && bytes_load32(e+1540)==gop,"AV1 sequence and interval");
    bytes_store32(e+24,31);bytes_store32(e+36,42);bytes_store32(e+40,43);
    let d=video_av1_decoder_open(e+512,n,w,h);
    h_assert(d && !video_av1_full_range(d) && video_av1_matrix(d)==1,"AV1 crop and color");
    return d;
}
fn test_vcn_av1_header(s,e,d,t,qp,q,rows) {
    let p=e+6544;let pic=e+2688;let frame=t%video_encoder_interval(s);
    let n=vcn_av1_picture(s,e,t,qp);
    let prev=4294967295;if frame {prev=43-(t&1);}
    h_assert(n && load64(e+136)==!frame && bytes_load32(pic+4)==42+(t&1) &&
             bytes_load32(pic+8)==31 && bytes_load32(pic+12)==prev &&
             load8(pic+88)==q && load8(pic+261)==rows && load8(e+4097)==rows-1,
             "AV1 VA picture and reconstruction pair");
    // Simulate a decoded key with ID 0 in slot 1 so the parser can
    // resolve LAST without allocating or decoding a coded tile.
    store64(d+304,1);av1d_refresh(d,1,255);
    h_assert(av1d_obu(d,p,p+n,1)==p+n && load64(d+32)==6 && av1d_header(d) &&
             av1d_aligned(d) && load64(d+8)==load64(d+16) &&
             load8(d+512)==(frame!=0) && load8(d+519)==(frame&255) &&
             load8(d+526)==7*(!frame) && load8(d+527)==1+254*(!frame) &&
             load64(d+560)==q && load64(d+608)==1 && load64(d+616)==rows,
             "AV1 packed header, order hint and tile geometry");
    if rows==2 {
        // Check the header alone with the second tile selected for CDF
        // updates. One extra byte stands in for the compressed payload.
        let frame_obu=e+8192;bytes_copy(frame_obu,p,n);
        store8(frame_obu+1,load8(p+1)+1);store8(frame_obu+n,128);
        let bit=load64(e+808)+2;let at=frame_obu+3+(bit>>3);
        store8(at,load8(at)|(128>>(bit&7)));
        h_assert(av1d_obu(d,frame_obu,frame_obu+n+1,1) && vcn_av1_check_frame(e,d),
                 "AV1 driver-selected context tile");
    }
    return 1;
}
fn test_vcn_av1_headers(s,e) {
    let d=test_vcn_av1_open(s,e,322,182,257);
    test_vcn_av1_header(s,e,d,0,0,1,1);
    test_vcn_av1_header(s,e,d,1,1,1,1);
    test_vcn_av1_header(s,e,d,255,20,72,1);
    test_vcn_av1_header(s,e,d,256,51,251,1);
    test_vcn_av1_header(s,e,d,257,25,96,1);
    test_vcn_av1_header(s,e,d,258,26,101,1);
    video_av1_decoder_close(d);
    d=test_vcn_av1_open(s,e,4096,2304,1);
    test_vcn_av1_header(s,e,d,1,20,72,1);video_av1_decoder_close(d);
    d=test_vcn_av1_open(s,e,4096,2306,25);
    test_vcn_av1_header(s,e,d,0,20,72,2);
    test_vcn_av1_header(s,e,d,1,20,72,2);
    h_assert(load8(e+2688+390)==18,"AV1 first row has 19 of 37 superblocks");
    // The returned VCN key header can legally add another tile split.
    // The third byte carries two row increment bits and context tile 2.
    let raw=h_unhex("1000ab65009249241800010471c61800");let reader=e+4352;
    vcn_av1_picture(s,e,0,26);av1d_reader(reader,raw,16);store64(reader+40,16);
    h_assert(vcn_av1_check_frame(e,reader),"driver-selected four tile rows");
    store8(raw+2,170);av1d_reader(reader,raw,16);
    h_assert(!vcn_av1_check_frame(e,reader),"unexpected tile length width");
    return video_av1_decoder_close(d);
}
fn test_vcn_av1_packets(s,e) {
    // RX 9070 XT, Mesa 26.3.1, QP 20, solid limited-range black. The
    // driver reports 328x182 and uses non-minimal leb128 lengths. Add
    // an optional temporal delimiter to exercise both input forms.
    let key=h_unhex("12000a8e000000009a1e8f6a010e880808082032b5808000100089000c30c30300002084106180b45e34e6d874f233fd60c68568ef95bcb1d330468bd536b6b9b8754b056e7a436f40603a90e0");
    let inter=h_unhex("32a68080003002004000002448005145141800071c10420a00827523c8760d832e05dad129dfe6000e0cd7");
    let d=test_vcn_av1_open(s,e,322,182,3);let out=e+8192;let area=322*182;
    let black=h_take(area*3/2);bytes_fill(black,16,area);bytes_fill(black+area,128,area/2);
    vcn_av1_picture(s,e,0,20);
    let i=0;
    while i<77 {h_assert(!vcn_av1_packet(e,key,i),"AV1 truncated driver output");i=i+1;}
    let two=h_take(120);bytes_copy(two,key,77);bytes_copy(two+77,inter,43);
    h_assert(!vcn_av1_packet(e,two,120) && !vcn_av1_packet(e,key+19,58) &&
             !vcn_av1_packet(e,inter,43),"AV1 extra frame or missing sequence");
    store8(key+10,load8(key+10)^16);
    h_assert(!vcn_av1_packet(e,key,77),"AV1 changed coded grid");
    store8(key+10,load8(key+10)^16);
    store8(key+24,20);
    h_assert(!vcn_av1_packet(e,key,77),"AV1 frame size override");
    store8(key+24,16);
    store8(key+26,load8(key+26)^1);
    h_assert(!vcn_av1_packet(e,key,77),"AV1 driver ignored requested quantizer");
    store8(key+26,load8(key+26)^1);
    store64(e+80,76);store8(out+76,101);
    h_assert(!vcn_av1_packet(e,key,77) && load8(out+76)==101,"AV1 packet bound");
    store64(e+80,256);
    let n=vcn_av1_packet(e,key,77);
    h_assert(n==74 && h_bytes(out,e+516,16) && h_bytes(out+16,key+19,58) &&
             vid_av1_picture(d,out,n,1)==1,"AV1 canonical key sample");
    let yuv=video_av1_decode(d,out,n);
    h_assert(yuv && h_bytes(yuv,black,area*3/2),"AV1 cropped VCN key");
    vcn_av1_picture(s,e,1,20);
    h_assert(!vcn_av1_packet(e,key,77),"AV1 unexpected sequence");
    store8(inter,48);h_assert(!vcn_av1_packet(e,inter,43),"AV1 unsized frame");store8(inter,50);
    n=vcn_av1_packet(e,inter,43);
    h_assert(n==43 && h_bytes(out,inter,n) && vid_av1_picture(d,out,n,1)==2,"AV1 inter sample");
    yuv=video_av1_decode(d,out,n);
    h_assert(yuv && h_bytes(yuv,black,area*3/2),"AV1 cropped VCN inter");
    return video_av1_decoder_close(d);
}
fn main() {
    let s=h_take(184);let e=h_take(8192+256);
    test_vcn_av1_headers(s,e);test_vcn_av1_packets(s,e);
    h_print(1,"VCN AV1 headers, packet validation and native decoding passed\n");return 0;
}
