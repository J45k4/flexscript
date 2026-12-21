import "../../libs/test.flex";
import "../../libs/compositor/compositor.flex";
import "../../libs/render/rdna_film/common.flex";

fn ct_fill(p,n,value) {
    let i=0;
    while i<n {store64(p+i*8,value);i=i+1;}
    return p;
}

fn ct_display() {
    let rgb=alloc(32);let rgba=alloc(32);
    store64(rgb,film_pack(0,4096,65535));
    store64(rgb+8,film_pack(4096,0,4096));
    store64(rgb+16,film_pack(1,2,3));
    store64(rgb+24,film_pack(2048,8192,0));
    bytes_fill(rgba,0x55,32);
    ft_ok(comp_display(2,2,rgb,rgba+8,4096),"renderer RGB Q12 to display");
    ft_eq(bytes_load32(rgba+8),0xffffe800,"opaque RGBA order and filmic white");
    ft_eq(bytes_load32(rgba+12),0xffe800e8,"no channel crossing");
    ft_eq(bytes_load32(rgba+16),0xff010000,"black toe");
    ft_eq(load64(rgba),0x5555555555555555,"leading guard");
    ft_eq(load64(rgba+24),0x5555555555555555,"trailing guard");
    ft_ok(comp_display(2,2,rgb,rgba,0),"blackout");
    ft_eq(load64(rgba),0xff000000ff000000,"zero exposure preserves opacity");
    ft_ok(comp_display_curve(2,2,rgb,rgba,4096,COMP_TONE_REINHARD),"Reinhard");
    ft_eq(load8(rgba+1),188,"50 percent linear light to sRGB");
    ft_ok(comp_display_curve(2,2,rgb,rgba,2048,COMP_TONE_CLIP),"clip and encode");
    ft_eq(load8(rgba+1),188,"half gain before display encoding");
    ft_eq(load8(rgba+13),255,"HDR survives half gain");
    ft_ok(comp_display(1,1,rgb+16,rgba,1<<24),"twelve stops of exposure");
    ft_eq(load8(rgba),232,"smallest positive input reaches filmic unity");
    ft_ok(comp_display_curve(1,1,rgb,rgba,0x7fffffffffffffff,COMP_TONE_REINHARD),"maximum positive gain");
    ft_eq(bytes_load32(rgba),0xffffff00,"extreme exposure protects black and saturates light");
    ft_ok(!comp_display(1,1,rgb,rgba,-1),"invalid gain");
    ft_ok(!comp_display(1,1,0,rgba,4096),"missing beauty");
    ft_ok(!comp_display(0,2,rgb,rgba,4096),"empty frame");
    ft_ok(!comp_display(0x7fffffffffffffff,3,rgb,rgba,4096),"dimension arithmetic");
    let table=alloc(65536);let curve=0;
    while curve<3 {
        ft_ok(comp_display_lut(table,4096,curve),"build display LUT");
        let i=1;let monotone=1;
        while i<65536 {if load8(table+i)<load8(table+i-1) {monotone=0;}i=i+1;}
        ft_ok(monotone && !load8(table),"all 65536 codes monotone from black");
        curve=curve+1;
    }
    return 0;
}

fn ct_color() {
    ft_eq(comp_pack(-1,65536,8192),film_pack(0,65535,8192),"saturating renderer layout");
    let a=alloc(24);let b=alloc(24);let c=alloc(24);
    let one=comp_pack(4096,4096,4096);
    store64(a,comp_pack(1024,32768,4096));store64(a+8,one);store64(a+16,comp_pack(65535,0,0));
    ft_ok(comp_exposure(3,1,a,b,8192),"exposure pass");
    ft_eq(load64(b),comp_pack(2048,65535,8192),"saturates per lane");
    ft_ok(comp_exposure(3,1,a,b,0x7fffffffffffffff),"large linear gain");
    ft_eq(load64(b),0xffffffffffff,"highlights saturate without wrapping");
    ft_ok(comp_grade(3,1,a,b,one,0,4096,4096,737),"neutral grade");
    ft_eq(bytes_common_prefix(a,b,24),24,"neutral grade identical");
    ft_ok(comp_grade(1,1,a,b,comp_pack(8192,4096,2048),0x0400fc00ff00,4096,4096,0),"signed offsets");
    ft_eq(load64(b),comp_pack(1792,31744,3072),"slope then offset");
    ft_ok(comp_grade(3,1,a,b,one,0,0,4096,0),"monochrome");
    ft_eq(load64(b+16),comp_pack(13933,13933,13933),"Rec.709 red luma");
    ft_ok(comp_grade(3,1,a,b,one,0,4096,0,737),"zero contrast");
    ft_eq(load64(b),comp_pack(737,737,737),"contrast about pivot");
    ft_ok(comp_tonemap(3,1,a,b,4096,COMP_TONE_REINHARD),"linear display light");
    ft_eq(load64(b+8),comp_pack(2048,2048,2048),"middle value");
    ft_ok(comp_colorspace(3,1,a,b,COMP_REC709,COMP_ACESCG),"convert to AP1");
    ft_eq(load64(b+8),one,"white adaptation");
    ft_eq(load64(b+16),comp_pack(40179,4600,1351),"Rec.709 red to ACEScg");
    ft_ok(comp_colorspace(3,1,b,c,COMP_ACESCG,COMP_REC709),"convert from AP1");
    let i=0;let worst=0;
    while i<3 {
        let j=0;
        while j<3 {
            let delta=comp__abs(((load64(a+8*i)>>(16*j))&65535)-((load64(c+8*i)>>(16*j))&65535));
            if delta>worst {worst=delta;}
            j=j+1;
        }
        i=i+1;
    }
    ft_le(worst,2,"wide-gamut round trip within two Q12 steps");
    ft_ok(!comp_colorspace(1,1,a,b,7,0),"unknown primaries rejected");
    return 0;
}

fn ct_layers() {
    let z=alloc(40);let m=alloc(40);let a=alloc(40);let b=alloc(40);let c=alloc(40);
    let i=0;while i<5 {store64(z+i*8,i<<16);i=i+1;}
    ft_ok(comp_depth_mask(5,1,z,m,2<<16,2<<16,2<<16),"soft depth selection");
    ft_eq(load64(m),0,"sky excluded");
    ft_eq(load64(m+8),2048,"near feather");
    ft_eq(load64(m+16),4096,"focus selected");
    ft_eq(load64(m+24),2048,"far feather");
    ft_eq(load64(m+32),0,"far limit");
    ft_ok(comp_id_mask(5,1,z,m,0),"background selection");
    ft_eq(load64(m),4096,"zero ID selected");
    ft_ok(comp_invert_mask(5,1,m,m),"in-place invert");
    ft_eq(load64(m+8),4096,"invert");
    store64(a,0x400000000000);store64(a+8,0xc00000000000);store64(a+16,0x200000000000);
    ft_ok(comp_normal_mask(4,1,a,m,0x400000000000,0,16384),"normal dot product");
    ft_eq(load64(m),4096,"positive axis");
    ft_eq(load64(m+8),0,"negative normal");
    ft_eq(load64(m+16),2048,"cosine key");
    ft_eq(load64(m+24),0,"absent normal");
    ct_fill(a,5,comp_pack(1024,1024,1024));ct_fill(b,5,comp_pack(6144,0,2048));
    ft_ok(comp_luma_mask(5,1,a,m,0,2048),"linear luma key");
    ft_eq(load64(m),2048,"midpoint");
    ft_ok(comp_mask_combine(5,1,m,m,c,COMP_MASK_INTERSECT),"soft intersection");
    ft_eq(load64(c),1024,"coverage product");
    ft_ok(comp_mask_combine(5,1,m,m,c,COMP_MASK_UNION),"soft union");
    ft_eq(load64(c),3072,"combined coverage");
    ft_ok(comp_mask_combine(5,1,c,m,c,COMP_MASK_SUBTRACT),"in-place mask subtraction");
    ft_eq(load64(c),1536,"uncovered portion");
    ft_ok(comp_mix(5,1,a,b,m,c,2048,COMP_OVER),"masked mix");
    ft_eq(load64(c),comp_pack(2304,768,1280),"opacity times mask");
    ft_ok(comp_mix(5,1,a,b,0,c,4096,COMP_ADD),"add");
    ft_eq(load64(c),comp_pack(7168,1024,3072),"additive light");
    ft_ok(comp_mix(5,1,a,b,0,c,4096,COMP_MULTIPLY),"multiply");
    ft_eq(load64(c),comp_pack(1536,0,512),"Q12 product");
    ft_ok(comp_mix(5,1,a,b,0,c,4096,COMP_SUBTRACT),"subtract");
    ft_eq(load64(c),comp_pack(0,1024,0),"no cross-lane borrow");
    ft_ok(comp_mix(5,1,a,b,0,c,4096,COMP_DIFFERENCE),"difference");
    ft_eq(load64(c),comp_pack(5120,1024,1024),"absolute difference");
    store64(a,32768);store64(b,16384);
    ft_ok(comp_mix(1,1,a,b,0,c,1024,COMP_MULTIPLY),"unclipped HDR blend");
    ft_eq(load64(c),57344,"clip only after mixing");
    store64(a,comp_pack(0,2048,0));store64(b,comp_pack(2048,0,0));
    ft_ok(comp_over(1,1,a,m,b,m,c,m),"Porter-Duff");
    ft_eq(load64(c),comp_pack(2048,1024,0),"premultiplied over");
    ft_eq(load64(m),3072,"resulting alpha");
    ct_fill(m,5,2<<16);
    ft_ok(comp_z_merge(5,1,a,z,b,m,c,m),"depth merge");
    ft_eq(load64(c),load64(b),"far sky replaced");
    ft_eq(load64(c+8),load64(a+8),"nearer first wins");
    ft_eq(load64(c+16),load64(a+16),"equal depths stable");
    ft_eq(load64(m+32),2<<16,"merged depth");
    return 0;
}

fn ct_filters() {
    let a=alloc(49*8);let b=alloc(49*8);let z=alloc(49*8);
    let gray=comp_pack(2345,2345,2345);let center=24*8;
    ct_fill(a,49,gray);
    ft_ok(comp_blur(7,7,a,b,100),"oversized blur kernel");
    ft_eq(bytes_common_prefix(a,b,49*8),49*8,"DC preserved at edges");
    ct_fill(a,49,0);store64(a+center,comp_pack(36864,0,0));
    ft_ok(comp_blur(7,7,a,b,1),"blur");
    ft_eq(load64(b+center),4096,"3x3 impulse");
    ft_eq(load64(b+center-8),4096,"blur support");
    ft_eq(load64(b+center-16),0,"outside support");
    ft_ok(comp_glare(7,7,a,b,4096,4096,2),"bright pass");
    ft_gt(load64(b+center-8),0,"colored halo");
    ft_eq(load64(b+center-8)>>16,0,"hue preserved");
    ft_gt(load64(b+center),load64(a+center),"add glare");
    ft_eq(load64(b),0,"bounded support");
    ft_ok(comp_glare(7,7,a,b,8192,4096,2),"threshold off");
    ft_eq(bytes_common_prefix(a,b,49*8),49*8,"below threshold unchanged");
    ct_fill(z,49,2<<16);
    ft_ok(comp_dof(7,7,a,z,b,2<<16,3),"focal plane");
    ft_eq(bytes_common_prefix(a,b,49*8),49*8,"focused detail preserved");
    ct_fill(z,49,0);
    ft_ok(comp_dof(7,7,a,z,b,2<<16,2),"far sky disk");
    ft_gt(load64(b+center-8),0,"blurred highlight");
    ft_lt(load64(b+center),load64(a+center),"reduced peak");
    store64(z+center,65536);
    ft_ok(comp_dof(7,7,a,z,b,2<<16,2),"near/far boundary");
    ft_eq(load64(b+center-8),0,"no foreground contamination");
    ft_eq(load64(b+center),load64(a+center),"no sky contamination");
    ft_ok(!comp_dof(7,7,a,z,a,2<<16,1),"unsafe alias rejected");
    ft_ok(!comp_dof(7,7,a,z,b,2<<16,33),"radius bounded");
    return 0;
}

fn ct_motion() {
    let a=alloc(25*8);let b=alloc(25*8);let v=alloc(25*8);let prev=alloc(25*8);
    let z=alloc(25*8);let oldz=alloc(25*8);let ids=alloc(25*8);let oldids=alloc(25*8);
    let i=0;
    while i<25 {store64(a+i*8,comp_pack(i*100,i*200,i*300));i=i+1;}
    ft_ok(comp_distort(5,5,a,b,0,0),"identity radial map");
    ft_eq(bytes_common_prefix(a,b,25*8),25*8,"distortion identity at edges");
    ft_ok(comp_distort(5,5,a,b,65536,0),"radial mapping");
    ft_eq(load64(b+12*8),load64(a+12*8),"center fixed");
    ft_eq(load64(b+24*8),0,"black outside image");
    ft_gt(comp_r(load64(b+13*8)),comp_r(load64(a+13*8)),"outward bilinear sampling");
    ft_ok(!comp_distort(5,5,a,a,0,0),"unsafe warp alias rejected");
    ct_fill(a,5,0);store64(a+16,4096);ct_fill(v,5,4<<16);
    ft_ok(comp_motion_blur(5,1,a,v,b,4096,2),"symmetric shutter");
    ft_eq(load64(b+8),2048,"left shutter tap");
    ft_eq(load64(b+16),0,"even stratum centers");
    ft_eq(load64(b+24),2048,"right shutter tap");
    ft_ok(!comp_motion_blur(5,1,a,v,b,4096,0),"empty shutter rejected");
    ct_fill(v,5,0);ct_fill(a,5,0);store64(a+8,4096);store64(a+16,1024);store64(a+24,4096);
    ct_fill(prev,5,0);store64(prev+8,3072);store64(prev+16,1024);store64(prev+24,8192);
    ct_fill(z,5,65536);ct_fill(oldz,5,65536);ct_fill(ids,5,5);ct_fill(oldids,5,5);
    store64(v+16,32768);
    ft_ok(comp_temporal(5,1,a,prev,v,z,oldz,ids,oldids,b,2048,128),"subpixel temporal");
    ft_eq(load64(b+16),1536,"rightward motion samples half a pixel to the left");
    store64(oldids+8,6);
    ft_ok(comp_temporal(5,1,a,prev,v,z,oldz,ids,oldids,b,4096,128),"partial disocclusion");
    ft_eq(load64(b+16),1024,"foreign tap rejected");
    store64(oldids+8,5);store64(v+16,65536);store64(oldz+8,70000);
    ft_ok(comp_temporal(5,1,a,prev,v,z,oldz,ids,oldids,b,4096,128),"depth rejection");
    ft_eq(load64(b+16),1024,"history depth disagreement");
    store64(oldz+8,67584);
    ft_ok(comp_temporal(5,1,a,prev,v,z,oldz,ids,oldids,b,4096,128),"depth threshold inclusive");
    ft_eq(load64(b+16),3072,"relative depth tolerance");
    store64(v+16,0xffff0000);
    ft_ok(comp_temporal(5,1,a,prev,v,0,0,0,0,b,4096,0),"clip history");
    ft_eq(load64(b+16),4096,"history clamped to current neighborhood");
    store64(v+16,-65536<<32);
    ft_ok(comp_temporal(5,1,a,prev,v,0,0,0,0,b,4096,0),"offscreen history");
    ft_eq(load64(b+16),1024,"no border streaking");
    ft_ok(comp_temporal(5,1,a,0,0,0,0,0,0,b,4096,128),"reset");
    ft_eq(bytes_common_prefix(a,b,40),40,"history-free copy");
    store64(v+16,65536<<32);
    ft_ok(comp_temporal(1,5,a,prev,v,0,0,0,0,b,4096,0),"downward motion");
    ft_eq(load64(b+16),3072,"positive Y samples the previous row");
    ft_ok(!comp_temporal(5,1,a,prev,v,z,0,ids,oldids,b,2048,128),"depth pair required");
    ft_ok(!comp_temporal(5,1,a,prev,v,z,oldz,ids,oldids,a,2048,128),"neighborhood alias rejected");
    return 0;
}

fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("display bridge") {ct_display();ft_end();}
    if ft_case("HDR and primaries") {ct_color();ft_end();}
    if ft_case("masks and layers") {ct_layers();ft_end();}
    if ft_case("blur glare defocus") {ct_filters();ft_end();}
    if ft_case("lens shutter history") {ct_motion();ft_end();}
    return ft_summary();
}
