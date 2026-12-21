import "scenes.flex";
import "../../libs/render/path/renderer.flex";

// Capture raw path samples before filtering, bloom or exposure. The first
// eight samples supply all three inputs. Subtract their *exact* 32-bit
// accumulated sums to recover a reference with no shared sample indices.
// The path tracer rounds direct and scattered light separately before
// adding them. Match that ordering and its saturation in the reference.
fn study_average(start,end,at,channel,spp) {
    let mask=4294967295;
    if channel==2 {at=at+8;channel=0;}
    let a=(load64(start+at)>>(channel*32))&mask;
    let b=(load64(end+at)>>(channel*32))&mask;
    h_assert(b>=a && b-a<=65535*spp,"sample accumulation");
    return (b-a+spp/2)/spp;
}
fn study_capture(ctx,w,width,height,spp,file,compare) {
    h_print(1,h_cat3("Rendering ",file,"\n"));
    let n=width*height;let bytes=8*n;
    let planes=9+3*compare;
    let data=alloc(planes*bytes);let start=alloc(4*bytes);let end=alloc(4*bytes);
    h_assert(data>0 && start>0 && end>0,"capture memory");
    path_begin(ctx,w,width,height);
    let j=0;let k=0;let args=h_take(64);
    while j<8+spp {
        let capture=j==1 || j==3 || j==7;
        path_sample(ctx,j,3,capture);
        if capture {
            film_check(hsa_download(data+k*bytes,load64(ctx+48),bytes));
            if compare {
                // Run the native direct + filtered indirect reconstruction
                // exactly where path_render does. Preserve the launch words
                // for subsequent samples. The two passes swap buffers twice.
                sc_words(args,ctx+256,64);
                path_finish(ctx,2,3000);
                film_check(hsa_download(data+(9+k)*bytes,load64(ctx+48),bytes));
                sc_words(ctx+256,args,64);
            }
            k=k+1;
        }
        if j==7 {
            film_check(hsa_download(start,load64(ctx+40),4*bytes));
            film_check(hsa_download(data+3*bytes,load64(ctx+32),5*bytes));
        }
        // Keep the shared desktop GPU available between small batches.
        if compare {
            if j&1 {h_sleep(4);}
        }else if (j&3)==3 {h_sleep(2);}
        j=j+1;
    }
    film_check(hsa_download(end,load64(ctx+40),4*bytes));
    let i=0;
    while i<n {
        let rgb=0;let ch=0;
        while ch<3 {
            let direct=study_average(start,end,i*16,ch,spp);
            let indirect=study_average(start,end,i*16+2*bytes,ch,spp);
            let value=direct+indirect;if value>65535 {value=65535;}
            rgb=rgb|(value<<(ch*16));ch=ch+1;
        }
        store64(data+8*bytes+i*8,rgb);
        i=i+1;
    }
    h_save_bytes(file,data,planes*bytes,420);
    syscall(11,start,4*bytes,0,0,0,0);syscall(11,end,4*bytes,0,0,0,0);syscall(11,data,planes*bytes,0,0,0,0);
    scene_drop(w);return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc==2,"pass train or test");
    let mode=load64(argv+8);
    let dir="build/learned-test/";
    h_assert(hsa_open(),"HSA");
    let ctx=path_create(dir);
    if h_equal(mode,"train") {
        let i=0;
        while i<16 {
            study_capture(ctx,study_scene(i),112,72,128,h_cat3(dir,"train",h_int(i)),0);i=i+1;
        }
    }else {
        h_assert(h_equal(mode,"test"),"expected train or test");
        study_capture(ctx,study_room(),320,200,384,h_cat(dir,"room"),1);
        study_capture(ctx,study_gallery(),240,144,384,h_cat(dir,"gallery"),1);
        study_capture(ctx,study_atrium(),256,160,384,h_cat(dir,"atrium"),1);
    }
    path_destroy(ctx);hsa_close();return 0;
}
