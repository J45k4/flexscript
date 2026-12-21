import "../../../libs/image/codecs.flex";
fn film_still(path,p,w,h) {
    let ctx=image_context();let im=image_create(ctx,w,h,1);
    h_assert(im,image_error(ctx));h_copy(image_pixels(im),p,w*h*4);
    let png=image_encode_png(ctx,im);h_assert(png,image_error(ctx));
    h_save_bytes(path,image_blob_data(png),image_blob_size(png),420);
    image_blob_free(png);image_free(im);image_context_free(ctx);return 0;
}
fn film_ppm(prefix,i,p,w,h) {
    let mark=h_mark();let path=h_cat3(prefix,h_int(i),".ppm");
    let header=h_cat3("P6\n",h_int(w),h_cat3(" ",h_int(h),"\n255\n"));
    let n=h_len(header);let bytes=n+w*h*3;let dst=h_take(bytes);
    h_copy(dst,header,n);let k=0;
    while k<w*h {
        store8(dst+n,load8(p));store8(dst+n+1,load8(p+1));store8(dst+n+2,load8(p+2));
        p=p+4;n=n+3;k=k+1;
    }
    h_save_bytes(path,dst,bytes,420);h_reset(mark);return 0;
}
// Editorial time remap for the 24-second cue.
fn short_time(t) {
    if t<5650 {return 17700+t*2;}
    if t<7450 {return 34600+(t-5650)*7;}
    if t<10000 {return 48000+(t-7450)*3;}
    if t<15000 {return 57000+(t-10000)*4;}
    if t<17300 {return 82000+(t-15000)*4;}
    return 92000+(t-17300)*4;
}

// 75-second cut. Map individual shutter samples to keep motion continuous
// inside the shortened approach, breach and right-angle turn.
fn ignition_time(t) {
    if t<4000 {return t*2;}
    if t<8000 {return 15300+(t-4000)*2;}
    if t<11000 {return 29000+(t-8000)*5/3;}
    if t<14000 {return 34000+(t-11000)*14/3;}
    if t<46000 {return t+34000;}
    if t<47000 {return 88200+(t-46000)*7/5;}
    return t+45000;
}
