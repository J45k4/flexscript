// Bundle a retained example as a single offline page from the checkout or SDK root.
// Use --wasm PATH to package a module already built by the project driver.
import "../../scripts/lib/build.flex";
import "../../libs/crypto/base64.flex";

fn render_data_url(prefix,data,n) {
    let count=crypto_base64_size(n);let text=h_take(count+1);
    h_assert(crypto_base64(data,n,text,count)==count,"cannot encode page asset");
    store8(text+count,0);return h_cat(prefix,text);
}
fn render_page_js(text) {return render_data_url("data:text/javascript;base64,",text,h_len(text));}
fn render_embed(page,src,url) {
    h_assert(h_has(page,src),h_cat("missing page asset ",src));
    return h_replace(page,src,url);
}
fn render_bundle(name,wasm,output) {
    let host=h_read("libs/engine/web.js");
    host=render_embed(host,"./web-fps.js",render_page_js(h_read("libs/engine/web-fps.js")));
    host=render_embed(host,"./webgl.js",render_page_js(h_read("libs/engine/webgl.js")));
    let shader=h_read("libs/engine/rays.wgsl");
    let rays=render_embed(h_read("libs/engine/web-rays.js"),"./rays.wgsl",
        render_data_url("data:text/plain;base64,",shader,h_len(shader)));
    let gpu=render_embed(h_read("libs/engine/webgpu.js"),"./web-rays.js",render_page_js(rays));
    host=render_embed(host,"./webgpu.js",render_page_js(gpu));
    host=render_embed(host,"./passes.js",render_page_js(h_read("libs/engine/passes.js")));
    let page=render_embed(h_read(h_cat3("examples/render/",name,".html")),"../../libs/engine/web.js",render_page_js(host));
    if h_equal(name,"atelier") {
        let portraits=h_read("examples/render/atelier-cast.webp");
        page=render_embed(page,"./atelier-cast.webp",render_data_url("data:image/webp;base64,",portraits,h_file_size));
    }
    let bytes=h_read(wasm);let size=h_file_size;
    h_assert(size>=8 && !load8(bytes) && h_bytes(bytes+1,"asm",3),"expected a Wasm module");
    page=render_embed(page,h_cat3("./",name,".wasm"),render_data_url("data:application/wasm;base64,",bytes,size));
    h_mkdir(h_dir(output));h_save(output,page);return 1;
}
fn render_page(argc,argv,name,default_path) {
    h_environment(argc,argv);
    let wasm=b_option(argc,argv,"--wasm",0);
    if !wasm {
        let compiler=b_option(argc,argv,"--compiler","flexscript");
        let root="build/render/wasm";h_mkdir(root);
        h_ok(h_args("cp","-aL","libs",root,0,0));
        if h_equal(name,"impact") {h_ok(h_args("cp","-aL","lib",root,0,0));}
        h_ok(h_args("cp","-aL","platform/wasm/.",root,0,0));
        wasm=h_cat3("build/render/",name,".wasm");
        h_setenv("FLEXSCRIPT_LIB",h_real("build/render/wasm/libs"));
        h_ok(h_args(compiler,"--target","wasm32",h_cat3("examples/render/",name,"-web.flex"),"-o",wasm));
    }
    let output=b_option(argc,argv,"--output",default_path);
    render_bundle(name,wasm,output);
    h_print(1,h_cat3("Wrote ",output,"\n"));return 0;
}
