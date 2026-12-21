import "../../libs/test.flex";
import "../../libs/compositor/compositor.flex";

fn cg_parse(text) {return comp_lut_parse(text,ft__strlen(text));}

fn cg_luts() {
    let identity=cg_parse("TITLE \"unit\"\r\n# test\nLUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1");
    let corner=cg_parse("LUT_3D_SIZE 2\n0 0 0\n0 0 0\n0 0 0\n0 0 0\n0 0 0\n0 0 0\n0 0 0\n1 1 1");
    let shaper=comp_lut_load("tests/compositor/fixtures/combined.cube");
    let one=cg_parse("LUT_1D_SIZE 2\nDOMAIN_MIN 0 0 0\nDOMAIN_MAX 2 4 1\n-0.5 0 0\n+1.5 2e0 1.0 # end");
    ft_ok(identity && corner && shaper && one,"parse both .cube dialects, 1D, 3D and combined");
    if !identity || !corner || !shaper || !one {return 1;}
    let src=alloc(4097*8);let dst=alloc(4097*8);
    let i=0;
    while i<4097 {
        store64(src+i*8,comp_pack(i,4096-i,(i*499)%4097));i=i+1;
    }
    ft_ok(comp_lut_apply(4097,1,src,dst,identity),"identity grid");
    ft_eq(bytes_common_prefix(src,dst,4097*8),4097*8,"all edge codes and tetrahedra");
    ft_ok(comp_lut_apply(4097,1,src,dst,corner),"corner weight");
    i=0;let matches=1;
    while i<4097 {
        let c=load64(src+i*8);let low=comp_r(c);
        if comp_g(c)<low {low=comp_g(c);}
        if comp_b(c)<low {low=comp_b(c);}
        if load64(dst+i*8)!=comp_pack(low,low,low) {matches=0;}
        i=i+1;
    }
    ft_ok(matches,"tetrahedral corner coefficient equals smallest fraction");
    store64(src,comp_pack(4096,8192,12288));
    ft_ok(comp_lut_apply(1,1,src,dst,shaper),"HDR input shaper");
    ft_eq(load64(dst),comp_pack(3584,1024,1024),"channel-specific curves before 3D");
    ft_ok(comp_lut_apply(1,1,src,dst,one),"1D curve with negative endpoint");
    ft_eq(load64(dst),comp_pack(2048,4096,4096),"signed interpolation, domain and boundary clipping");
    let encoded=alloc(8);
    ft_ok(comp_display_encoded(1,1,dst,encoded),"encoded display transform");
    ft_eq(bytes_load32(encoded),0xffffff80,"quantize once, opaque RGBA");
    comp_lut_free(one);comp_lut_free(shaper);comp_lut_free(corner);comp_lut_free(identity);
    return 0;
}

fn cg_invalid() {
    ft_ok(!comp_lut_parse(0,0),"missing data");
    ft_ok(!comp_lut_load("build/comp-test/not-present.cube"),"missing LUT");
    ft_ok(!cg_parse("LUT_3D_SIZE 1\n0 0 0"),"degenerate size");
    ft_ok(!cg_parse("LUT_3D_SIZE 130"),"3D grid bound");
    ft_ok(!cg_parse("LUT_1D_SIZE 65537"),"1D grid bound");
    ft_ok(!cg_parse("LUT_3D_SIZE 2\n1 2 3\n0 0 0"),"short grid");
    ft_ok(!cg_parse("LUT_1D_SIZE 2\n0 0 0\n1 1 1\n0 0 0"),"excess samples");
    ft_ok(!cg_parse("LUT_1D_SIZE 2\n1 2 3\nNaN 2 3"),"nonfinite output");
    ft_ok(!cg_parse("LUT_1D_SIZE 2\n1 2 3\n1.2e- 2 3"),"missing exponent");
    ft_ok(!cg_parse("LUT_1D_SIZE 2\n1 2 3\n1.2.3 2 3"),"malformed decimal");
    ft_ok(!cg_parse("LUT_1D_SIZE 2\n1 2 3\n1e100 2 3"),"overflow");
    ft_ok(!cg_parse("LUT_1D_SIZE 2\n1 2 3\n1 2"),"missing lane");
    ft_ok(!cg_parse("LUT_1D_SIZE 2\n1 2 3\n1 2 3 4"),"excess lane");
    ft_ok(!cg_parse("LUT_1D_SIZE 2\nLUT_1D_SIZE 2\n0 0 0\n1 1 1"),"duplicate size");
    ft_ok(!cg_parse("LUT_1D_SIZE 2\nDOMAIN_MAX 1 1 0\n0 0 0\n1 1 1"),"singular domain");
    ft_ok(!cg_parse("LUT_1D_SIZE 2\nLUT_1D_INPUT_RANGE 2 0\n0 0 0\n1 1 1"),"reversed range");
    ft_ok(!cg_parse("LUT_1D_SIZE 2\n0 0 0\nDOMAIN_MIN -1 0 0\n1 1 1"),"late header");
    ft_ok(!cg_parse("LUT_1D_SIZE 2\nUNKNOWN 3\n1 1 1"),"unknown keyword");
    return 0;
}

fn cg_lifecycle() {
    ft_ok(!comp_graph_create(0,4,10) && !comp_graph_create(1,1,4097),"graph bounds");
    let g=comp_graph_create(2,1,6);
    let a=alloc(16);let b=alloc(16);let mask=alloc(16);let out=alloc(16);
    store64(a,1024);store64(a+8,2048);store64(b,4096);store64(b+8,8192);store64(mask,7);
    let color=comp_graph_source(g,COMP_RGB,a);let ids=comp_graph_source(g,COMP_IDS,mask);
    ft_ok(color && ids,"borrowed source planes");
    ft_ok(!comp_node_exposure(g,ids,4096) && comp_graph_error(g),"type mismatch");
    ft_ok(!comp_node_mix(g,color,9,0,4096,COMP_OVER),"forward reference rejected");
    ft_ok(!comp_node_temporal(g,color,color,0,0,0,ids,0,2048,0),"unpaired ID history");
    ft_ok(!comp_graph_bind(g,color,0),"missing rebind");
    let bad=comp_node_exposure(g,color,-1);
    let m=comp_node_id_mask(g,ids,7);
    let bright=comp_node_exposure(g,color,8192);
    let mix=comp_node_mix(g,color,bright,m,2048,COMP_OVER);
    ft_eq(comp_graph_type(g,m),COMP_MASK,"typed matte");
    ft_ok(!comp_node_exposure(g,color,4096),"capacity bound");
    ft_ok(!comp_graph_bind(g,bright,b),"only source nodes rebind");
    ft_ok(!comp_graph_set(g,bright,1,5),"invalid parameter slot");
    ft_ok(comp_graph_run(g,mix,out),"unused invalid branch pruned");
    ft_eq(load64(out),1536,"masked shared branch");
    ft_eq(load64(out+8),2048,"unmasked");
    ft_eq(comp_graph_bytes(g),48,"three live working images");
    ft_ok(!comp_graph_run(g,bad,out),"bad parameters fail transactionally");
    ft_eq(comp_graph_failed_node(g),bad,"failing node identified");
    ft_eq(load64(out),1536,"destination untouched on failure");
    ft_ok(comp_graph_set(g,bad,0,4096) && comp_graph_run(g,bad,out),"recover after failure");
    ft_eq(comp_graph_error(g),0,"diagnostic cleared");
    ft_eq(bytes_common_prefix(a,out,16),16,"recovered pixels");
    ft_ok(comp_graph_bind(g,color,b) && comp_graph_set(g,mix,0,4096),"animate inputs and opacity");
    ft_ok(comp_graph_run(g,mix,b),"transactional alias with source");
    ft_eq(load64(b),8192,"rebound first pixel");
    ft_eq(load64(b+8),8192,"rebound second pixel");
    ft_eq(comp_graph_bytes(g),48,"no allocation growth on rerun");
    ft_ok(comp_graph_trim(g) && !comp_graph_bytes(g),"trim graph workspace");
    ft_ok(comp_graph_run(g,ids,out) && !comp_graph_bytes(g),"source-only result allocates no image");
    ft_eq(load64(out),7,"source preserved");
    ft_ok(comp_graph_run(g,mix,out),"rebuild workspace after trim");
    comp_graph_free(g);
    return 0;
}

fn cg_chain() {
    let g=comp_graph_create(8,8,512);
    let pixels=alloc(64*8);let out=alloc(64*8);
    store64(pixels+8,comp_pack(1024,2048,4096));
    let node=comp_graph_source(g,COMP_RGB,pixels);
    let i=0;
    while i<500 {node=comp_node_exposure(g,node,4096);i=i+1;}
    let twice=comp_node_mix(g,node,node,0,4096,COMP_ADD);
    let repeat=comp_node_mix(g,twice,node,0,2048,COMP_OVER);
    ft_ok(comp_graph_run(g,repeat,out),"long graph with a three-use branch");
    ft_eq(load64(out+8),comp_pack(1536,3072,6144),"correct remaining use counts");
    ft_eq(comp_graph_bytes(g),64*8*3,"bounded live memory across 500 operations");
    i=0;let ok=1;
    while i<8 {
        if !comp_graph_run(g,repeat,out) || comp_graph_bytes(g)!=64*8*3 {ok=0;}
        i=i+1;
    }
    ft_ok(ok,"reuse at constant memory");
    comp_graph_free(g);
    return 0;
}

fn cg_check(g,node,ref,out,message) {
    ft_ok(node && comp_graph_run(g,node,out),message);
    ft_eq(bytes_common_prefix(ref,out,35*8),35*8,message);
    return 0;
}

fn cg_dispatch() {
    let g=comp_graph_create(7,5,64);
    let src=alloc(280);let history=alloc(280);let z=alloc(280);let oz=alloc(280);
    let n=alloc(280);let m=alloc(280);let obj=alloc(280);let old=alloc(280);
    let ref=alloc(280);let out=alloc(280);let mask=alloc(280);
    let i=0;
    while i<35 {
        store64(src+i*8,comp_pack(107*i,222*i,4096-i*67));
        store64(history+i*8,comp_pack(113*i,201*i,3960-i*65));
        store64(z+i*8,(2+i%4)<<16);store64(oz+i*8,(2+i%3)<<16);
        store64(m+i*8,(32768<<32)|0xffffc000);
        store64(n+i*8,((i%5)*4096)<<32);
        store64(obj+i*8,i%2);store64(old+i*8,(i/2)%2);i=i+1;
    }
    let a=comp_graph_source(g,COMP_RGB,src);let b=comp_graph_source(g,COMP_RGB,history);
    let depth=comp_graph_source(g,COMP_DEPTH,z);let previous_z=comp_graph_source(g,COMP_DEPTH,oz);
    let ids=comp_graph_source(g,COMP_IDS,obj);let previous_ids=comp_graph_source(g,COMP_IDS,old);
    let normal=comp_graph_source(g,COMP_NORMALS,n);let motion=comp_graph_source(g,COMP_MOTION,m);
    let gains=comp_pack(4608,4096,2048);
    comp_grade(7,5,src,ref,gains,0xffe000200180,3686,4506,737);
    cg_check(g,comp_node_grade(g,a,gains,0xffe000200180,3686,4506,737),ref,out,"grade");
    comp_colorspace(7,5,src,ref,0,1);
    cg_check(g,comp_node_colorspace(g,a,0,1),ref,out,"space");
    comp_tonemap(7,5,src,ref,8192,COMP_TONE_FILMIC);
    cg_check(g,comp_node_tonemap(g,a,8192,COMP_TONE_FILMIC),ref,out,"tone");
    let lut=comp_lut_load("tests/compositor/fixtures/combined.cube");
    comp_lut_apply(7,5,src,ref,lut);
    cg_check(g,comp_node_lut(g,a,lut),ref,out,"look");
    comp_depth_mask(7,5,z,ref,196608,262144,131072);
    cg_check(g,comp_node_depth_mask(g,depth,196608,262144,131072),ref,out,"depth key");
    comp_normal_mask(7,5,n,ref,0x400000000000,0,16384);
    cg_check(g,comp_node_normal_mask(g,normal,0x400000000000,0,16384),ref,out,"normal key");
    comp_luma_mask(7,5,src,mask,300,4500);
    let key=comp_node_luma_mask(g,a,300,4500);
    cg_check(g,key,mask,out,"luma key");
    let picked=comp_node_object_mask(g,ids,key,previous_ids,key,1);
    comp_object_mask(7,5,obj,mask,old,mask,ref,1);
    cg_check(g,picked,ref,out,"ranked object key");
    comp_mask_combine(7,5,ref,mask,ref,COMP_MASK_INTERSECT);
    cg_check(g,comp_node_mask_combine(g,picked,key,COMP_MASK_INTERSECT),ref,out,"mask intersection");
    ft_ok(!comp_node_object_mask(g,ids,key,previous_ids,0,1),"ranked node requires paired inputs");
    comp_invert_mask(7,5,mask,ref);
    cg_check(g,comp_node_invert_mask(g,key),ref,out,"invert");
    comp_blur(7,5,mask,ref,2);
    let blur=comp_node_blur(g,key,2);
    ft_eq(comp_graph_type(g,blur),COMP_MASK,"blur preserves mask type");
    cg_check(g,blur,ref,out,"matte blur");
    comp_over(7,5,src,0,history,mask,ref,0);
    cg_check(g,comp_node_over(g,a,b,key),ref,out,"over");
    comp_z_merge(7,5,src,z,history,oz,ref,0);
    cg_check(g,comp_node_z_merge(g,a,depth,b,previous_z),ref,out,"Z merge");
    comp_glare(7,5,src,ref,2048,1600,3);
    cg_check(g,comp_node_glare(g,a,2048,1600,3),ref,out,"glare");
    comp_dof(7,5,src,z,ref,196608,3);
    cg_check(g,comp_node_dof(g,a,depth,196608,3),ref,out,"defocus");
    comp_distort(7,5,src,ref,-4096,2048);
    cg_check(g,comp_node_distort(g,a,-4096,2048),ref,out,"distortion");
    comp_motion_blur(7,5,src,m,ref,3072,5);
    cg_check(g,comp_node_motion_blur(g,a,motion,3072,5),ref,out,"motion blur");
    comp_temporal(7,5,src,history,m,z,oz,obj,old,ref,3050,300);
    cg_check(g,comp_node_temporal(g,a,b,motion,depth,previous_z,ids,previous_ids,3050,300),ref,out,"temporal");
    comp_graph_free(g);comp_lut_free(lut);
    return 0;
}

fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("cube interpolation") {cg_luts();ft_end();}
    if ft_case("malformed LUTs") {cg_invalid();ft_end();}
    if ft_case("graph lifecycle") {cg_lifecycle();ft_end();}
    if ft_case("graph buffer reuse") {cg_chain();ft_end();}
    if ft_case("graph operation parity") {cg_dispatch();ft_end();}
    return ft_summary();
}
