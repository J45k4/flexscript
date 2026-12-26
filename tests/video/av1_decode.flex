// Independent libaom-av1 vectors, checked against libdav1d. No file
// access or external decoder is needed for the default native self-test.
import "../../scripts/lib/host.flex";
import "../../libs/video/av1_decode.flex";
import "av1_temporal.flex";

fn av1d_check_red(d,p,n) {
    let dst=video_av1_decode(d,p,n);h_assert(dst,"AV1 red picture");
    let i=0;
    while i<6144 {
        let v=62;if i>=4096 {v=102;}if i>=5120 {v=239;}
        h_assert(load8(dst+i)==v,"AV1 YUV plane layout");i=i+1;
    }
    return dst;
}
fn av1d_invalid_config(cfg) {
    let i=0;
    while i<18 {h_assert(!video_av1_decoder_open(cfg,i,64,64),"short av1C");i=i+1;}
    h_assert(!video_av1_decoder_open(cfg,18,62,64),"AV1 size mismatch");
    h_assert(!video_av1_decoder_open(cfg,18,63,64),"odd width");
    h_assert(!video_av1_decoder_open(cfg,18,16384,16384),"AV1 pixel bound");
    h_assert(!video_av1_decoder_open(cfg,1048577,64,64),"av1C length bound");
    i=0;
    while i<6 {
        let old=load8(cfg+i);let mask=1;
        if i==2 {mask=64;}else if i==4 {mask=128;}else if i==5 {mask=128;}
        store8(cfg+i,old^mask);
        h_assert(!video_av1_decoder_open(cfg,18,64,64),"invalid av1C fields");
        store8(cfg+i,old);i=i+1;
    }
    return 0;
}
fn av1d_test_packets() {
    // Shown key, two single-reference inter pictures, per-frame CDF
    // persistence. The sequence header is present in av1C and the key.
    let cfg=h_unhex("81000c000a0c00000002afff8b3040808041");
    let key=h_unhex("0a0c00000002afff8b304080804132131046c000014008fad4719c6df6f20a56fa5084");
    let first=h_unhex("320e30e0400000457800000440009910");
    let next=h_unhex("320e30008400004578000004400094c0");
    av1d_invalid_config(cfg);
    let d=video_av1_decoder_open(cfg,18,64,64);h_assert(d,"open AV1 Main");
    h_assert(!video_av1_full_range(d) && video_av1_matrix(d)==1,"AV1 BT.709");
    // A second handle uses full range, the same sample values and its
    // own references. The last frame OBU has no explicit size field.
    store8(cfg+17,97);
    let full=video_av1_decoder_open(cfg,18,64,64);
    h_assert(full && video_av1_full_range(full) && video_av1_matrix(full)==1,"AV1 full range");
    bytes_fill(cfg,0,18); // caller owns and may discard the record
    let unsized=h_unhex("7a0180301046c000014008fad4719c6df6f20a56fa5084");
    av1d_check_red(full,unsized,23);
    h_assert(!video_av1_decode(d,first,16),"AV1 missing reference");
    h_assert(!video_av1_decode(d,key,67108865),"AV1 packet length bound");
    let i=0;
    while i<35 {h_assert(!video_av1_decode(d,key,i),"AV1 truncated OBU");i=i+1;}
    i=1;
    while i<19 {
        store8(key+15,i);
        // At length 15 the prefix itself forms a different complete tile
        // with neutral Cr, also accepted by libaom and dav1d.
        if i!=15 {h_assert(!video_av1_decode(d,key,16+i),"AV1 truncated frame payload");}
        i=i+1;
    }
    store8(key+15,19);store8(key+13,0);
    h_assert(!video_av1_decode(d,key,35),"AV1 changed sequence");
    store8(key+13,65);
    let two=h_take(51);bytes_copy(two,key,35);bytes_copy(two+35,first,16);
    h_assert(!video_av1_decode(d,two,51),"AV1 multiple pictures");
    h_assert(!video_av1_decode(d,first,16),"AV1 failed unit published a reference");
    let out=av1d_check_red(d,key,35);
    bytes_fill(out,0,6144); // caller output must not alias a reference
    store8(first+15,0);
    h_assert(!video_av1_decode(d,first,16),"AV1 missing tile stop bit");
    store8(first+15,16);av1d_check_red(d,first,16);
    av1d_check_red(full,first,16);video_av1_decoder_close(full);
    h_assert(!video_av1_decode(d,h_unhex("32808080808080808000"),10),"AV1 overlong leb128");
    h_assert(!video_av1_decode(d,h_unhex("32ffffffff0f"),6),"AV1 oversized OBU");
    h_assert(!video_av1_decode(d,h_unhex("12001200"),4),"AV1 duplicate delimiter");
    h_assert(!av1d_obu(d,key,key,0),"AV1 empty OBU");
    let metadata=h_unhex("2a028080");
    h_assert(av1d_obu(d,metadata,metadata+4,0) && !av1d_opaque(d,5),"AV1 invalid metadata type");
    h_assert(!video_av1_decode(d,h_unhex("1a061046c0000150"),8),"AV1 missing tile group");
    av1d_check_red(d,next,16);
    // Split OBU_FRAME into a delimiter, OBU_FRAME_HEADER and OBU_TILE_GROUP.
    let split=h_unhex("12001a061046c0000150220d08fad4719c6df6f20a56fa5084");
    av1d_check_red(d,split,25);
    store8(split+11,14);h_assert(!video_av1_decode(d,split,25),"AV1 tile beyond packet");
    av1d_check_red(d,first,16);
    av1d_test_hidden_key(d,first);
    store8(key+15,15);out=video_av1_decode(d,key,31);
    h_assert(out && load8(out)==62 && load8(out+4096)==102 && load8(out+5120)==128,
             "AV1 shorter valid tile");
    return video_av1_decoder_close(d);
}
fn av1d_test_wht() {
    // A 16x16 test pattern coded losslessly, exercising WHT, AC signs,
    // coefficient escape values and subsampled colour. All three decoded
    // frames match this complete planar reference from dav1d.
    let config=h_unhex("81000c000a0c000000019ff8a30408080410");
    let key=h_unhex("0a0c000000019ff8a3040808041032dc02104000c9674a5f687a9cdae8f8dc62bf0f9c0a4019398fd032d6d2619b70f901ebaea415a3b1437ffea5217fffe8e35ddb582be9e4b40dfdb13ead604be5d7e9d6d1deb03d79fe1c320b4eee83759e32f6efa7d1578ff597221397555544563ed2f74421090de4168191bd164e93a3942651b91348dc879ffcffe33232fe9f58caea6e2b49812e143cd784c715cf64a6ab6a608dd64c42816c5c7cf60fe7ffd82be995ac1d35da87cfb35db09e3aa5abc36599e1abfe504fd9b11b1baa424a0cd231316b2033bf7d326cedc286e7dbd49b10ff081415198e68934eae5a3594b665a39e40e3dd6d140a7f4583a9e0b5232658c338a04bc262f0e6cbb426c45d75190166a379049485034b3cb3c56a0d2970e2c7bd51064f90059e4e250083fa7623d7a3e2026dd1ceb85cf7e48edb30cde90ffd8fdeb26b7383a955612d9307eb56d4fcd5053408a23f71eacbfc2c2f16626774f91e30fbb5deab7c80");
    let expected=h_unhex("36363636363636361f1f1f1f4e4ebcbc36363636363636361f1f1f1f4e4ebcbc3636191919191919131313131e1e39393636191919191919131313131e1e39393636191919191919131313131e1e39393636191919191919131313131e1e3939363619191a1a8b8b8c8c15151f1f8e8e363619191a8c8b211e8c8d151f8a8e363e3e1b1b8c8c404013138c8c8c8c39393e3e1b1b8c8c404013138c8c8c8c39393e3e1b1b8c8c408f8d198c8c8c8c36903e3e1b1b8c8c408f8d198c8c8c8c36903e3e1b1b8c8c404013138c8c8c8c39393e3e1b1b8c8c404013138c8c8c8c39393e3e1b1b34948d3f1e8c8d151f8a8e363e3e1b1b34348d8d8c8c15151f1f8e8ee2e2e2e2efefd599e29898989b9b9486e29898989b9b9486e298805b5d837e5566793b659b3b3b8666793b5a733b3b6666793b659b3b3b866679684d5d837e55adadadad7575e50fad8a8a8a7d7d9864ad8a8a8a7d7d9864ad8a96afab8ba2a6ef9bbc827dbcbc64ef9bbc9e9abcbc8fef9bbc827dbcbc64ef9b7cadab8ba2a6");
    let d=video_av1_decoder_open(config,18,16,16);h_assert(d,"AV1 lossless config");
    let out=video_av1_decode(d,key,365);
    h_assert(out && bytes_common_prefix(out,expected,384)==384,"AV1 WHT key");
    out=video_av1_decode(d,h_unhex("320b30e0400000410000007690"),13);
    h_assert(out && bytes_common_prefix(out,expected,384)==384,"AV1 WHT inter");
    out=video_av1_decode(d,h_unhex("320b3000840000410000007540"),13);
    h_assert(out && bytes_common_prefix(out,expected,384)==384,"AV1 WHT primary CDF");
    return video_av1_decoder_close(d);
}
// Adler-32 of the entire packed picture, using the YUV frames
// decoded by dav1d as the independent reference.
fn av1d_test_checksum(p,n) {
    let a=1;let b=0;
    while n {a=(a+load8(p))%65521;b=(b+a)%65521;p=p+1;n=n-1;}
    return (b<<16)|a;
}
fn av1d_test_segments() {
    // rav1e 128x64, one flat and one striped half. The first key uses
    // quantizer offsets -14, +17, +17. Both inter frames inherit them.
    let cfg=h_unhex("811f0c000a0d000000f997ffe210ac8101028a");
    let key=h_unhex("0a0d000000f997ffe210ac8101028a32681002448ec5ff78f4bf900844042200000000000000008208aa8000064d02b0a4770718ffdc3212ed76777ab4e3d8db949e0aeb06e4f094addef7efd19e5e0c3b7e520ae6b1f6afc777288a1585bf467267c9804e3ec0738bdc9464db53142b10a5a6447e46e13790");
    let unit=h_unhex("321828090800800202708ec0fa746cb000008200aac00018ed103218300a20014010050321fef0e6da600002041155400018ed10ff");
    let d=video_av1_decoder_open(cfg,19,128,64);
    h_assert(d && video_av1_matrix(d)==5,"AV1 BT.470BG");
    let yuv=video_av1_decode(d,key,121);
    h_assert(yuv && av1d_test_checksum(yuv,12288)==0xbea462b1,"AV1 segmented key");
    h_assert(load64(av1d_segment(d,0))== -14 && load64(av1d_segment(d,1))==17,"AV1 segment Q deltas");
    let saved=av1d_test_refs(d);
    h_assert(!video_av1_decode(d,unit,53),"AV1 invalid suffix after segmented frames");
    h_assert(h_bytes(saved,av1d_test_refs(d),av1d_test_snapshot_size(d)),"AV1 segment map rollback");
    yuv=video_av1_decode(d,unit,52);
    h_assert(yuv && av1d_test_checksum(yuv,12288)==0xbea462b1,"AV1 segment feature inheritance");
    av1d_check_sample(d,"1a01c8",12288,0xbea462b1);
    return video_av1_decoder_close(d);
}
fn av1d_test_filtered() {
    // libaom-av1, testsrc2=s=64x48:r=12, cpu-used=6, crf=30,
    // lag-in-frames=0. Palette-coded blocks, deblocking, CDEF, and
    // temporal motion prediction on changing content.
    let config=h_unhex("81000c000a0d00000002aff79b5f3204040208");
    let key=h_unhex("0a0d00000002aff79b5f3204040208329105140021a0000080008080d8786e37deb51ef34b3d25fa5b7541902b9339495be5036ddf2d4d7fffa2268f590492b38d1a07486c2b435da87d570358ff18d0ff7671f0c15722d6a8d4f3cc77667a6521d8d14f9b18e01f8efef6c280b93754714735a6dd6c97c5ed9e4b5f000313fba6cb79775c1398f110127e471de9a730e486a023b8f69a60a90e637be80e77227b82b2f9fcfcfd592efdf2a077bb29e848bf35b64be14959d03afc62c30ea64dfe9ee8a19ba182a53c768e8dae762a6df8046ace2879cf0e34a3f18629a1865db301a6a3b9b7067ceb89731a94cc3bbe846b42054e4316e34e69764bba7420a2dade15d445f2df95a59a4c14b1fa1eed8502a7f9489112d5c2fd518839e2dd548f426c469543c96bf2907dcfe0cb97f55ff93f26ba6928249dff7878fee49767c3fc126b6f8999a13385e8977ed1b8e2930c2402be138a0b672c2e93f1a9c63bf8edd47ea65f0e583fcc87fdfdc853bc50c402b57eda387cd40b86acfd9cbe69fca0fdd38135986b9edd80196c58f9e5dc843e73ccc4d1e2c3ab519d2fcdc8265f681d2c92aeb846cd1ce546d2e7d7983e560a5b75b23c883ea75aa128399ea877cf22ddbe205818b3dd393fd0240d10f02313792ec7fb0448aae4d5a63c3fab88b4c9f0f1ab534643f1b3eaccf16a5d98cd4c0ccecedcdea9933895a1ddc12f3bd6fcbe37d7dd59994947293a410d0527eb92ab57292e64407a1bf0a85a18e813a29df49fb7824ce2a72d99caea5e36886999f81ceb4ea53aedfd7bada8ca10bf6103b030f978547a8b40821b420846b3cf98166329524f9c27882257ddd838eca67b4b0128048d454da98e4e8156e4e4baa51f49c9399c9b42e5ac85bcbae51eae5ea81b8189fead1c07c28593b801eb94157191648ca444153aff68611f372c20a0");
    let inter=h_unhex("32123301e040000006bc00000240000080009910");
    let next=h_unhex("3232320200820000235e001044811205700400de846d6c07fb09b4488afe6dec28c4c9f5810386335d8388f61df2a39c3aaf8bec");
    let parser=h_take(304);store64(parser+128,64);store64(parser+136,48);
    let inferred=h_unhex("ffffffff");
    h_assert(av1d_obu(parser,config+4,config+19,0) && av1d_sequence_info(parser,inferred,1) &&
             h_bytes(inferred,config,4),"AV1 inferred configuration");
    store8(inferred,13);store64(parser+128,62);
    h_assert(av1d_obu(parser,config+4,config+19,0) && !av1d_sequence_info(parser,inferred,1) &&
             load8(inferred)==13,"AV1 failed inference does not publish");
    let d=video_av1_decoder_open(config,19,64,48);h_assert(d,"AV1 filtered configuration");
    let out=0;
    out=video_av1_decode(d,key,675);
    h_assert(out && av1d_test_checksum(out,4608)==0xc6b44fa1,"AV1 filtered key");
    out=video_av1_decode(d,inter,20);
    h_assert(out && av1d_test_checksum(out,4608)==0xc6b44fa1,"AV1 filtered inter");
    out=video_av1_decode(d,next,52);
    h_assert(out && av1d_test_checksum(out,4608)==0xd9ff4f1c,"AV1 filtered next");
    return video_av1_decoder_close(d);
}
fn av1d_check_sample(d,hex,size,expected) {
    let dst=video_av1_decode(d,h_unhex(hex),h_len(hex)/2);
    h_assert(dst && av1d_test_checksum(dst,size)==expected,"AV1 decoded picture checksum");
    return 0;
}
fn av1d_test_copy() {
    // A libaom key with repeating rectangles. The final superblock
    // copies from 305 luma pixels to its left. Changing bit 1 in the
    // penultimate byte moves a source inside the four-column delay.
    let d=video_av1_decoder_open(h_unhex("81000c000a0a000000042dfff7efe601"),16,384,64);
    h_assert(d,"AV1 intra block copy configuration");
    let key=h_unhex("0a0a000000042dfff7efe60132411400a80020e3bbb2fdc6079a7e4288831c6d31fb988e7683dfd534c964f2351e3d5e798180554a7b805d3fa98ed35101441246a4e0342a57544c871206dbe21580");
    store8(key+77,23);
    h_assert(!video_av1_decode(d,key,79),"AV1 invalid intra block copy source");
    store8(key+77,21);
    let out=video_av1_decode(d,key,79);
    h_assert(out && av1d_test_checksum(out,36864)==0xb73b4895,"AV1 intra block copy");
    return video_av1_decoder_close(d);
}
fn av1d_test_motion() {
    // libaom-av1 with lag-in-frames=0 and BT.709. One call per sample,
    // with an independent dav1d checksum over all three planes.
    // testsrc2=s=32x34:r=12, cpu-used=0, crf=32. Compound and OBMC.
    let d=video_av1_decoder_open(h_unhex("81000c000a0d000000022fe17efe6408080410"),19,32,34);
    h_assert(d,"AV1 motion configuration");
    av1d_check_sample(d,"0a0d000000022fe17efe640808041032d402140021e000008013c080f24d1784f4fd3dbf774771b1e1789adf96db2580f7745f1ee8648151cfd75aa5e0548818bd0e07ab85dc7455757cd045c76cb3babeb3969a8bf20365b31ef47454086b4da95e082530921eb4df840cf6fb02d29fe5fc0bfdb2409d3a65245959e37a1dbb3c8b6f7163b5812efce4fe853ce9cc71d36761366838db7d1268ff4fa3eafc42736636abaf0afcc0ff0b312d15b094ddf3fca9d60f50122dc02d984a0a826538e36e4da4bdce73dff7e2f78c357952c9a1dbf0fe2576ff7abffaca8242f89de6d6d487c538ffb001952b87705c22b35200f800a4d412f617337415ac3406b053858675f461aa15fb3b67c8804564b90149470745bd67b4b131499fc836083c234d3b3f224c7a7225c5416a39b9bee589bf965d8ab5e8de4c5ea73f70f2e4e4ac17438ff38bc612fcda83e8c3e6fb6ef8a66bc5d4e416498565de6bc826297c5ac177131e449c",1632,0xd80e077d);
    av1d_check_sample(d,"32123301e040000006c00000028000008000afe0",1632,0xd80e077d);
    av1d_check_sample(d,"32323202008200001d8000000501700500f220378e9a0201f950c848764f2e07032464e79c5d0addbf6c6df6e6352a44aab34f58",1632,0x630e07c7);
    av1d_check_sample(d,"321133030104400006c0000002800000800099",1632,0x630e07c7);
    av1d_check_sample(d,"322d320402068800036000000142e180a000f1b7520902f0194aa8b911e6267779c9854cf2798f6d030a979522f814",1632,0xb19c06dc);
    av1d_check_sample(d,"322732050408d0201d8000a10008509f605000f268564615253dff34f42bf515b1d5fd076f203d2130",1632,0xaec306d9);
    av1d_check_sample(d,"32123306080b184416c000508004280000080084",1632,0xaec306d9);
    av1d_check_sample(d,"32293207100d60688360002080021457b80400f2c6235826cb7271340026a1259bde0cee49fd4fda158e86",1632,0xe1a806cc);
    av1d_check_sample(d,"321e3208004fa88d1d80006200005018e06800f31751b202a695f490fae5cd7a",1632,0x382e0613);
    video_av1_decoder_close(d);
    // testsrc=s=130x74:r=12, cpu-used=6, crf=40. Local warping and
    // self-guided restoration on partial right and bottom superblocks.
    d=video_av1_decoder_open(h_unhex("81000c000a0d00000003b40c936be640808041"),19,130,74);
    h_assert(d,"AV1 motion configuration");
    av1d_check_sample(d,"0a0d00000003b40c936be64080804132ae08140020d0010440e21082bae020d7fdf4a8a799417da0ecca1c48379d85fe623cefc2f2ce36ffffe7549ca9615386e7c3228a4c8f2514746ba93c283ccca74fa9aa581e26ed0d501b4854012aca257c18c7551f36373c58bd1d239da5705b8484a121b2a724551592f4681ec02a2c3204281c72b84038087937676718d446423804730b7be593e56b5862ab19d843c57dc8ff1d16a518a80f7a09e581e50b69eaaa26059f9a45b6cd0f8974c582a311f601e2453aba3743277423262c3f24cbd2ee4fffe568fee6d8c52312b97d75de2d76c419f216f072b1fc925534b5f2f722dad600f209d191b4141ab4810b5ff065a9e0f93c384c4d7177a1efea51379006ec901a75f75c22de33c167b49b2d4e2c6b3916e2b34ef19991abb124ae2461ec7919821ccbd57e55440e3f04b0e0eb36417a4dfdc829d5304de752af6a50bf85ba39cf915bc5694fd839237daf4f016395eb4b3e642c90c0eb140d2ced846625eadc155c369d142992adda659f2b5b11e393928c1b5c41942ddcc2c675d61db1937bfe9c2b10b7fa13a13bbe10f67c61800f0c6ab5f0d138cc0b5e422313de4b4f47bf84a0875aab0eb02959e47d0f135167e59461a670a5be4f8db764d6bda9b9338bbbbf84dcfc84e5abaf7d2c2ddf7f003d88b74acb7abbc5771d5208d220ce355f6424a442fb79040878a27fa06bd252e00c9b70117980487f358c190f59786c81b391b76f073673ab8e3e9f520714cb987882cf52ed598595a474f58094df7b0cdf2393dfbaa4e382dac63ffb03d3e60746e5b4eb7d651211a8f6aba72f6fadced9c0b42d4817d2d5e02c1d2478452772188da05120d2a63ff31d4fc2842cdc9d9f79f590c5850d5fd8c260898916018b1977dbf30a170305c40bf75dd0986647b680fb652a9f7e1d1b5d7d75b9fcc588f744d03ed9be9db6dcd18b2a720be64898d7b38e5263b16866e294e8fbcee19210d4879c2a587e8e77f7e463453f0739b2e604b77d23435d7b02d015012f9a171bdf0286201aa46cd25a1a45acbdeb676b159a663d2122262496ebcd37260a5e42776c0015f06fd23fe0dec29d19af7a33eb7f0f7931079f99b4f7190d721146dad497d6ba2c9eb4493f3c11d52bcc6f14b9f17b0762a3fc7a3a1601be13db3b06849985b766fb50efd9377e1e3c5f6339b224e7a274e1c32f8624760e5d4216f9a10b928e5f8b5afc53b34f30450d29ffcc6a1a1750536bf0df615ddfc85a99bddcc526afd6da0a3baa66defa0d291f22b5ff45f686108c9d077d78bc31e0327469e2235e5428d63ebc1a8604a92f40a8d7ae6933f98fdf4fe720b451220f9073d1ca26cba27c6f83494a37dc9cb6afdc2ff578e5b2b1193885b0ccfdc013c242e390a4a8a475ab48796e5ecbb8c8f2252355ce2b680de15eb8b720a0de77574eda9796303a85ef108fff6216aaf83100c4d00c489f8c4c88750d75692c848baa0eb520b8e4a7b147dc58fcec90f42d96dd27d1a95a673a17c3a0",14430,0x0501bfd8);
    av1d_check_sample(d,"322c3201e0400000034a001658c4c500000100d00ae5b2edacb1a6ffd9d9dd455663218071f839f2255153009bc0",14430,0x646cc14c);
    av1d_check_sample(d,"3237320200820000034a001b6c44c517000100ce760c6cf76636b2ae0526988c443ce2171a3d53b3ddb5f97301337eaac535f4397879448383",14430,0xacfcbfae);
    av1d_check_sample(d,"3227320301044000034a00218484c500040100cb0f4b3dd7c3e941516e0209bd1becfe081259405e80",14430,0x5e6abff1);
    av1d_check_sample(d,"322f320402068800034a00218444c517000100c8a473efb28836faf6bcf63c372de7bf7f5554a08747b4df5ae2f5d99240",14430,0xcd25bc43);
    av1d_check_sample(d,"323f32050408d020034a001964cac51759874000ba3dbbad225d166a080ccd328b4594296be4ed5322eda96a8471b13e52b1f3bbbe9fb814a6685246b4696a1cd8",14430,0xf364bb32);
    return video_av1_decoder_close(d);
}
// Interop mode consumes the encoder test's length-prefixed av1C followed
// by samples. Output contains exactly one packed YUV picture per sample.
fn av1d_test_stream(argv) {
    let w=h_number(load64(argv+8));let h=h_number(load64(argv+16));
    let p=h_read(load64(argv+24));let end=p+h_file_size;
    h_assert(p && end-p>=4,"AV1 input");
    let n=vid_u32(p);p=p+4;h_assert(n<=end-p,"AV1 config length");
    let d=video_av1_decoder_open(p,n,w,h);h_assert(d,"AV1 config");p=p+n;
    while p<end {
        h_assert(end-p>=4,"AV1 prefix");n=vid_u32(p);p=p+4;
        h_assert(n<=end-p,"AV1 sample length");
        let out=video_av1_decode(d,p,n);h_assert(out,"AV1 decode");
        h_assert(h_write(1,out,w*h*3/2),"AV1 output");p=p+n;
    }
    return video_av1_decoder_close(d);
}
fn main(argc,argv) {
    h_environment(argc,argv);
    if argc==4 {return av1d_test_stream(argv);}
    h_assert(argc==1,"av1_decode [width height packets]");
    av1d_test_packets();av1d_test_wht();av1d_test_filtered();av1d_test_motion();av1d_test_copy();
    av1d_test_short_refs();av1d_test_reordered();av1d_test_segments();av1d_test_ids();
    h_assert(!video_av1_decode(0,0,0),"AV1 null decoder");
    return video_av1_decoder_close(0);
}
