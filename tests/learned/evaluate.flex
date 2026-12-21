import "../../libs/render/path/export.flex";
import "../../libs/render/learned/learned.flex";
import "scenes.flex";

// PSNR in hundredths of a dB. Extract fractional log2 bits by squaring
// a normalized significand, using portable Flexscript binary64.
fn study_psnr(error,count,peak) {
    if !error {return 10000;}
    let v=f64_div(f64_from_i64(peak*peak*count),f64_from_i64(error));
    let bits=f64_exponent(v)-1023;
    v=f64_scalbn(v,-bits);
    let i=0;
    while i<24 {
        v=f64_mul(v,v);bits=bits*2;
        if f64_exponent(v)>1023 {v=f64_scalbn(v,-1);bits=bits+1;}
        i=i+1;
    }
    return (bits*301030+8388608000)/16777216000;
}
fn study_decimal(value) {
    let fraction=h_int(value%100);
    if value%100<10 {fraction=h_cat("0",fraction);}
    return h_cat3(h_int(value/100),".",fraction);
}
fn study_edge(ids,i,width,height) {
    let p=ids+i*8;let id=load64(p);
    if i%width && load64(p-8)!=id {return 1;}
    if i%width+1<width && load64(p+8)!=id {return 1;}
    if i>=width && load64(p-width*8)!=id {return 1;}
    if i+width<width*height && load64(p+width*8)!=id {return 1;}
    return 0;
}
fn study_metrics(name,linear,truth,rgb,ref,ids,width,height,scores) {
    let i=0;let n=width*height;let hdr=0;let all=0;let edge=0;let edges=0;
    while i<n {
        let mask=study_edge(ids,i,width,height);edges=edges+mask;
        let a=load64(linear+i*8);let b=load64(truth+i*8);
        let k=0;
        while k<3 {
            let d=((a>>(k*16))&65535)-((b>>(k*16))&65535);
            hdr=hdr+d*d;
            let v=load8(rgb+i*4+k)-load8(ref+i*4+k);
            all=all+v*v;edge=edge+mask*v*v;
            k=k+1;
        }
        i=i+1;
    }
    h_assert(edges>0,"empty edge mask");
    let l=study_psnr(hdr,n*3,65535);let a=study_psnr(all,n*3,255);let e=study_psnr(edge,edges*3,255);
    h_print(1,h_cat3(name,"  ",study_decimal(l)));
    h_print(1,h_cat3("  ",study_decimal(a),h_cat3("  ",study_decimal(e),"\n")));
    store64(scores,l);store64(scores+8,a);store64(scores+16,e);
    return 0;
}
// Common display transfer, bloom, vignette and dither for every variant.
// The baseline uses the renderer's real two-pass filter at dilations 1, 2.
fn study_finish(ctx,source,dst,n,iterations) {
    film_check(hsa_upload(load64(ctx+48),source,n*8));
    path_finish(ctx,iterations,3000);path_read(ctx,dst);
    if iterations {film_check(hsa_download(source,load64(ctx+48),n*8));}
    return 0;
}
fn study_panel(file,raw,cross,learned,ref,width,height) {
    let size=width*4;let data=h_take(size*height*4);let y=0;
    while y<height {
        let a=data+size*2*y;let b=a+size*2*height;
        h_copy(a,raw+size*y,size);h_copy(a+size,cross+size*y,size);
        h_copy(b,learned+size*y,size);h_copy(b+size,ref+size*y,size);y=y+1;
    }
    h_assert(path_png(file,data,width*2,height*2),"comparison PNG");return 0;
}
fn study_report_mean(name,p) {
    let k=0;
    h_print(1,name);
    while k<24 {
        h_print(1,h_cat("  ",study_decimal((load64(p+k)+4)/9)));
        k=k+8;
    }
    h_print(1,"\n");return 0;
}
// Exercise the actual integration point without a host upload between
// tracing, inference and presentation. Cross-check the separate sample
// captures against normal uninterrupted rendering at the same sample count.
fn study_live(ctx,model,width,height,noisy,expected,split) {
    let w=study_room();let n=width*height;let tmp=h_take(8*n);
    path_begin(ctx,w,width,height);
    let j=0;while j<4 {path_sample(ctx,j,3,j==3);j=j+1;}
    let input=load64(ctx+48);let output=load64(ctx+56);
    film_check(hsa_download(tmp,input,8*n));h_assert(h_bytes(tmp,noisy,8*n),"raw capture differs");
    h_assert(learned_apply(model,input,output,load64(ctx+32),width,height),"live inference");
    store64(ctx+48,output);store64(ctx+56,input);
    path_finish(ctx,0,3000);path_read(ctx,tmp);
    h_assert(h_bytes(tmp,expected,4*n),"live learned display differs");
    path_render(ctx,w,width,height,4,3,2,3000,tmp);
    h_assert(h_bytes(tmp,split,4*n),"native split-light baseline differs");
    scene_drop(w);return 0;
}
fn study_evaluate(ctx,model,file,width,height,live,totals) {
    let mark=h_mark();let data=h_read(file);
    let n=width*height;let bytes=n*8;let guides=data+3*bytes;let truth=data+8*bytes;
    h_assert(h_file_size==12*bytes,"test capture size");
    let world=scene_new(1,1,1);store64(world+96,65536);
    path_begin(ctx,world,width,height);
    let ref=h_take(n*4);study_finish(ctx,truth,ref,n,0);
    h_assert(path_png(h_cat(file,"-reference.png"),ref,width,height),"reference PNG");
    film_check(hsa_upload(load64(ctx+32),guides,5*bytes));
    let cpu=ld_trained_weights(h_take(ld_weight_bytes()));let row=h_take(ld_row_bytes());
    let level=0;
    while level<3 {
        let batch=h_mark();
        let noisy=data+level*bytes;let cross=h_copy(h_take(bytes),noisy,bytes);
        let learned=h_take(bytes);let uniform=h_take(bytes);let split=data+(9+level)*bytes;
        let raw=h_take(n*4);let base=h_take(n*4);let result=h_take(n*4);let flat=h_take(n*4);
        let spp=2<<level;
        h_print(1,h_cat3(file,h_cat3(" ",h_int(spp)," spp"),"    linear / display / edge PSNR (dB)\n"));
        study_finish(ctx,noisy,raw,n,0);
        let start=net_now();
        h_assert(learned_apply(model,load64(ctx+48),load64(ctx+56),load64(ctx+32),width,height),"learned_apply");
        let elapsed=net_now()-start;
        film_check(hsa_download(learned,load64(ctx+56),bytes));
        let i=0;
        while i<n {
            ld_features(row,noisy,guides,width,height,i);
            let expected=ld_predict(row,cpu);
            h_assert(expected==load64(learned+i*8),"rendered CPU/GPU mismatch");
            store64(uniform+i*8,ld_mix(row,0x2000200020002000));
            i=i+1;
        }
        let native=h_take(n*4);
        study_finish(ctx,cross,base,n,2);
        study_finish(ctx,split,native,n,0);
        study_finish(ctx,learned,result,n,0);
        study_finish(ctx,uniform,flat,n,0);
        let ids=guides+3*bytes;let scores=h_take(120);
        study_metrics("  noisy  ",noisy,truth,raw,ref,ids,width,height,scores);
        study_metrics("  cross  ",cross,truth,base,ref,ids,width,height,scores+24);
        study_metrics("  split  ",split,truth,native,ref,ids,width,height,scores+48);
        study_metrics("  equal  ",uniform,truth,flat,ref,ids,width,height,scores+72);
        study_metrics("  learned",learned,truth,result,ref,ids,width,height,scores+96);
        let k=0;
        while k<120 {store64(totals+k,load64(totals+k)+load64(scores+k));k=k+8;}
        h_assert(load64(scores+104)>load64(scores+8),"display PSNR did not improve over noisy input");
        if live && spp==4 {study_live(ctx,model,width,height,noisy,result,native);}
        h_print(1,h_cat3("  pass time ",h_int(elapsed)," ms\n"));
        let prefix=h_cat3(file,"-",h_int(spp));
        study_panel(h_cat(prefix,".png"),raw,base,result,ref,width,height);
        h_assert(path_png(h_cat(prefix,"-split.png"),native,width,height),"split PNG");
        h_assert(path_png(h_cat(prefix,"-learned.png"),result,width,height),"learned PNG");
        h_reset(batch);level=level+1;
    }
    scene_drop(world);h_reset(mark);return 0;
}
fn main() {
    h_assert(study_psnr(1,100,1)==2000 && study_psnr(1,2,1)==301,"PSNR calculation");
    h_assert(hsa_open(),"HSA");
    let dir="build/learned-test/";let ctx=path_create(dir);
    let model=learned_create(dir);h_assert(model,"learned_create");
    let totals=h_zero(h_take(120),120);
    study_evaluate(ctx,model,h_cat(dir,"room"),320,200,1,totals);
    study_evaluate(ctx,model,h_cat(dir,"gallery"),240,144,0,totals);
    study_evaluate(ctx,model,h_cat(dir,"atrium"),256,160,0,totals);
    // Equal weight per scene and sampling budget. Report individual results
    // even when a baseline wins one metric.
    h_print(1,"Mean over nine renders    linear / display / edge PSNR (dB)\n");
    study_report_mean("  noisy  ",totals);
    study_report_mean("  cross  ",totals+24);
    study_report_mean("  split  ",totals+48);
    study_report_mean("  equal  ",totals+72);
    study_report_mean("  learned",totals+96);
    h_assert(load64(totals+104)>load64(totals+32),"mean display PSNR vs cross");
    h_assert(load64(totals+112)>load64(totals+40),"mean edge PSNR vs cross");
    h_assert(load64(totals+104)>load64(totals+56),"mean display PSNR vs split");
    h_assert(load64(totals+104)>load64(totals+80),"learned mixture vs equal weights");
    learned_destroy(model);path_destroy(ctx);hsa_close();return 0;
}
