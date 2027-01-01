// From the SDK root: build/test-webrtc build/stage2 chromium
import "../monolith/cdp.flex";

fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc==3,"Usage: test-webrtc COMPILER CHROMIUM");
    let compiler=h_real(load64(argv+8));let temp=h_temp();
    let unit=h_join(temp,"queues");
    h_compile(compiler,"tests/webrtc/queues.flex",unit);
    h_print(1,h_out(h_ok(h_args(unit,0,0,0,0,0))));
    h_ok(h_args(compiler,"--target","wasm32","tests/webrtc/loopback.flex","-o",h_join(temp,"loopback.wasm")));
    h_ok(h_args("cp","tests/webrtc/index.html","libs/webrtc/web.js","platform/wasm-host.js",temp,0));
    let profile=h_join(temp,"profile");
    let args=h_args(load64(argv+16),"--headless","--disable-gpu","--no-sandbox","--no-first-run","--allow-file-access-from-files");
    h_add(args,h_cat("--user-data-dir=",profile));h_add(args,"--remote-debugging-port=0");h_add(args,"about:blank");
    cd_chrome=h_spawn(args,"",0);
    let file=h_join(profile,"DevToolsActivePort");let end=net_now()+30000;
    while !cd_port && net_now()<end && h_status(cd_chrome)== -999 {
        h_pump(cd_chrome,10);cd_port=cd_port_file(file);
    }
    let result="Chromium did not start";
    if cd_port {
        let tab=cd_tab(h_cat("file://",h_join(temp,"index.html")));
        end=net_now()+25000;
        result="Running";
        while net_now()<end && (h_equal(result,"Running") || !h_len(result)) {
            h_sleep(50);result=j_value(cd_eval(tab,"document.title"));
        }
        cd_close(tab);
    }
    h_stop(cd_chrome);h_remove(temp);
    h_assert(h_equal(result,"PASS"),h_cat("WebRTC browser test failed: ",result));
    h_print(1,"PASS: Chromium WebRTC offer/answer, reliable and lossy channels, bidirectional bytes and close\n");
    return 0;
}
