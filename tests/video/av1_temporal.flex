// Failure after decoding a hidden frame must leave the entire input
// reference set intact. Include pixels, temporal fields, all CDFs,
// global motion coefficients, frame IDs, segmentation, deblocking deltas and showability.
fn av1d_test_snapshot_size(d) {
    return 136+8*(av1d_extra_size(d)+(load64(d+208)>>4));
}
fn av1d_test_refs(d) {
    let dst=h_take(av1d_test_snapshot_size(d));bytes_copy(dst,d+384,128);
    store64(dst+128,load64(d+304));let p=dst+136;let i=0;
    while i<8 {
        let slot=av1d_ref(d,i);h_assert(slot,"AV1 missing saved reference");
        bytes_copy(p,av1d_model(d,slot),AV1D_CDF_BYTES);p=p+AV1D_CDF_BYTES;
        bytes_copy(p,av1d_field(d,slot),load64(d+344));p=p+load64(d+344);
        bytes_copy(p,av1d_pic(d,slot),load64(d+208)*3/2);p=p+load64(d+208)*3/2;
        let n=load64(d+208)>>4;
        if load8(av1d_segment_state(d,slot)) {bytes_copy(p,av1d_segment_map(d,slot),n);}
        else {bytes_fill(p,0,n);}
        p=p+n;
        i=i+1;
    }
    return dst;
}
fn av1d_test_ids() {
    // libaom gray 32x32, 15-bit frame IDs and 14-bit deltas. An inter
    // picture with ID 56 refreshes index 1 after the key with ID 55.
    let cfg=h_unhex("81000c000a0b0000000227ffc0daf98040");
    let d=video_av1_decoder_open(cfg,17,32,32);h_assert(d,"AV1 frame ID configuration");
    let key=h_unhex("320e1001b8011b000004000000004020");
    let next=h_unhex("32263800e004080000000000000000000000000000000000000000000115e0000012000000008c70");
    h_assert(video_av1_decode(d,key,16),"AV1 frame ID key");
    let saved=av1d_test_refs(d);
    store8(next+15,1); // delta_frame_id_minus_1 for LAST
    h_assert(!video_av1_decode(d,next,40),"AV1 wrong reference ID");
    store8(next+15,0);
    h_assert(h_bytes(saved,av1d_test_refs(d),av1d_test_snapshot_size(d)),"AV1 ID rollback");
    let out=video_av1_decode(d,next,40);
    h_assert(out && av1d_test_checksum(out,1536)==0x073ef81f,"AV1 frame ID inter");
    h_assert(!video_av1_decode(d,next,40),"AV1 repeated current ID");
    h_assert(!video_av1_decode(d,h_unhex("1a03900730"),5),"AV1 wrong display ID");
    av1d_check_sample(d,"1a03900710",1536,0x073ef81f);

    // Move the key and its successor across the frame ID wrap point.
    store8(key+2,19);store8(key+3,255);store8(key+4,248);store8(next+4,0);
    h_assert(video_av1_decode(d,key,16) && video_av1_decode(d,next,40),"AV1 frame ID wraparound");
    av1d_check_sample(d,"1a03900010",1536,0x073ef81f);

    // A hidden switch frame followed by three hidden inter pictures
    // precedes the first display. Abort after its full refresh, then retry.
    av1d_check_sample(d,"320d1001b8017800000480000000e4",1536,0x073ef81f);
    let unit=h_cat3("32266000e08000000000000000000000000000000000000000000007fe8af0000009000000008c70",
                    "32262c00721004408102040810200000000000000000000000000000008af0000009000000008c70",
                    "32262c00740808404102040810200000800040002000120000000400028af0000009000000008c70");
    unit=h_cat3(unit,"32262c00760410404042040810200001000080004000240001000400048af0000009000000008c70",
                     "32263800f0044080808088102040000300018000c8004c00040008000d15e0000012000000008c70");
    saved=av1d_test_refs(d);
    h_assert(!video_av1_decode(d,h_unhex(unit),40) &&
             h_bytes(saved,av1d_test_refs(d),av1d_test_snapshot_size(d)),"AV1 switch rollback");
    av1d_check_sample(d,unit,1536,0x073ef81f);
    return video_av1_decoder_close(d);
}
fn av1d_test_reordered() {
    // libaom-av1, testsrc2=s=32x34:r=12, cpu-used=6, 16 displayed
    // frames. Checksums cover the complete dav1d and libaom YUV output.
    let d=video_av1_decoder_open(h_unhex("81000c000a0a000000022fe136be6010"),16,32,34);
    h_assert(d,"AV1 reordered configuration");
    let key=h_unhex("0a0a000000022fe136be601032e501140025600410810800b808f1a103872cbf8553053e2bc8a5feb05d1a31c790a63c2816b3aeee90ffc73cde56889f3ad936073b12a0e7b882b4ad2b9d0863d421d38a199565e8735bf0eed3070d412a242f15ac3f58ce1f13aacf832895499898e382eb2ea4f0f1dcbfdb50fd6d5265daaf3cd98cd59ebe982f8752b6342f3ddeffc75380f9cb1fcca92d2b2a37d020b4208f3b61a45543448b9d68ce59df92c4c23c520c7fdfb9607caf548c1ac74e9402550152cd63c5854c7070cc14a3a75217173f740759e6ed0da9457b65a8957cf97b11f8bfc56939703b98abb55a5fdd528c714ce8");
    let first=h_unhex("327c29077020000011a720145080082eb80200f237df19d34e7e9ebaf27a4a65859c88c0d29c315267d3345d6d98a13bdf90af601c6de0882a6b2aded69ab52cc60ea6c5720139e05bccad098c1bfe6418a38a18b886102a9aeb03a1f8d220dcaf0c592debbefc35ead6d337cf988b6b64af7b6c2f3cd8ae94ddd8fcf98032492903f040001011a620145082082eb80200efc2fe522d27018ac2eb5a2cc06384db4535320627e17bac5cbee563976f5fd838230824f66aa73a4c57797cc98383cc0f70bf7e21f0e78032352901c080002051ace0145080092eb80200f24fba62e2469be08f3378f6c60910994e0b4bf2d3285975f0cf6aeaded0f30ed28e45ac32133301e200006886bf805142002400000800afe0");
    let show=h_unhex("1a01b8");
    h_assert(!video_av1_decode(d,show,3),"AV1 show absent reference");
    let out=video_av1_decode(d,key,244);
    h_assert(out && av1d_test_checksum(out,1632)==0xf37013b5,"AV1 reordered key");
    h_assert(!video_av1_decode(d,show,3),"AV1 cannot re-show a shown key");
    // Three hidden pictures (14, 7, 3) precede displayed picture 1.
    h_assert(!video_av1_decode(d,first,256),"AV1 hidden pictures without display");
    h_assert(!video_av1_decode(d,show,3),"AV1 hidden-only failure rolled back");
    out=video_av1_decode(d,first,277);
    h_assert(out && av1d_test_checksum(out,1632)==0xf37013b5,"AV1 three hidden frames");
    av1d_check_sample(d,"321632020408006883600028a1001400000400ddac968e20",1632,0x2a4b13ce);
    h_assert(!video_av1_decode(d,h_unhex("3201b8"),3),"AV1 show in OBU_FRAME");
    h_assert(!video_av1_decode(d,h_unhex("1a01b0"),3),"AV1 show missing stop bit");
    h_assert(!video_av1_decode(d,h_unhex("1a01b81a01b8"),6),"AV1 two displays");
    out=video_av1_decode(d,show,3);
    h_assert(out && av1d_test_checksum(out,1632)==0x2a4b13ce,"AV1 existing picture");
    bytes_fill(out,0,1632);
    av1d_check_sample(d,"1a01b8",1632,0x2a4b13ce);
    av1d_check_sample(d,"323329028403b02051ab600c31000902b00200f270466667f1983bed9244d2d864ffb369ed881d3fb8b781e42f6d27ed32d0d8a76032213204300760c8836000186200145d700400f2509145d978a6a5e6dedbbeaac0ece6",1632,0xb2bf12d1);
    av1d_check_sample(d,"1a01e8",1632,0x1f2412f8);
    av1d_check_sample(d,"32123306220dd85486c00030c400280000080091",1632,0x1f2412f8);
    av1d_check_sample(d,"1a01a8",1632,0x7a2c12fa);
    // All eight indexes now name different pictures. A hidden and a
    // displayed picture replace two of them before the invalid suffix.
    let later=h_unhex("321929052202987651acc00c30000900000200f254385f12bb8a13321c3208210530bca35980186000125c100e00f276db1d70d9eb96e1b7e8ff");
    let saved=av1d_test_refs(d);
    h_assert(!video_av1_decode(d,later,58),"AV1 bad OBU after complete pictures");
    h_assert(h_bytes(saved,av1d_test_refs(d),av1d_test_snapshot_size(d)),"AV1 reference rollback");
    out=video_av1_decode(d,later,57);
    h_assert(out && av1d_test_checksum(out,1632)==0xbfce129d,"AV1 reordered retry");
    av1d_check_sample(d,"321233091006a0b886c00030c00028000008008e",1632,0xbfce129d);
    av1d_check_sample(d,"1a01d8",1632,0x9ca512a3);
    av1d_check_sample(d,"321729060405ec2851acc00c30020900000200ec1c241cfc703212330b220bd8c886c00030c008280000080086",1632,0x9ca512a3);
    av1d_check_sample(d,"1a01e8",1632,0xd9731223);
    av1d_check_sample(d,"3212330d208d28ec86b70030c008240000080084",1632,0xd9731223);
    av1d_check_sample(d,"1a0198",1632,0x797d11ca);
    av1d_check_sample(d,"3213330fc105a1bc06c00030c0082800000800b2e8",1632,0x797d11ca);
    // Seek back and recode the first hidden header using short signaling
    // (LAST=0, GOLDEN=1). Both point to the key. Keep the same tile bytes
    // in a separate OBU, then show that hidden picture in the same unit.
    h_assert(video_av1_decode(d,key,244),"AV1 reordered seek");
    let split=h_take(130);
    bytes_copy(split,h_unhex("1a102907702828d3900a284004175c010080226b"),20);
    bytes_copy(split+20,first+19,107);bytes_copy(split+127,h_unhex("1a0198"),3);
    store8(split+2,33);
    h_assert(!video_av1_decode(d,split,130),"AV1 hidden but not showable");
    store8(split+2,41);
    out=video_av1_decode(d,split,130);
    h_assert(out && av1d_test_checksum(out,1632)==0x797d11ca,"AV1 short references and split hidden frame");
    return video_av1_decoder_close(d);
}
fn av1d_test_hidden_key(d,inter) {
    // Recode the short red key with neutral Cr as a showable hidden
    // key stored at both indexes 1 and 2. First display an inter picture
    // using the old index 0. Showing the key then refreshes all indexes.
    let unit=h_take(36);
    bytes_copy(unit,h_unhex("1a07080311b0000054220908fad4719c6df6f20a"),20);
    bytes_copy(unit+20,inter,16);
    av1d_check_red(d,unit,36);
    h_assert(!video_av1_decode(d,h_unhex("1a01a8ff"),4),"AV1 rejected key display");
    av1d_check_sample(d,"1a01a8",6144,0x41e8786a);
    h_assert(!video_av1_decode(d,h_unhex("1a0198"),3),"AV1 hidden key shown twice");
    let out=video_av1_decode(d,inter,16);
    h_assert(out && av1d_test_checksum(out,6144)==0x41e8786a,"AV1 displayed key reset");
    // Fill each index with a separate neutral picture. Replace all
    // eight twice and start a third pass before displaying red. This
    // needs both complete maps, a candidate and reuse of retired slots.
    let fill=h_take(176);let many=h_take(425);let tail=h_unhex("56fa5084");let i=0;
    while i<17 {
        let mask=1<<(i&7);let header=many+24*i;
        bytes_copy(header,unit,20);store8(header+3,mask>>1);store8(header+4,17|((mask&1)<<7));
        if i<8 {bytes_copy(fill+20*i,header,20);}
        store8(header+10,13);bytes_copy(header+20,tail,4);i=i+1;
    }
    bytes_copy(fill+160,inter,16);bytes_copy(many+408,inter,16);store8(many+424,255);
    out=video_av1_decode(d,fill,176);
    h_assert(out && av1d_test_checksum(out,6144)==0x41e8786a,"AV1 full reference map");
    let saved=av1d_test_refs(d);
    h_assert(!video_av1_decode(d,many,425),"AV1 invalid suffix after seventeen hidden pictures");
    h_assert(h_bytes(saved,av1d_test_refs(d),av1d_test_snapshot_size(d)),"AV1 rolled back two full refreshes");
    av1d_check_red(d,many,424);
    return 0;
}
fn av1d_test_short_refs() {
    // Order-hint wrap, duplicate future and past hints, then exhaustion
    // of unused forward references requiring the earliest-frame fallback.
    let d=video_av1_decoder_open(h_unhex("81000c000a0a000000022fe136be6010"),16,32,34);
    h_assert(d && load8(d+264)==7 && load8(d+265),"AV1 temporal test configuration");
    store8(d+519,1);
    let hints=h_unhex("7e7c036605007c05");let i=0;
    while i<8 {store64(d+448+8*i,load8(hints+i));i=i+1;}
    h_assert(av1d_short_refs(d,5,3) && h_bytes(d+545,h_unhex("05000603020407"),7),"AV1 short reference order");
    h_assert(!av1d_short_refs(d,2,3) && !av1d_short_refs(d,5,2),"AV1 non-past LAST or GOLDEN");
    i=0;while i<8 {store64(d+448+8*i,i!=0);i=i+1;}
    h_assert(av1d_short_refs(d,0,0) && h_bytes(d+545,h_unhex("00000000010207"),7),"AV1 short reference fallback");
    // At exactly half a cycle, the second list supersedes a valid
    // candidate from the first but cannot be projected forwards.
    let m=av1d_mi(d,4,4);store8(m+4,1);store8(d+512,1);
    store8(d+545,0);store8(d+546,1);store64(d+456,65);
    av1d_save_field(d,1);
    h_assert(load64(av1d_field(d,1))==4294967296,"AV1 forward motion field");
    store8(m+3,2);av1d_save_field(d,1);
    h_assert(!load64(av1d_field(d,1)),"AV1 half-cycle motion field");
    return video_av1_decoder_close(d);
}
