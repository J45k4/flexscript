// GDI resolves installed family names, including per-user fonts. SDL_ttf
// reads the selected TrueType data through an SDL_RWops. The borrowed byte
// buffer must outlive the TTF_Font, so the Windows record owns it at +40.
fn gui__win_font_free(font) {
    if load64(font+40) {syscall(11,load64(font+40),load64(font+48),0,0,0,0);}
    syscall(11,font,56,0,0,0,0);return 0;
}
fn gui__win_font_bytes(gdi,dc,font,size) {
    let read=ffi_symbol(gdi,"GetFontData");
    let length=ffi_call_i32(read,dc,0,0,0,0,0);
    if length<=0 || length>67108864 {return 0;}
    let data=alloc(length);if data<=0 {return 0;}
    store64(font+40,data);store64(font+48,length);
    if ffi_call_i32(read,dc,0,0,data,length,0)!=length {return 0;}
    let rw=gui__call("SDL_RWFromConstMem",data,length,0,0,0,0);if !rw {return 0;}
    return ffi_call(gui__font_symbol("TTF_OpenFontRW"),rw,1,size,0,0,0);
}
fn gui__win_family(font,family,size,style) {
    if !gui__int("SDL_strcasecmp",family,"sans-serif",0,0,0,0) ||
       !gui__int("SDL_strcasecmp",family,"sans",0,0,0,0) {family="Segoe UI";}
    if !gui__int("SDL_strcasecmp",family,"serif",0,0,0,0) {family="Times New Roman";}
    if !gui__int("SDL_strcasecmp",family,"monospace",0,0,0,0) {family="Consolas";}
    // LOGFONTW: request a scalable face and let GDI select bold/italic.
    let lf=gui__zero(gui__scratch,92);gui__put32(lf,-size);
    if style&1 {gui__put32(lf+16,700);}
    if style&2 {store8(lf+20,1);}
    store8(lf+23,1);store8(lf+24,7); // DEFAULT_CHARSET, OUT_TT_ONLY_PRECIS
    let kernel=ffi_open("kernel32.dll");if !kernel {return 0;}
    let n=ffi_call_i32(ffi_symbol(kernel,"MultiByteToWideChar"),65001,8,family,-1,lf+28,32);
    ffi_close(kernel);if n<=1 {return 0;}
    let gdi=ffi_open("gdi32.dll");if !gdi {return 0;}
    let dc=ffi_call(ffi_symbol(gdi,"CreateCompatibleDC"),0,0,0,0,0,0);let raw=0;
    if dc {
        let face=ffi_call(ffi_symbol(gdi,"CreateFontIndirectW"),lf,0,0,0,0,0);
        if face {
            let select=ffi_symbol(gdi,"SelectObject");
            let previous=ffi_call(select,dc,face,0,0,0,0);
            if previous {
                raw=gui__win_font_bytes(gdi,dc,font,size);
                ffi_call(select,dc,previous,0,0,0,0);
            }
            ffi_call(ffi_symbol(gdi,"DeleteObject"),face,0,0,0,0,0);
        }
        ffi_call(ffi_symbol(gdi,"DeleteDC"),dc,0,0,0,0,0);
    }
    ffi_close(gdi);return raw;
}
fn gui__win_font(family,size,style,codepoint) {
    let path=0;let i=0;
    while load8(family+i) {
        let ch=load8(family+i);
        if ch==47 || ch==92 || ch==46 {path=1;}
        i=i+1;
    }
    let attempt=0;
    while attempt<4 {
        let font=alloc(56);if font<=0 {return gui__fail("Font allocation failed");}
        gui__zero(font,56);let raw=0;
        if path {raw=ffi_call(gui__font_symbol("TTF_OpenFont"),family,size,0,0,0,0);}
        else {raw=gui__win_family(font,family,size,style);}
        if raw {
            store64(font,raw);store64(font+8,1);store64(font+16,1);
            store64(font+24,size);store64(font+32,size);
            if !codepoint || gui_font_has(font,codepoint) {
                ffi_call(gui__font_symbol("TTF_SetFontStyle"),raw,style,0,0,0,0);return font;
            }
            gui_font_close(font);
        }else {gui__win_font_free(font);}
        if path || !codepoint {return gui__fail("Cannot open requested font");}
        attempt=attempt+1;
        if attempt==1 {family="Segoe UI Symbol";}
        if attempt==2 {family="Segoe UI Emoji";}
        if attempt==3 {family="Microsoft YaHei";}
    }
    return gui__fail("No Windows font found for the requested code point");
}
