// Reopen rendered shots, change one object's light and inspect the passes.
// A CPU-only program. The scene and device kernels are not loaded.
import "../../scripts/lib/build.flex";
import "../../libs/compositor/compositor.flex";
import "../../libs/compositor/points.flex";
import "../../libs/compositor/rewrite.flex";
import "../../libs/compositor/png.flex";

fn grade_help() {
    h_print(1,"grade --input FRAME.exr [--capture PREVIEW.png] [--save-exr RESULT.exr]\n");
    h_print(1,"      [--pass beauty|direct|indirect|albedo|normal|depth|motion|matte|alpha]\n");
    h_print(1,"      [--object ID | --name CRYPTOMATTE_NAME] [--gain Q12] [--red Q12 --green Q12 --blue Q12]\n");
    h_print(1,"      [--merge POINTS.exr] [--save-deep RESULT.exr]\n");
    h_print(1,"      [--exposure Q12] [--glare Q12] [--radius PIXELS] [--lut LOOK.cube | --display-lut VIEW.cube]\n");
    h_print(1,"Q12 unity is 4096. Exposure, glare and LUT affect the PNG preview only.\n");
    return 0;
}
fn grade_number(argc,argv,name,def,limit) {
    let v=h_number(b_option(argc,argv,name,def));h_assert(v<=limit,h_cat(name," out of range"));return v;
}
fn grade_pass(r,pass,out,mask,tmp) {
    let bytes=comp_width(r)*comp_height(r)*8;
    if h_equal(pass,"beauty") {return comp_read_rgb(r,out);}
    if h_equal(pass,"direct") {return comp_read_triple(r,"Direct.R","Direct.G","Direct.B",out,16);}
    if h_equal(pass,"indirect") {return comp_read_triple(r,"Indirect.R","Indirect.G","Indirect.B",out,16);}
    if h_equal(pass,"albedo") {return comp_read_triple(r,"Albedo.R","Albedo.G","Albedo.B",out,16);}
    if h_equal(pass,"matte") {if !mask {return 0;}bytes_copy(tmp,mask,bytes);}
    else if h_equal(pass,"alpha") {if !comp_read_plane(r,"A",tmp,12) {return 0;}}
    else if h_equal(pass,"depth") {if !comp_read_plane(r,"Z",tmp,16) {return 0;}}
    else if h_equal(pass,"normal") {
        if !comp_read_plane(r,"N.X",tmp,12) || !comp_read_plane(r,"N.Y",tmp+bytes,12) ||
           !comp_read_plane(r,"N.Z",tmp+2*bytes,12) {return 0;}
    }else if h_equal(pass,"motion") {
        if !comp_read_plane(r,"Motion.X",tmp,8) || !comp_read_plane(r,"Motion.Y",tmp+bytes,8) {return 0;}
    }else {return 0;}
    return grade_view(pass,bytes,tmp,out);
}
fn grade_view(pass,bytes,tmp,out) {
    let i=0;
    let normal=h_equal(pass,"normal");let depth=h_equal(pass,"depth");let motion=h_equal(pass,"motion");
    while i<bytes {
        let x=load64(tmp+i);let color=0;
        if normal {color=comp_pack(2048+x/2,2048+load64(tmp+bytes+i)/2,2048+load64(tmp+2*bytes+i)/2);}
        else if motion {color=comp_pack(2048+x,2048+load64(tmp+bytes+i),2048);}
        else {
            // Compress positive camera distance so both nearby and remote
            // surfaces are legible, with black reserved for the sky.
            if depth {
                if x>0 {x=4096*8*65536/(x+8*65536);}else {x=0;}
            }
            color=comp_pack(x,x,x);
        }
        store64(out+i,color);i=i+8;
    }
    return 1;
}
fn grade_deep(r,merge,id,gain,tint) {
    let a=comp_points_read(r);h_assert(a,"unsupported or invalid point samples");
    if merge {
        let other=comp_read_open(merge);h_assert(other,"could not open merge file");
        let b=comp_points_read(other);comp_read_close(other);
        let joined=comp_points_merge(a,b);comp_points_close(a);comp_points_close(b);
        h_assert(joined,"merge requires matching point images");a=joined;
    }
    h_assert(comp_points_grade(a,id,gain,tint),"point grade failed");return a;
}
fn grade_preview(w,h,src,tmp,space,pass,argc,argv,capture) {
    let gain=grade_number(argc,argv,"--exposure","4096",1048576);
    let glare=grade_number(argc,argv,"--glare","0",65535);
    let radius=grade_number(argc,argv,"--radius","12",65535);
    let lut=b_option(argc,argv,"--lut",0);
    let display=b_option(argc,argv,"--display-lut",0);
    h_assert(!lut || !display,"choose a scene look or a display transform");
    if display {lut=display;}
    let radiance=h_equal(pass,"beauty") || h_equal(pass,"direct") || h_equal(pass,"indirect");
    h_assert(!lut || radiance || h_equal(pass,"albedo"),"LUTs apply to color passes only");
    if radiance || h_equal(pass,"albedo") {
        if space==COMP_ACESCG {h_assert(comp_colorspace(w,h,src,src,space,COMP_REC709),"colour conversion");}
        if glare {h_assert(comp_glare(w,h,src,src,4096,glare,radius),"glare");}
        if lut {
            let cube=comp_lut_load(lut);
            h_assert(cube && comp_exposure(w,h,src,src,gain) && comp_lut_apply(w,h,src,src,cube),"LUT");
            comp_lut_free(cube);gain=4096;
        }
    }
    if display || h_equal(pass,"matte") || h_equal(pass,"alpha") {
        h_assert(comp_display_encoded(w,h,src,tmp),"mask conversion");
    }else if radiance {h_assert(comp_display(w,h,src,tmp,gain),"display");}
    else {h_assert(comp_display_curve(w,h,src,tmp,gain,COMP_TONE_CLIP),"data display");}
    h_assert(comp_png(capture,tmp,w,h),"PNG write failed");return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    if argc==1 || h_equal(load64(argv+8),"--help") {return grade_help();}
    let input=b_option(argc,argv,"--input",0);let capture=b_option(argc,argv,"--capture",0);
    let output=b_option(argc,argv,"--save-exr",0);let savePoints=b_option(argc,argv,"--save-deep",0);
    let merge=b_option(argc,argv,"--merge",0);let pass=b_option(argc,argv,"--pass","beauty");
    let selection=b_option(argc,argv,"--object",0);let name=b_option(argc,argv,"--name",0);
    let gain=grade_number(argc,argv,"--gain","4096",1048576);
    let tint=comp_pack(grade_number(argc,argv,"--red","4096",65535),grade_number(argc,argv,"--green","4096",65535),
                       grade_number(argc,argv,"--blue","4096",65535));
    h_assert(input && (capture || output || savePoints),"specify an input and at least one output");
    h_assert(!name || !selection,"choose a name or an ID");
    h_assert(!output || h_equal(pass,"beauty"),"--save-exr saves beauty only");
    h_assert(!savePoints || !output || !h_equal(output,savePoints),"use different paths for flat and deep EXR");
    h_assert(!capture || ((!output || !h_equal(output,capture)) && (!savePoints || !h_equal(savePoints,capture)) &&
             !h_equal(input,capture) && (!merge || !h_equal(merge,capture))),"use a separate PNG path");
    let id= -1;if selection {id=h_number(selection);}
    let r=comp_read_open(input);h_assert(r,"could not open scanline EXR");
    let w=comp_width(r);let h=comp_height(r);let bytes=w*h*8;
    h_assert(comp_space(r)>= -1 && bytes<=536870912,"unsupported primaries or image size");
    let rgb=alloc(5*bytes);h_assert(rgb>0,"grade allocation");let tmp=rgb+2*bytes;
    let mask=0;if selection || name {mask=rgb+bytes;}
    if comp_is_deep(r) {
        h_assert(!name,"use --object for deep samples");
        let points=grade_deep(r,merge,id,gain,tint);
        if savePoints {h_assert(comp_points_write(points,savePoints),"deep write failed");}
        if output {h_assert(comp_points_flat_exr(points,output),"flattened EXR write failed");}
        if capture {
            let alpha=0;let z=0;
            if h_equal(pass,"depth") {z=tmp;}else if h_equal(pass,"alpha") {alpha=tmp;}
            else {h_assert(h_equal(pass,"beauty") || (mask && h_equal(pass,"matte")),"unknown deep pass");}
            h_assert(comp_points_resolve(points,rgb,alpha,z,mask,comp__clamp(id,0,0x7fffffffffffffff)),"resolve");
            if alpha || z {grade_view(pass,bytes,tmp,rgb);}
            else if h_equal(pass,"matte") {grade_view(pass,bytes,mask,rgb);}
        }
        comp_points_close(points);
    }else {
        h_assert(!savePoints && !merge,"deep input required");
        if name {h_assert(comp_read_matte(r,name,mask),"Cryptomatte unavailable");}
        if selection {h_assert(comp_read_object(r,id,mask),"object channel unavailable");}
        h_assert(grade_pass(r,pass,rgb,mask,tmp),"missing or unknown pass");
        if h_equal(pass,"beauty") || h_equal(pass,"direct") || h_equal(pass,"indirect") || h_equal(pass,"albedo") {
            h_assert(comp_grade(w,h,rgb,tmp,tint,0,4096,4096,737) && comp_exposure(w,h,tmp,tmp,gain) &&
                     comp_mix(w,h,rgb,tmp,mask,rgb,4096,COMP_OVER),"flat grade failed");
        }
        if output {h_assert(comp_replace_rgb(r,output,rgb,mask),"flat EXR write failed");}
    }
    if capture {grade_preview(w,h,rgb,tmp,comp_space(r),pass,argc,argv,capture);}
    comp_read_close(r);comp__release(rgb,bytes*5);return 0;
}
