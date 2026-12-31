// Optional SDL canvas resources: Unicode fonts, text layers and local images.
// All FFI remains here; callers own and release each font/texture handle.
import "canvas.flex";
import "../image/io.flex";
import "text/bitmap-size.flex";
import "backends/windows/fonts.flex";
global gui__ttf=0;
global gui__fc=0;
global gui__image_decoder=0;
fn gui__length(text){let n=0;while load8(text+n){n=n+1;}return n;}
fn gui__font_symbol(name){let p=ffi_symbol(gui__ttf,name);if !p{gui__fail(name);}return p;}
// The SDL_ttf framework includes its own FreeType. Open the built-in
// scalable fonts directly, even on Macs with no Fontconfig installation.
fn gui__mac_font(family,size,style) {
    let path=family;
    if load8(path)!=47 {
        path="/System/Library/Fonts/Helvetica.ttc";
        if !gui__int("SDL_strcasecmp",family,"monospace",0,0,0,0) {path="/System/Library/Fonts/Menlo.ttc";}
        if !gui__int("SDL_strcasecmp",family,"serif",0,0,0,0) {path="/System/Library/Fonts/Times.ttc";}
        if !gui__int("SDL_strcasecmp",family,"Impact",0,0,0,0) {path="/System/Library/Fonts/Supplemental/Impact.ttf";}
    }
    let open=gui__font_symbol("TTF_OpenFont");
    let raw=ffi_call(open,path,size,0,0,0,0);
    if !raw && load8(family)!=47 {raw=ffi_call(open,"/System/Library/Fonts/SFNS.ttf",size,0,0,0,0);}
    if !raw {return gui__fail("Cannot open requested font");}
    let font=alloc(40);
    if font<=0 {ffi_call(gui__font_symbol("TTF_CloseFont"),raw,0,0,0,0,0);return 0;}
    store64(font,raw);store64(font+8,1);store64(font+16,1);store64(font+24,size);store64(font+32,size);
    ffi_call(gui__font_symbol("TTF_SetFontStyle"),raw,style,0,0,0,0);return font;
}
fn gui__font_open(family,size,style,codepoint){
    if !gui_init() || !family || size<1 || size>256{return gui__fail("Invalid font family or size");}
    if gui__native{let c=gn_font_context();if !c{return 0;}let font=tf_font_open(c,family,size,style,codepoint);if !font{gui__fail(tf_error);}return font;}
    let os=platform_os();let driver=platform_font_driver(os);
    if !driver{return gui__fail("No font backend for this platform");}
    if !gui__ttf{
        let lib=ffi_open(platform_sdl_ttf_loader(os));if !lib{return gui__fail("SDL2_ttf runtime is required");}
        let init=ffi_symbol(lib,"TTF_Init");
        if !init || !ffi_symbol(lib,"TTF_GlyphIsProvided32"){ffi_close(lib);return gui__fail("SDL2_ttf 2.0.18 or newer is required");}
        if ffi_call_i32(init,0,0,0,0,0,0)<0{ffi_close(lib);return gui__sdl_error();}
        gui__ttf=lib;
    }
    if driver==PLATFORM_FONT_GDI{return gui__win_font(family,size,style,codepoint);}
    if driver==PLATFORM_FONT_SYSTEM_FILES{return gui__mac_font(family,size,style);}
    let path=family;let pattern=0;let match=0;let face_index=0;
    if load8(family)!=47{
        if !gui__fc{gui__fc=ffi_open(platform_fontconfig_loader(os));}if !gui__fc{return gui__fail("Fontconfig runtime is required");}
        pattern=ffi_call(ffi_symbol(gui__fc,"FcNameParse"),family,0,0,0,0,0);
        // Select the real bold face before considering synthetic font styling.
        if style&1{ffi_call_i32(ffi_symbol(gui__fc,"FcPatternAddInteger"),pattern,"weight",200,0,0,0);}
        if style&2{ffi_call_i32(ffi_symbol(gui__fc,"FcPatternAddInteger"),pattern,"slant",100,0,0,0);}
        if codepoint{let charset=ffi_call(ffi_symbol(gui__fc,"FcCharSetCreate"),0,0,0,0,0,0);ffi_call_i32(ffi_symbol(gui__fc,"FcCharSetAddChar"),charset,codepoint,0,0,0,0);ffi_call_i32(ffi_symbol(gui__fc,"FcPatternAddCharSet"),pattern,"charset",charset,0,0,0);ffi_call(ffi_symbol(gui__fc,"FcCharSetDestroy"),charset,0,0,0,0,0);}
        ffi_call_i32(ffi_symbol(gui__fc,"FcConfigSubstitute"),0,pattern,0,0,0,0);
        ffi_call(ffi_symbol(gui__fc,"FcDefaultSubstitute"),pattern,0,0,0,0,0);
        match=ffi_call(ffi_symbol(gui__fc,"FcFontMatch"),0,pattern,gui__scratch,0,0,0);
        store64(gui__scratch,0);
        if match{ffi_call_i32(ffi_symbol(gui__fc,"FcPatternGetString"),match,"file",0,gui__scratch,0,0);gui__put32(gui__scratch+8,0);if !ffi_call_i32(ffi_symbol(gui__fc,"FcPatternGetInteger"),match,"index",0,gui__scratch+8,0,0){face_index=gui__i32(gui__scratch+8);}}path=load64(gui__scratch);
    }
    let font=alloc(40);let raw=0;if font>0{store64(font,0);if path && bs_select(path,face_index,size,font){raw=ffi_call(gui__font_symbol("TTF_OpenFontIndex"),path,load64(font+32),face_index,0,0,0);store64(font,raw);}}
    if match{ffi_call(ffi_symbol(gui__fc,"FcPatternDestroy"),match,0,0,0,0,0);}if pattern{ffi_call(ffi_symbol(gui__fc,"FcPatternDestroy"),pattern,0,0,0,0,0);}
    if !raw{if font>0{syscall(11,font,40,0,0,0,0);}return gui__fail("Cannot open requested font");}
    ffi_call(gui__font_symbol("TTF_SetFontStyle"),raw,style,0,0,0,0);return font;
}
fn gui_font_open(family,size,style){return gui__font_open(family,size,style,0);}
fn gui_font_fallback(family,size,style,codepoint){return gui__font_open(family,size,style,codepoint);}
fn gui_font_has(font,codepoint){if gui__native{return tf_font_has(font,codepoint);}return ffi_call_i32(gui__font_symbol("TTF_GlyphIsProvided32"),load64(font),codepoint,0,0,0,0)!=0;}
fn gui_font_close(font){
    if gui__native{return tf_font_close(font);}
    if font {
        ffi_call(gui__font_symbol("TTF_CloseFont"),load64(font),0,0,0,0,0);
        if platform_font_driver(platform_os())==PLATFORM_FONT_GDI{gui__win_font_free(font);}
        else {syscall(11,font,40,0,0,0,0);}
    }
    return 0;
}
fn gui__font_metric(font,value){if value<=0{return value;}let numerator=load64(font+8);let denominator=load64(font+16);return (value*numerator+denominator-1)/denominator;}
fn gui_font_height(font){if gui__native{return load64(font+48);}return gui__font_metric(font,ffi_call_i32(gui__font_symbol("TTF_FontHeight"),load64(font),0,0,0,0,0));}
fn gui_font_ascent(font){if gui__native{return load64(font+56);}return gui__font_metric(font,ffi_call_i32(gui__font_symbol("TTF_FontAscent"),load64(font),0,0,0,0,0));}
fn gui_text_width(font,text){gui_metrics_add(5,1);if !load8(text){return 0;}if gui__native{let s=ts_run(gn_shapes,font,text);if !s{gui__fail(tf_error);return -1;}return (load64(s+8)+63)/64;}if ffi_call_i32(gui__font_symbol("TTF_SizeUTF8"),load64(font),text,gui__scratch,gui__scratch+4,0,0)<0{return -1;}return gui__font_metric(font,gui__i32(gui__scratch));}
// Optional shaped caret map, same run/cache as rendering. SDL keeps its legacy
// lazy prefix metrics and returns 0. Caller owns count*8 offset/output buffers.
fn gui_text_carets_available(){return gui__native;}
fn gui_text_carets(font,text,offsets,count,positions){if !gui__native{return 0;}if !gn_font_context(){return 0;}let ok=tc_carets(gn_shapes,font,text,offsets,count,positions);if !ok{gui__fail(tf_error);}return ok;}
// Explicit run direction: 0=guess, 4=LTR, 5=RTL. The same direction must be
// used for measurement, rendering and caret geometry after paragraph layout.
// SDL supports guess only; reject explicit requests instead of silently drawing
// a different run. Retained SDL UI continues to use the existing guess path.
fn gui_text_width_direction(font,text,direction){if !direction{return gui_text_width(font,text);}if !gui__native{gui__fail("Explicit text direction requires the native text backend");return -1;}gui_metrics_add(5,1);let s=ts_run_direction(gn_shapes,font,text,direction);if !s{gui__fail(tf_error);return -1;}return (load64(s+8)+63)/64;}
fn gui_text_carets_direction(font,text,offsets,count,positions,direction){if !direction{return gui_text_carets(font,text,offsets,count,positions);}if !gui__native{return gui__fail("Explicit text direction requires the native text backend");}if !gn_font_context(){return 0;}let ok=tc_carets_direction(gn_shapes,font,text,offsets,count,positions,direction);if !ok{gui__fail(tf_error);}return ok;}
// Strong Unicode Script tag used for shaping itemization. Common, Inherited
// and Unknown return 0 and inherit context. Grapheme clusters stay together.
fn gui_text_script(cp){if !gui__native || !gn_font_context(){return 0;}let script=tf_script(gn_fonts,cp);if script==0x5a797979 || script==0x5a696e68 || script==0x5a7a7a7a{return 0;}return script;}
fn gui_canvas_size(window,width,height){let p=gui__canvas(window);if !p{return 0;}if gui__native{return gr_size(load64(p+8),width,height);}return gui__int("SDL_RenderSetLogicalSize",load64(p+8),width,height,0,0,0)==0;}
fn gui_canvas_clip(window,x,y,w,h){let p=gui__canvas(window);if !p{return 0;}if gui__native{return gr_clip(load64(p+8),x,y,w,h);}gui__put32(gui__scratch,x);gui__put32(gui__scratch+4,y);gui__put32(gui__scratch+8,w);gui__put32(gui__scratch+12,h);return gui__int("SDL_RenderSetClipRect",load64(p+8),gui__scratch,0,0,0,0)==0;}
fn gui_canvas_unclip(window){let p=gui__canvas(window);if !p{return 0;}if gui__native{return gr_unclip(load64(p+8));}return gui__int("SDL_RenderSetClipRect",load64(p+8),0,0,0,0,0)==0;}
fn gui_canvas_rgba(window,x,y,w,h,rgba){
    let p=gui__canvas(window);if !p{return 0;}
    if gui__native{gui_metrics_add(0,1);return gr_fill(load64(p+8),x,y,w,h,rgba);}
    gui__int("SDL_SetRenderDrawBlendMode",load64(p+8),1,0,0,0,0);
    gui__int("SDL_SetRenderDrawColor",load64(p+8),(rgba>>16)&255,(rgba>>8)&255,rgba&255,(rgba>>24)&255,0);
    gui__put32(gui__scratch,x);gui__put32(gui__scratch+4,y);gui__put32(gui__scratch+8,w);gui__put32(gui__scratch+12,h);
    gui_metrics_add(0,1);return gui__int("SDL_RenderFillRect",load64(p+8),gui__scratch,0,0,0,0)==0;
}
fn gui_texture_close(texture){
    if !texture{return 0;}
    if gui__native{return gn_texture_close(texture);}
    if gui__gl_current && !gui_gl_release_current(){return 0;}
    gui__call("SDL_DestroyTexture",texture,0,0,0,0,0);return 0;
}
fn gui_texture_alpha(texture,alpha){if gui__native{if alpha<0 || alpha>255{return gui__fail("Invalid texture opacity");}store64(texture+24,alpha);return 1;}return gui__int("SDL_SetTextureAlphaMod",texture,alpha,0,0,0,0)==0;}
fn gui_text_area(x,y,w,h){if gui__native{if gui__records && load64(gui__records){let c=load64(gui__records);return wm_rectangle(load64(load64(c+192)+256),x,y,w,h);}return 0;}gui__put32(gui__scratch,x);gui__put32(gui__scratch+4,y);gui__put32(gui__scratch+8,w);gui__put32(gui__scratch+12,h);gui__call("SDL_SetTextInputRect",gui__scratch,0,0,0,0,0);return 0;}
fn gui_texture_draw(window,texture,x,y,w,h){let p=gui__canvas(window);if !p || !texture{return 0;}if gui__native{gui_metrics_add(1,1);return gr_texture_draw(load64(p+8),texture,x,y,w,h);}gui__put32(gui__scratch,x);gui__put32(gui__scratch+4,y);gui__put32(gui__scratch+8,w);gui__put32(gui__scratch+12,h);gui_metrics_add(1,1);return gui__int("SDL_RenderCopy",load64(p+8),texture,0,gui__scratch,0,0)==0;}
fn gui_texture_layer(window,w,h){
    let p=gui__canvas(window);if !p || w<1 || h<1 || w>8192 || h>16384{return gui__fail("Invalid text layer size");}
    if gui__native{return gr_texture(load64(p+8),w,h,0,1,2);}
    gui_metrics_add(2,1);let texture=gui__call("SDL_CreateTexture",load64(p+8),0x16762004,2,w,h,0);if !texture{return gui__sdl_error();}
    gui__int("SDL_SetTextureBlendMode",texture,1,0,0,0,0);
    gui__int("SDL_SetTextureScaleMode",texture,1,0,0,0,0);return texture;
}
fn gui_texture_target(window,texture){let p=gui__canvas(window);if !p{return 0;}if gui__native{return gr_target(load64(p+8),texture);}return gui__int("SDL_SetRenderTarget",load64(p+8),texture,0,0,0,0)==0;}
fn gui_texture_clear(window){let p=gui__canvas(window);if !p{return 0;}if gui__native{return gr_clear_all(load64(p+8),0);}gui__int("SDL_SetRenderDrawColor",load64(p+8),0,0,0,0,0);return gui__int("SDL_RenderClear",load64(p+8),0,0,0,0,0)==0;}
fn gui_text_draw(window,font,text,rgb,x,y){return gui__text_draw(window,font,text,rgb,x,y,0);}
// Glyph runs occupy separate rectangles in a text-only transparent layer.
// Copy straight alpha so glyph coverage is applied exactly once at composition.
fn gui_text_layer_draw(window,font,text,rgb,x,y){return gui__text_draw(window,font,text,rgb,x,y,1);}
fn gui_text_layer_draw_direction(window,font,text,rgb,x,y,direction){if !direction{return gui_text_layer_draw(window,font,text,rgb,x,y);}if !gui__native{return gui__fail("Explicit text direction requires the native text backend");}let p=gui__canvas(window);if !p{return 0;}return gn_text_direction(p,font,text,rgb,x,y,direction);}
fn gui__text_draw(window,font,text,rgb,x,y,text_layer){
    if !load8(text){return 1;}let p=gui__canvas(window);if !p{return 0;}
    if gui__native{return gn_text(p,font,text,rgb,x,y);}
    // SDL_Color is a four-byte by-value structure (R,G,B,A).
    let color=0xff000000|((rgb&255)<<16)|(rgb&0xff00)|((rgb>>16)&255);
    let start=gui_metrics_start();gui_metrics_add(6,1);let surface=ffi_call(gui__font_symbol("TTF_RenderUTF8_Blended"),load64(font),text,color,0,0,0);gui_metrics_end(8,start);if !surface{return gui__sdl_error();}
    let w=gui__i32(surface+16);let h=gui__i32(surface+20);
    start=gui_metrics_start();gui_metrics_add(2,1);gui_metrics_add(3,1);gui_metrics_add(4,w*h*4);let texture=gui__call("SDL_CreateTextureFromSurface",load64(p+8),surface,0,0,0,0);gui__call("SDL_FreeSurface",surface,0,0,0,0,0);gui_metrics_end(9,start);
    if !texture{return gui__sdl_error();}
    if load64(font+8)!=load64(font+16) && gui__int("SDL_SetTextureScaleMode",texture,1,0,0,0,0)<0{gui_texture_close(texture);return gui__sdl_error();}
    if text_layer{gui__int("SDL_SetTextureBlendMode",texture,0,0,0,0,0);}
    let ok=gui_texture_draw(window,texture,x,y,gui__font_metric(font,w),gui__font_metric(font,h));gui_texture_close(texture);return ok;
}
// Decode approved local raster files directly into RGBA, then upload once.
// Textures retain their own SDL copy; the decoder owns no live image pointers.
fn gui_image_decoder_close(){image_context_free(gui__image_decoder);gui__image_decoder=0;return 0;}
fn gui_image_load(window,path,dimensions){
    let p=gui__canvas(window);if !p{return 0;}
    if !gui__image_decoder{gui__image_decoder=image_context_scalar();}if !gui__image_decoder{return gui__fail("Cannot initialize image decoder");}
    let image=image_load_raw(gui__image_decoder,path);
    if !image{return gui__fail(image_error(gui__image_decoder));}
    let w=image_width(image);let h=image_height(image);let texture=0;
    if w>0 && h>0 && w<=8192 && h<=8192 && w*h<=24000000{
        if gui__native{texture=gr_texture(load64(p+8),w,h,image_pixels(image),0,1);if texture{store64(dimensions,w);store64(dimensions+8,h);}image_free(image);return texture;}
        texture=gui__call("SDL_CreateTexture",load64(p+8),0x16762004,0,w,h,0);
        if texture{if gui__int("SDL_UpdateTexture",texture,0,image_pixels(image),image_stride(image),0,0)!=0{gui_texture_close(texture);texture=0;gui__sdl_error();}else{gui__int("SDL_SetTextureBlendMode",texture,1,0,0,0,0);store64(dimensions,w);store64(dimensions+8,h);}}
        else{gui__sdl_error();}
    }else{gui__fail("Image exceeds texture dimensions");}
    image_free(image);return texture;
}
