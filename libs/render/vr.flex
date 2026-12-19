// Stereo and OpenXR VR runtime adapter over libs/render and libs/gui.
// Supports native OpenXR (GLX/EGL) when available and desktop Side-by-Side (SBS) stereo.
import "scene.flex";
import "numeric.flex";
import "matrix.flex";

global VR_AUTO=0;
global VR_OPENXR=1;
global VR_SBS=2;
global VR_HAND_JOINTS=26;
global VR_JOINT_PALM=0;
global VR_JOINT_WRIST=1;
global VR_JOINT_THUMB_TIP=5;
global VR_JOINT_INDEX_MCP=7;
global VR_JOINT_INDEX_TIP=10;
global VR_JOINT_MIDDLE_TIP=15;
global VR_JOINT_RING_TIP=20;
global VR_JOINT_LITTLE_TIP=25;
global VR_GESTURE_PINCH_INDEX=1;
global VR_GESTURE_PINCH_MIDDLE=2;
global VR_GESTURE_PINCH_RING=4;
global VR_GESTURE_PINCH_LITTLE=8;
global VR_GESTURE_GRAB=16;
global VR_GESTURE_OPEN=32;

fn render__vr_cstr(dst,max_len,src) {
    let i=0;
    while i<max_len-1 && load8(src+i) {store8(dst+i,load8(src+i));i=i+1;}
    store8(dst+i,0);
    return i;
}
fn render__vr_streq(a,b) {
    let i=0;
    while load8(a+i)==load8(b+i) {
        if !load8(a+i) {return 1;}
        i=i+1;
    }
    return 0;
}
fn render__vr_proc(inst,get_proc,name) {
    let scratch=alloc(16);
    store64(scratch,0);
    let rc=ffi_call_i32(get_proc,inst,name,scratch,0,0,0);
    let sym=load64(scratch);
    syscall(11,scratch,16,0,0,0,0);
    if rc<0 {return 0;}
    return sym;
}
fn render_vr_openxr_available() {
    let lib=ffi_open("libopenxr_loader.so.1");
    if !lib {lib=ffi_open("libopenxr_loader.so");}
    if !lib {return 0;}
    let sym=ffi_symbol(lib,"xrCreateInstance");
    ffi_close(lib);
    return sym!=0;
}
fn render__vr_rotate_xz(v,sn,cs) {
    let x=load64(v);let z=load64(v+16);
    store64(v,(cs*x-sn*z)/1000000);
    store64(v+16,(sn*x+cs*z)/1000000);
}
// Decode one raw 64-byte OpenXR XrView into pos_out (24B mm), basis_out (72B millionths)
// and tans_out (32B: tan_left, tan_right, tan_down, tan_up in millionths).
fn render_vr_decode_view(xr_view,pos_out,basis_out,tans_out) {
    if !xr_view || !pos_out || !basis_out || !tans_out {return 0;}
    let qx=render_load_f32(xr_view+16,1000000);
    let qy=render_load_f32(xr_view+20,1000000);
    let qz=render_load_f32(xr_view+24,1000000);
    let qw=render_load_f32(xr_view+28,1000000);
    if !render_quat_basis(basis_out,qx,qy,qz,qw) {return 0;}
    store64(pos_out,render_load_f32(xr_view+32,1000));
    store64(pos_out+8,render_load_f32(xr_view+36,1000));
    store64(pos_out+16,render_load_f32(xr_view+40,1000));
    store64(tans_out,render_tan_millionths(render_load_f32(xr_view+44,1000000)));
    store64(tans_out+8,render_tan_millionths(render_load_f32(xr_view+48,1000000)));
    store64(tans_out+16,render_tan_millionths(render_load_f32(xr_view+56,1000000)));
    store64(tans_out+24,render_tan_millionths(render_load_f32(xr_view+52,1000000)));
    return 1;
}
fn render__vr_fn(vr,idx) {return load64(load64(vr+248)+idx*8);}
fn render__vr_load_procs(vr,inst,get_proc) {
    let t=alloc(320);gui__zero(t,320);store64(vr+248,t);
    let names=alloc(40*8);
    store64(names+0,"xrDestroyInstance");
    store64(names+8,"xrGetSystem");
    store64(names+16,"xrEnumerateViewConfigurationViews");
    store64(names+24,"xrEnumerateSwapchainFormats");
    store64(names+32,"xrCreateSession");
    store64(names+40,"xrDestroySession");
    store64(names+48,"xrBeginSession");
    store64(names+56,"xrEndSession");
    store64(names+64,"xrCreateReferenceSpace");
    store64(names+72,"xrDestroySpace");
    store64(names+80,"xrCreateSwapchain");
    store64(names+88,"xrDestroySwapchain");
    store64(names+96,"xrEnumerateSwapchainImages");
    store64(names+104,"xrAcquireSwapchainImage");
    store64(names+112,"xrWaitSwapchainImage");
    store64(names+120,"xrReleaseSwapchainImage");
    store64(names+128,"xrWaitFrame");
    store64(names+136,"xrBeginFrame");
    store64(names+144,"xrEndFrame");
    store64(names+152,"xrLocateViews");
    store64(names+160,"xrPollEvent");
    store64(names+168,"xrStringToPath");
    store64(names+176,"xrCreateActionSet");
    store64(names+184,"xrDestroyActionSet");
    store64(names+192,"xrCreateAction");
    store64(names+200,"xrCreateActionSpace");
    store64(names+208,"xrSuggestInteractionProfileBindings");
    store64(names+216,"xrAttachSessionActionSets");
    store64(names+224,"xrSyncActions");
    store64(names+232,"xrGetActionStateBoolean");
    store64(names+240,"xrGetActionStateFloat");
    store64(names+248,"xrGetActionStateVector2f");
    store64(names+256,"xrLocateSpace");
    store64(names+264,"xrGetOpenGLGraphicsRequirementsKHR");
    store64(names+272,"xrGetSystemProperties");
    store64(names+280,"xrCreateHandTrackerEXT");
    store64(names+288,"xrDestroyHandTrackerEXT");
    store64(names+296,"xrLocateHandJointsEXT");
    let i=0;let ok=1;
    while i<38 {
        let p=render__vr_proc(inst,get_proc,load64(names+i*8));
        if !p && i!=33 && i<35 {ok=0;}
        store64(t+i*8,p);
        i=i+1;
    }
    syscall(11,names,40*8,0,0,0,0);
    return ok;
}
fn render__vr_path(vr,str) {
    let out=load64(vr+256);store64(out,0);
    if ffi_call_i32(render__vr_fn(vr,21),load64(vr+104),str,out,0,0,0)<0 {return 0;}
    return load64(out);
}
fn render__vr_create_action(vr,aset,name,kind,sub_count,subs) {
    let info=load64(vr+256);gui__zero(info,224);
    gui__put32(info,29);
    render__vr_cstr(info+16,64,name);
    gui__put32(info+80,kind);
    gui__put32(info+84,sub_count);
    store64(info+88,subs);
    render__vr_cstr(info+96,128,name);
    let out=info+240;store64(out,0);
    if ffi_call_i32(render__vr_fn(vr,24),aset,info,out,0,0,0)<0 {return 0;}
    return load64(out);
}
fn render__vr_setup_actions(vr) {
    let acts=gui__zero(alloc(416),416);store64(vr+240,acts);
    let info=load64(vr+256);gui__zero(info,256);
    gui__put32(info,28);
    render__vr_cstr(info+16,64,"gameplay");
    render__vr_cstr(info+80,128,"Gameplay");
    gui__put32(info+208,0);
    let out=info+240;store64(out,0);
    if ffi_call_i32(render__vr_fn(vr,22),load64(vr+104),info,out,0,0,0)<0 {return 0;}
    let aset=load64(out);store64(vr+232,aset);
    let hl=render__vr_path(vr,"/user/hand/left");
    let hr=render__vr_path(vr,"/user/hand/right");
    store64(acts,hl);store64(acts+8,hr);
    let a_pose=render__vr_create_action(vr,aset,"hand_pose",4,2,acts);
    let a_trig=render__vr_create_action(vr,aset,"trigger",2,2,acts);
    let a_grip=render__vr_create_action(vr,aset,"grip",2,2,acts);
    let a_stick=render__vr_create_action(vr,aset,"move",3,2,acts);
    let a_btn_a=render__vr_create_action(vr,aset,"primary",1,2,acts);
    let a_btn_b=render__vr_create_action(vr,aset,"secondary",1,2,acts);
    store64(acts+16,a_pose);store64(acts+24,a_trig);store64(acts+32,a_grip);
    store64(acts+40,a_stick);store64(acts+48,a_btn_a);store64(acts+56,a_btn_b);

    let h=0;
    while h<2 {
        gui__zero(info,64);gui__put32(info,38);
        store64(info+16,a_pose);store64(info+24,load64(acts+h*8));
        gui__put32(info+44,1065353216);
        store64(out,0);
        if ffi_call_i32(render__vr_fn(vr,25),load64(vr+120),info,out,0,0,0)>=0 {
            store64(acts+64+h*8,load64(out));
        }
        h=h+1;
    }

    // Bindings for Touch controller and fallback KHR simple controller.
    let binds=alloc(192);
    let prof=render__vr_path(vr,"/interaction_profiles/oculus/touch_controller");
    if prof {
        let nb=0;
        store64(binds+nb*16,a_pose);store64(binds+nb*16+8,render__vr_path(vr,"/user/hand/left/input/aim/pose"));nb=nb+1;
        store64(binds+nb*16,a_pose);store64(binds+nb*16+8,render__vr_path(vr,"/user/hand/right/input/aim/pose"));nb=nb+1;
        store64(binds+nb*16,a_trig);store64(binds+nb*16+8,render__vr_path(vr,"/user/hand/left/input/trigger/value"));nb=nb+1;
        store64(binds+nb*16,a_trig);store64(binds+nb*16+8,render__vr_path(vr,"/user/hand/right/input/trigger/value"));nb=nb+1;
        store64(binds+nb*16,a_grip);store64(binds+nb*16+8,render__vr_path(vr,"/user/hand/left/input/squeeze/value"));nb=nb+1;
        store64(binds+nb*16,a_grip);store64(binds+nb*16+8,render__vr_path(vr,"/user/hand/right/input/squeeze/value"));nb=nb+1;
        store64(binds+nb*16,a_stick);store64(binds+nb*16+8,render__vr_path(vr,"/user/hand/left/input/thumbstick"));nb=nb+1;
        store64(binds+nb*16,a_stick);store64(binds+nb*16+8,render__vr_path(vr,"/user/hand/right/input/thumbstick"));nb=nb+1;
        store64(binds+nb*16,a_btn_a);store64(binds+nb*16+8,render__vr_path(vr,"/user/hand/left/input/x/click"));nb=nb+1;
        store64(binds+nb*16,a_btn_b);store64(binds+nb*16+8,render__vr_path(vr,"/user/hand/left/input/y/click"));nb=nb+1;
        store64(binds+nb*16,a_btn_a);store64(binds+nb*16+8,render__vr_path(vr,"/user/hand/right/input/a/click"));nb=nb+1;
        store64(binds+nb*16,a_btn_b);store64(binds+nb*16+8,render__vr_path(vr,"/user/hand/right/input/b/click"));nb=nb+1;
        gui__zero(info,48);gui__put32(info,51);
        store64(info+16,prof);gui__put32(info+24,nb);store64(info+32,binds);
        ffi_call_i32(render__vr_fn(vr,26),load64(vr+104),info,0,0,0,0);
    }
    prof=render__vr_path(vr,"/interaction_profiles/khr/simple_controller");
    if prof {
        store64(binds,a_pose);store64(binds+8,render__vr_path(vr,"/user/hand/left/input/aim/pose"));
        store64(binds+16,a_pose);store64(binds+24,render__vr_path(vr,"/user/hand/right/input/aim/pose"));
        store64(binds+32,a_btn_a);store64(binds+40,render__vr_path(vr,"/user/hand/right/input/select/click"));
        store64(binds+48,a_btn_b);store64(binds+56,render__vr_path(vr,"/user/hand/left/input/menu/click"));
        gui__zero(info,48);gui__put32(info,51);
        store64(info+16,prof);gui__put32(info+24,4);store64(info+32,binds);
        ffi_call_i32(render__vr_fn(vr,26),load64(vr+104),info,0,0,0,0);
    }
    syscall(11,binds,192,0,0,0,0);
    gui__zero(info,32);gui__put32(info,60);gui__put32(info+16,1);store64(info+24,vr+232);
    return ffi_call_i32(render__vr_fn(vr,27),load64(vr+120),info,0,0,0,0)>=0;
}
fn render__vr_joint_dist(joints,a,b) {
    let ja=joints+a*32;let jb=joints+b*32;
    if !load64(ja+24) || !load64(jb+24) {return -1;}
    let dx=load64(ja)-load64(jb);
    let dy=load64(ja+8)-load64(jb+8);
    let dz=load64(ja+16)-load64(jb+16);
    return fixed3_root(dx*dx+dy*dy+dz*dz);
}
// Decode OpenXR XrHandJointLocationEXT array (count * 40B) into out_joints (26 * 32B: x,y,z,rad in mm).
fn render_vr_decode_hand_joints(xr_locs,count,out_joints,palm_pos_out,palm_basis_out) {
    if !xr_locs || !out_joints || count<1 {return 0;}
    gui__zero(out_joints,VR_HAND_JOINTS*32);
    if count>VR_HAND_JOINTS {count=VR_HAND_JOINTS;}
    let i=0;let valid=0;
    while i<count {
        let src=xr_locs+i*40;
        let flags=load64(src);
        if (flags&2)!=0 {
            let dst=out_joints+i*32;
            let px=render_load_f32(src+24,1000);
            let py=render_load_f32(src+28,1000);
            let pz=render_load_f32(src+32,1000);
            let rad=render_load_f32(src+36,1000);
            if rad<4 {rad=4;}else if rad>60 {rad=60;}
            store64(dst,px);store64(dst+8,py);store64(dst+16,pz);store64(dst+24,rad);
            if i==0 {
                if palm_pos_out {store64(palm_pos_out,px);store64(palm_pos_out+8,py);store64(palm_pos_out+16,pz);}
                if palm_basis_out && (flags&1)!=0 {
                    render_quat_basis(palm_basis_out,render_load_f32(src+8,1000000),
                        render_load_f32(src+12,1000000),render_load_f32(src+16,1000000),
                        render_load_f32(src+20,1000000));
                }
            }
            valid=valid+1;
        }
        i=i+1;
    }
    return valid;
}
// Analyze decoded 26-joint buffer and write 24 bytes: flags(0), pinch_x1000(8), grab_x1000(16).
fn render_vr_analyze_hand(joints,out_24) {
    if !joints || !out_24 {return 0;}
    gui__zero(out_24,24);
    let flags=0;let pinch=0;let grab=0;
    let d_idx=render__vr_joint_dist(joints,VR_JOINT_THUMB_TIP,VR_JOINT_INDEX_TIP);
    if d_idx>=0 {
        pinch=(58-d_idx)*1000/40;
        if pinch<0 {pinch=0;}else if pinch>1000 {pinch=1000;}
        if d_idx<=30 {flags=flags|VR_GESTURE_PINCH_INDEX;}
    }
    let d_mid=render__vr_joint_dist(joints,VR_JOINT_THUMB_TIP,VR_JOINT_MIDDLE_TIP);
    if d_mid>=0 && d_mid<=30 {flags=flags|VR_GESTURE_PINCH_MIDDLE;}
    let d_rng=render__vr_joint_dist(joints,VR_JOINT_THUMB_TIP,VR_JOINT_RING_TIP);
    if d_rng>=0 && d_rng<=30 {flags=flags|VR_GESTURE_PINCH_RING;}
    let d_lit=render__vr_joint_dist(joints,VR_JOINT_THUMB_TIP,VR_JOINT_LITTLE_TIP);
    if d_lit>=0 && d_lit<=30 {flags=flags|VR_GESTURE_PINCH_LITTLE;}
    let sum=0;let cnt=0;
    let d=render__vr_joint_dist(joints,VR_JOINT_PALM,VR_JOINT_INDEX_TIP);if d>=0 {sum=sum+d;cnt=cnt+1;}
    d=render__vr_joint_dist(joints,VR_JOINT_PALM,VR_JOINT_MIDDLE_TIP);if d>=0 {sum=sum+d;cnt=cnt+1;}
    d=render__vr_joint_dist(joints,VR_JOINT_PALM,VR_JOINT_RING_TIP);if d>=0 {sum=sum+d;cnt=cnt+1;}
    d=render__vr_joint_dist(joints,VR_JOINT_PALM,VR_JOINT_LITTLE_TIP);if d>=0 {sum=sum+d;cnt=cnt+1;}
    if cnt>=3 {
        let mean=sum/cnt;
        grab=(105-mean)*20;
        if grab<0 {grab=0;}else if grab>1000 {grab=1000;}
        if grab>=700 {flags=flags|VR_GESTURE_GRAB;}
        else if grab<=250 && !(flags&15) {flags=flags|VR_GESTURE_OPEN;}
    }
    if d_idx<0 && cnt==0 {return 0;}
    store64(out_24,flags);store64(out_24+8,pinch);store64(out_24+16,grab);
    return 1;
}
fn render__vr_setup_hand_tracking(vr,has_ht) {
    if !has_ht || !render__vr_fn(vr,34) || !render__vr_fn(vr,35) ||
       !render__vr_fn(vr,36) || !render__vr_fn(vr,37) {
        return 0;
    }
    let scratch=load64(vr+256);
    let sys_props=scratch;let ht_props=scratch+512;
    gui__zero(sys_props,384);gui__zero(ht_props,24);
    gui__put32(ht_props,1000051000);
    gui__put32(sys_props,5);store64(sys_props+8,ht_props);
    if ffi_call_i32(render__vr_fn(vr,34),load64(vr+104),load64(vr+112),sys_props,0,0,0)<0 {return 0;}
    if !gui__u32(ht_props+16) {return 0;}
    let hands=gui__zero(alloc(1952),1952);store64(vr+264,hands);
    let ci=scratch;let out=scratch+64;
    let h=0;let ok=0;
    while h<2 {
        gui__zero(ci,24);gui__put32(ci,1000051001);
        gui__put32(ci+16,h+1);gui__put32(ci+20,0);
        store64(out,0);
        if ffi_call_i32(render__vr_fn(vr,35),load64(vr+120),ci,out,0,0,0)>=0 && load64(out) {
            store64(hands+h*8,load64(out));
            ok=1;
        }
        h=h+1;
    }
    store64(vr+272,ok);
    return ok;
}
fn render__vr_make_binding(vr,d,use_egl) {
    let w=load64(d);let wp=gui__record(w);if !wp {return 0;}
    let is_egl=load64(wp+648)==2;
    let bind=load64(vr+256)+512;gui__zero(bind,64);
    if is_egl {
        if !use_egl {return gui__fail("OpenXR runtime lacks XR_MNDX_egl_enable for headless EGL");}
        let st=load64(wp);
        gui__put32(bind,1000048004);
        store64(bind+16,load64(st+40));
        store64(bind+24,load64(st+16));
        store64(bind+32,0);
        store64(bind+40,load64(st+32));
        return bind;
    }
    if !gui__sdl {return gui__fail("SDL2 window required for OpenXR GLX session");}
    let info=bind+128;gui__zero(info,72);
    gui__call("SDL_GetVersion",info,0,0,0,0,0);
    if gui__int("SDL_GetWindowWMInfo",load64(wp),info,0,0,0,0)<=0 {return gui__fail("SDL_GetWindowWMInfo unavailable");}
    if gui__u32(info+4)!=2 {return gui__fail("OpenXR desktop OpenGL requires X11/GLX window");}
    let xdpy=load64(info+8);
    let glx_lib=ffi_open("libGL.so.1");
    if !glx_lib {return gui__fail("libGL.so.1 unavailable");}
    let fn_ctx=ffi_symbol(glx_lib,"glXGetCurrentContext");
    let fn_drw=ffi_symbol(glx_lib,"glXGetCurrentDrawable");
    let fn_qctx=ffi_symbol(glx_lib,"glXQueryContext");
    let fn_cfg=ffi_symbol(glx_lib,"glXChooseFBConfig");
    let fn_attr=ffi_symbol(glx_lib,"glXGetFBConfigAttrib");
    if !fn_ctx || !fn_drw || !fn_qctx || !fn_cfg || !fn_attr {
        ffi_close(glx_lib);return gui__fail("Incomplete GLX entry points for OpenXR");
    }
    let ctx=ffi_call(fn_ctx,0,0,0,0,0,0);
    let drw=ffi_call(fn_drw,0,0,0,0,0,0);
    let word=bind+256;let fbcfg=0;let vid=0;
    gui__put32(word,0);
    if ctx && ffi_call_i32(fn_qctx,xdpy,ctx,0x8013,word,0,0)==0 {
        let fbid=gui__u32(word);
        let qattr=bind+272;
        gui__put32(qattr,0x8013);gui__put32(qattr+4,fbid);gui__put32(qattr+8,0);
        gui__put32(word+8,0);
        let list=ffi_call(fn_cfg,xdpy,0,qattr,word+8,0,0);
        if list && gui__u32(word+8)>0 {
            fbcfg=load64(list);
            ffi_call_i32(fn_attr,xdpy,fbcfg,0x800b,word+16,0,0);
            vid=gui__u32(word+16);
        }
    }
    ffi_close(glx_lib);
    if !ctx || !drw || !fbcfg {return gui__fail("Could not query GLX FBConfig for OpenXR");}
    gui__put32(bind,1000023001);
    store64(bind+16,xdpy);gui__put32(bind+24,vid);
    store64(bind+32,fbcfg);store64(bind+40,drw);store64(bind+48,ctx);
    return bind;
}
fn render__vr_open_openxr(vr,d,app_name) {
    let lib=ffi_open("libopenxr_loader.so.1");
    if !lib {lib=ffi_open("libopenxr_loader.so");}
    if !lib {return gui__fail("OpenXR loader (libopenxr_loader.so.1) not found");}
    store64(vr+96,lib);
    let fn_enum=ffi_symbol(lib,"xrEnumerateInstanceExtensionProperties");
    let fn_create=ffi_symbol(lib,"xrCreateInstance");
    let fn_proc=ffi_symbol(lib,"xrGetInstanceProcAddr");
    if !fn_enum || !fn_create || !fn_proc {return gui__fail("Incomplete OpenXR loader");}
    let cnt=load64(vr+256);gui__put32(cnt,0);
    if ffi_call_i32(fn_enum,0,0,cnt,0,0,0)<0 {return gui__fail("xrEnumerateInstanceExtensionProperties failed");}
    let n_ext=gui__u32(cnt);let has_gl=0;let has_egl=0;let has_ht=0;
    if n_ext>0 {
        let exts=alloc(n_ext*152);let k=0;
        while k<n_ext {gui__zero(exts+k*152,152);gui__put32(exts+k*152,2);k=k+1;}
        ffi_call_i32(fn_enum,0,n_ext,cnt,exts,0,0);
        k=0;
        while k<n_ext {
            if render__vr_streq(exts+k*152+16,"XR_KHR_opengl_enable") {has_gl=1;}
            if render__vr_streq(exts+k*152+16,"XR_MNDX_egl_enable") {has_egl=1;}
            if render__vr_streq(exts+k*152+16,"XR_EXT_hand_tracking") {has_ht=1;}
            k=k+1;
        }
        syscall(11,exts,n_ext*152,0,0,0,0);
    }
    if !has_gl {return gui__fail("OpenXR runtime does not support XR_KHR_opengl_enable");}
    let ext_ptrs=load64(vr+256)+512;
    store64(ext_ptrs,"XR_KHR_opengl_enable");
    let n_en=1;
    if has_egl {store64(ext_ptrs+n_en*8,"XR_MNDX_egl_enable");n_en=n_en+1;}
    if has_ht {store64(ext_ptrs+n_en*8,"XR_EXT_hand_tracking");n_en=n_en+1;}
    let ici=load64(vr+256);gui__zero(ici,328);
    gui__put32(ici,3);
    render__vr_cstr(ici+24,128,app_name);gui__put32(ici+152,1);
    render__vr_cstr(ici+156,128,"Flexscript");gui__put32(ici+284,1);
    store64(ici+288,1<<48);
    gui__put32(ici+312,n_en);store64(ici+320,ext_ptrs);
    let inst_out=ici+336;store64(inst_out,0);
    if ffi_call_i32(fn_create,ici,inst_out,0,0,0,0)<0 {return gui__fail("xrCreateInstance failed");}
    let inst=load64(inst_out);store64(vr+104,inst);
    if !render__vr_load_procs(vr,inst,fn_proc) {return gui__fail("Failed loading OpenXR functions");}

    let sgi=ici;gui__zero(sgi,24);gui__put32(sgi,4);gui__put32(sgi+16,1);
    let sys_out=ici+32;store64(sys_out,0);
    if ffi_call_i32(render__vr_fn(vr,1),inst,sgi,sys_out,0,0,0)<0 {return gui__fail("No OpenXR VR headset detected");}
    let sys_id=load64(sys_out);store64(vr+112,sys_id);
    let req=ici;gui__zero(req,32);gui__put32(req,1000023005);
    if render__vr_fn(vr,33) {ffi_call_i32(render__vr_fn(vr,33),inst,sys_id,req,0,0,0);}

    let vcfg=ici+128;gui__zero(vcfg,80);gui__put32(vcfg,41);gui__put32(vcfg+40,41);
    gui__put32(ici,0);
    if ffi_call_i32(render__vr_fn(vr,2),inst,sys_id,2,2,ici,vcfg)<0 || gui__u32(ici)<2 {
        return gui__fail("Failed querying OpenXR stereo views");
    }
    let rec_w=gui__u32(vcfg+16);let rec_h=gui__u32(vcfg+24);
    if rec_w>0 && rec_h>0 && (!load64(vr+16) || !load64(vr+24)) {
        store64(vr+16,rec_w);store64(vr+24,rec_h);
    }
    if !load64(vr+16) {store64(vr+16,1280);store64(vr+24,1280);}

    let binding=render__vr_make_binding(vr,d,has_egl);
    if !binding {return 0;}
    let sci=ici;gui__zero(sci,32);gui__put32(sci,8);store64(sci+8,binding);store64(sci+24,sys_id);
    let sess_out=ici+40;store64(sess_out,0);
    if ffi_call_i32(render__vr_fn(vr,4),inst,sci,sess_out,0,0,0)<0 {return gui__fail("xrCreateSession failed");}
    let sess=load64(sess_out);store64(vr+120,sess);

    let rsci=ici;gui__zero(rsci,48);gui__put32(rsci,37);gui__put32(rsci+16,2);gui__put32(rsci+32,1065353216);
    let sp_out=ici+56;store64(sp_out,0);
    if ffi_call_i32(render__vr_fn(vr,8),sess,rsci,sp_out,0,0,0)<0 {return gui__fail("xrCreateReferenceSpace failed");}
    store64(vr+128,load64(sp_out));

    // Query swapchain formats (prefer GL_SRGB8_ALPHA8 = 0x8c43 or GL_RGBA8 = 0x8058).
    let fmts=ici+64;gui__put32(ici,0);
    ffi_call_i32(render__vr_fn(vr,3),sess,0,ici,0,0,0);
    let n_fmt=gui__u32(ici);let fmt=0x8058;
    if n_fmt>0 {
        let cap=n_fmt;if cap>64 {cap=64;}
        ffi_call_i32(render__vr_fn(vr,3),sess,cap,ici,fmts,0,0);
        let picked=load64(fmts);let fi=0;
        while fi<cap {
            let f=load64(fmts+fi*8);
            if f==0x8058 || f==0x8c43 {picked=f;fi=cap;}
            fi=fi+1;
        }
        fmt=picked;
    }

    let ew=load64(vr+16);let eh=load64(vr+24);
    let eye=0;
    while eye<2 {
        let swi=ici;gui__zero(swi,64);gui__put32(swi,9);
        store64(swi+24,0x11);store64(swi+32,fmt);
        gui__put32(swi+40,1);gui__put32(swi+44,ew);gui__put32(swi+48,eh);
        gui__put32(swi+52,1);gui__put32(swi+56,1);gui__put32(swi+60,1);
        let sc_out=ici+72;store64(sc_out,0);
        if ffi_call_i32(render__vr_fn(vr,10),sess,swi,sc_out,0,0,0)<0 {return gui__fail("xrCreateSwapchain failed");}
        let sc=load64(sc_out);store64(vr+136+eye*8,sc);
        gui__put32(ici,0);
        ffi_call_i32(render__vr_fn(vr,12),sc,0,ici,0,0,0);
        let cnt_img=gui__u32(ici);if !cnt_img {return gui__fail("Empty OpenXR swapchain");}
        let imgs=alloc(cnt_img*24);let ii=0;
        while ii<cnt_img {gui__zero(imgs+ii*24,24);gui__put32(imgs+ii*24,1000023004);ii=ii+1;}
        ffi_call_i32(render__vr_fn(vr,12),sc,cnt_img,ici,imgs,0,0);
        let texs=alloc(cnt_img*8);ii=0;
        while ii<cnt_img {store64(texs+ii*8,gui__u32(imgs+ii*24+16));ii=ii+1;}
        syscall(11,imgs,cnt_img*24,0,0,0,0);
        store64(vr+152+eye*8,texs);store64(vr+168+eye*8,cnt_img);
        let fbo=render_external_fbo(d,ew,eh);if !fbo {return 0;}
        store64(vr+80+eye*8,fbo);
        eye=eye+1;
    }
    render__vr_setup_actions(vr);
    render__vr_setup_hand_tracking(vr,has_ht);
    return 1;
}
fn render_vr_open(d,mode,app_name,eye_w,eye_h) {
    if !d || !render_live(d) || mode<VR_AUTO || mode>VR_SBS {return gui__fail("Invalid VR session parameters");}
    if render_is_webgpu(d) {return gui__fail("Native VR requires the OpenGL renderer");}
    if !app_name {app_name="FlexscriptVR";}
    let vr=gui__zero(alloc(280),280);
    store64(vr,d);
    store64(vr+16,eye_w);store64(vr+24,eye_h);
    store64(vr+32,64);store64(vr+40,5000);
    store64(vr+56,1);store64(vr+184,-1);store64(vr+192,-1);
    store64(vr+256,gui__zero(alloc(4096),4096));

    if mode==VR_OPENXR || mode==VR_AUTO {
        let views=gui__zero(alloc(128),128);
        gui__put32(views,7);gui__put32(views+64,7);
        store64(vr+208,views);
        let pviews=gui__zero(alloc(192),192);
        gui__put32(pviews,48);gui__put32(pviews+96,48);
        store64(vr+216,pviews);
        let layer=gui__zero(alloc(48),48);
        gui__put32(layer,35);store64(layer+40,pviews);
        store64(vr+224,layer);
        if render__vr_open_openxr(vr,d,app_name) {
            store64(vr+8,VR_OPENXR);
            return vr;
        }
        let err=gui_error;
        render_vr_close(vr);
        if mode==VR_OPENXR {gui_error=err;return 0;}
        gui_error=0;
        vr=gui__zero(alloc(280),280);
        store64(vr,d);store64(vr+16,eye_w);store64(vr+24,eye_h);
        store64(vr+32,64);store64(vr+40,5000);store64(vr+56,1);
        store64(vr+184,-1);store64(vr+192,-1);
        store64(vr+256,gui__zero(alloc(4096),4096));
    }

    if load64(vr+16)<=0 {store64(vr+16,640);}
    if load64(vr+24)<=0 {store64(vr+24,720);}
    let ew=load64(vr+16);let eh=load64(vr+24);
    let t0=render_color_target(d,ew,eh);if !t0 {render_vr_close(vr);return 0;}
    let t1=render_color_target(d,ew,eh);if !t1 {render_color_target_close(t0);render_vr_close(vr);return 0;}
    store64(vr+8,VR_SBS);store64(vr+80,t0);store64(vr+88,t1);
    store64(vr+48,1);
    return vr;
}
fn render_vr_backend(vr) {if !vr {return 0;}return load64(vr+8);}
fn render_vr_eye_width(vr) {if !vr {return 0;}return load64(vr+16);}
fn render_vr_eye_height(vr) {if !vr {return 0;}return load64(vr+24);}
fn render_vr_ipd(vr) {if !vr {return 0;}return load64(vr+32);}
fn render_vr_set_ipd(vr,ipd_mm) {if vr && ipd_mm>=35 && ipd_mm<=90 {store64(vr+32,ipd_mm);}return 1;}
fn render_vr_set_focus(vr,focus_mm) {if vr && focus_mm>=0 {store64(vr+40,focus_mm);}return 1;}
fn render_vr_should_render(vr) {if !vr {return 0;}return load64(vr+48);}
fn render_vr_running(vr) {if !vr {return 0;}return load64(vr+56);}
fn render_vr_eye_target(vr,eye) {if !vr || (eye!=0 && eye!=1) {return 0;}return load64(vr+80+eye*8);}

fn render__vr_poll_events(vr) {
    let ev=load64(vr+256);
    while 1 {
        gui__zero(ev,32);gui__put32(ev,16);
        let rc=ffi_call_i32(render__vr_fn(vr,20),load64(vr+104),ev,0,0,0,0);
        if rc!=0 {return 1;}
        let et=gui__u32(ev);
        if et==18 {
            let st=gui__u32(ev+24);store64(vr+64,st);
            if st==3 {
                let sbi=ev+256;gui__zero(sbi,24);gui__put32(sbi,10);gui__put32(sbi+16,2);
                if ffi_call_i32(render__vr_fn(vr,6),load64(vr+120),sbi,0,0,0,0)>=0 {store64(vr+72,1);}
            }else if st==4 {
                ffi_call_i32(render__vr_fn(vr,7),load64(vr+120),0,0,0,0,0);
                store64(vr+72,0);
            }else if st==5 || st==6 {
                store64(vr+56,0);store64(vr+72,0);
            }
        }else if et==17 {
            store64(vr+56,0);
        }
    }
    return 1;
}
fn render__vr_poll_hands(vr) {
    let acts=load64(vr+240);let aset=load64(vr+232);
    if !acts || !aset || !load64(vr+200) {return 0;}
    let info=load64(vr+256);
    store64(info+64,aset);store64(info+72,0);
    gui__zero(info,32);gui__put32(info,61);gui__put32(info+16,1);store64(info+24,info+64);
    if ffi_call_i32(render__vr_fn(vr,28),load64(vr+120),info,0,0,0,0)<0 {return 0;}
    let h=0;
    while h<2 {
        let sub=load64(acts+h*8);
        let dst=acts+128+h*144;gui__zero(dst,144);
        let hsp=load64(acts+64+h*8);
        if hsp {
            let loc=info;gui__zero(loc,56);gui__put32(loc,42);
            if ffi_call_i32(render__vr_fn(vr,32),hsp,load64(vr+128),load64(vr+200),loc,0,0)>=0 {
                let flg=load64(loc+16);
                if (flg&3)==3 {
                    store64(dst,1);
                    render_quat_basis(dst+32,render_load_f32(loc+24,1000000),
                        render_load_f32(loc+28,1000000),render_load_f32(loc+32,1000000),
                        render_load_f32(loc+36,1000000));
                    store64(dst+8,render_load_f32(loc+40,1000));
                    store64(dst+16,render_load_f32(loc+44,1000));
                    store64(dst+24,render_load_f32(loc+48,1000));
                }
            }
        }
        // Poll float trigger/grip, vec2 stick, boolean primary/secondary buttons.
        gui__zero(info,32);gui__put32(info,58);store64(info+16,load64(acts+24));store64(info+24,sub);
        let fl=info+64;gui__zero(fl,40);gui__put32(fl,24);
        if ffi_call_i32(render__vr_fn(vr,30),load64(vr+120),info,fl,0,0,0)>=0 && gui__u32(fl+32) {
            store64(dst+104,render_load_f32(fl+16,1000));
        }
        store64(info+16,load64(acts+32));gui__zero(fl,40);gui__put32(fl,24);
        if ffi_call_i32(render__vr_fn(vr,30),load64(vr+120),info,fl,0,0,0)>=0 && gui__u32(fl+32) {
            store64(dst+112,render_load_f32(fl+16,1000));
        }
        store64(info+16,load64(acts+40));let v2=info+64;gui__zero(v2,48);gui__put32(v2,25);
        if ffi_call_i32(render__vr_fn(vr,31),load64(vr+120),info,v2,0,0,0)>=0 && gui__u32(v2+40) {
            store64(dst+120,render_load_f32(v2+16,1000));
            store64(dst+128,render_load_f32(v2+20,1000));
        }
        let btns=0;
        store64(info+16,load64(acts+48));store64(info+24,sub);
        let bs=info+64;gui__zero(bs,40);gui__put32(bs,23);
        if ffi_call_i32(render__vr_fn(vr,29),load64(vr+120),info,bs,0,0,0)>=0 && gui__u32(bs+32) && gui__u32(bs+16) {
            btns=btns|1;
        }
        store64(info+16,load64(acts+56));store64(info+24,sub);
        gui__zero(bs,40);gui__put32(bs,23);
        if ffi_call_i32(render__vr_fn(vr,29),load64(vr+120),info,bs,0,0,0)>=0 && gui__u32(bs+32) && gui__u32(bs+16) {
            btns=btns|2;
        }
        store64(dst+136,btns);
        h=h+1;
    }
    return 1;
}
fn render__vr_poll_hand_trackers(vr) {
    let hands=load64(vr+264);
    if !hands || !load64(vr+200) || !render__vr_fn(vr,37) {return 0;}
    let scratch=load64(vr+256);
    let li=scratch;let locs=scratch+64;let raw=scratch+256;
    let h=0;
    while h<2 {
        let dst=hands+32+h*960;
        store64(dst,0);
        let ht=load64(hands+h*8);
        if ht {
            gui__zero(li,32);gui__put32(li,1000051002);
            store64(li+16,load64(vr+128));store64(li+24,load64(vr+200));
            gui__zero(locs,32);gui__put32(locs,1000051003);
            gui__put32(locs+20,VR_HAND_JOINTS);store64(locs+24,raw);
            gui__zero(raw,VR_HAND_JOINTS*40);
            if ffi_call_i32(render__vr_fn(vr,37),ht,li,locs,0,0,0)>=0 && gui__u32(locs+16)!=0 {
                gui__zero(dst,960);
                render_vr_decode_hand_joints(raw,VR_HAND_JOINTS,dst+128,dst+104,dst+32);
                store64(dst,1);
                render_vr_analyze_hand(dst+128,dst+8);
            }
        }
        h=h+1;
    }
    return 1;
}
fn render_vr_begin_frame(vr) {
    if !vr || !load64(vr+56) {return 0;}
    if load64(vr+8)==VR_SBS {store64(vr+48,1);return 1;}
    render__vr_poll_events(vr);
    if !load64(vr+72) {store64(vr+48,0);return 1;}
    let scratch=load64(vr+256);
    let fwi=scratch;gui__zero(fwi,16);gui__put32(fwi,33);
    let fs=scratch+16;gui__zero(fs,40);gui__put32(fs,44);
    if ffi_call_i32(render__vr_fn(vr,16),load64(vr+120),fwi,fs,0,0,0)<0 {
        store64(vr+48,0);return 0;
    }
    let dt=load64(fs+16);let should=gui__u32(fs+32)!=0;
    store64(vr+200,dt);store64(vr+48,should);
    let fbi=scratch+64;gui__zero(fbi,16);gui__put32(fbi,46);
    if ffi_call_i32(render__vr_fn(vr,17),load64(vr+120),fbi,0,0,0,0)<0 {return 0;}
    if !should {return 1;}
    let vli=scratch+96;gui__zero(vli,40);gui__put32(vli,6);
    gui__put32(vli+16,2);store64(vli+24,dt);store64(vli+32,load64(vr+128));
    let vs=scratch+144;gui__zero(vs,24);gui__put32(vs,11);
    let vc=scratch+176;gui__put32(vc,0);
    let views=load64(vr+208);gui__zero(views,128);gui__put32(views,7);gui__put32(views+64,7);
    ffi_call_i32(render__vr_fn(vr,19),load64(vr+120),vli,vs,2,vc,views);
    render__vr_poll_hands(vr);
    render__vr_poll_hand_trackers(vr);
    return 1;
}
fn render_vr_eye_begin(vr,eye) {
    let target=render_vr_eye_target(vr,eye);
    if !target || !load64(vr+48) {return 0;}
    let d=load64(vr);
    if load64(vr+8)==VR_OPENXR {
        let sc=load64(vr+136+eye*8);
        let scratch=load64(vr+256);
        let acq=scratch;gui__zero(acq,16);gui__put32(acq,55);
        let idx_out=scratch+16;gui__put32(idx_out,0);
        if ffi_call_i32(render__vr_fn(vr,13),sc,acq,idx_out,0,0,0)<0 {return 0;}
        let idx=gui__u32(idx_out);store64(vr+184+eye*8,idx);
        let wt=scratch+24;gui__zero(wt,24);gui__put32(wt,56);store64(wt+16,100000000);
        ffi_call_i32(render__vr_fn(vr,14),sc,wt,0,0,0,0);
        let tex=load64(load64(vr+152+eye*8)+idx*8);
        if !render_external_attach(target,tex) {return 0;}
    }
    return render_begin(d,target,load64(vr+16),load64(vr+24));
}
fn render_vr_eye_camera(vr,eye,out_mat,eye_out,basis_out,origin_pos,origin_yaw,focal,near,far) {
    if !vr || (eye!=0 && eye!=1) || !out_mat || !eye_out || !basis_out {return 0;}
    let ox=0;let oy=0;let oz=0;
    if origin_pos {ox=load64(origin_pos);oy=load64(origin_pos+8);oz=load64(origin_pos+16);}
    if load64(vr+8)==VR_OPENXR {
        let xv=load64(vr+208)+eye*64;
        let tans=alloc(32);
        if !render_vr_decode_view(xv,eye_out,basis_out,tans) {syscall(11,tans,32,0,0,0,0);return 0;}
        let sn=fixed3_sin(origin_yaw);let cs=fixed3_cos(origin_yaw);
        render__vr_rotate_xz(eye_out,sn,cs);
        store64(eye_out,load64(eye_out)+ox);
        store64(eye_out+8,load64(eye_out+8)+oy);
        store64(eye_out+16,load64(eye_out+16)+oz);
        render__vr_rotate_xz(basis_out,sn,cs);
        render__vr_rotate_xz(basis_out+24,sn,cs);
        render__vr_rotate_xz(basis_out+48,sn,cs);
        let ok=render_frustum_into(out_mat,eye_out,basis_out,
            load64(tans),load64(tans+8),load64(tans+16),load64(tans+24),near,far);
        syscall(11,tans,32,0,0,0,0);
        return ok;
    }
    if !load64(basis_out) && !load64(basis_out+8) && !load64(basis_out+16) {
        let sn=fixed3_sin(origin_yaw);let cs=fixed3_cos(origin_yaw);
        store64(basis_out,sn);store64(basis_out+8,0);store64(basis_out+16,-cs);
        store64(basis_out+24,cs);store64(basis_out+32,0);store64(basis_out+40,sn);
        store64(basis_out+48,0);store64(basis_out+56,1000000);store64(basis_out+64,0);
    }
    let head=alloc(24);
    store64(head,ox);store64(head+8,oy);store64(head+16,oz);
    let ok=render_stereo_eye(out_mat,eye_out,head,basis_out,eye,
        load64(vr+32),load64(vr+40),load64(vr+16),load64(vr+24),focal,near,far);
    syscall(11,head,24,0,0,0,0);
    return ok;
}
fn render_vr_eye_end(vr,eye) {
    if !vr || (eye!=0 && eye!=1) {return 0;}
    if load64(vr+8)==VR_OPENXR && load64(vr+184+eye*8)>=0 {
        let sc=load64(vr+136+eye*8);
        let rls=load64(vr+256);gui__zero(rls,16);gui__put32(rls,57);
        ffi_call_i32(render__vr_fn(vr,15),sc,rls,0,0,0,0);
        store64(vr+184+eye*8,-1);
    }
    return 1;
}
fn render_vr_end_frame(vr,win_w,win_h) {
    if !vr {return 0;}
    let d=load64(vr);let ew=load64(vr+16);let eh=load64(vr+24);
    let t0=load64(vr+80);let t1=load64(vr+88);
    if load64(vr+8)==VR_SBS {
        if win_w>0 && win_h>0 {
            let half=win_w/2;
            render_gl(d,"glBindFramebuffer",0x8d40,0,0,0,0,0);
            render_gl(d,"glViewport",0,0,win_w,win_h,0,0);
            render_gl(d,"glClear",0x4100,0,0,0,0,0);
            render_blit_target(d,t0,0,0,ew,eh,0,0,0,half,win_h);
            render_blit_target(d,t1,0,0,ew,eh,0,half,0,win_w-half,win_h);
            store64(d+120,0);
        }
        return 1;
    }
    if !load64(vr+72) {return 1;}
    let views=load64(vr+208);let pviews=load64(vr+216);let layer=load64(vr+224);
    let ew_i=ew;let eh_i=eh;
    let should=load64(vr+48);
    if should {
        let i=0;
        while i<2 {
            let xv=views+i*64;let pv=pviews+i*96;
            gui__zero(pv,96);gui__put32(pv,48);
            let k=0;while k<44 {store8(pv+16+k,load8(xv+16+k));k=k+1;}
            store64(pv+64,load64(vr+136+i*8));
            gui__put32(pv+80,ew_i);gui__put32(pv+84,eh_i);
            i=i+1;
        }
        store64(layer+24,load64(vr+128));
        gui__put32(layer+32,2);store64(layer+40,pviews);
    }
    let fei=load64(vr+256);gui__zero(fei,48);gui__put32(fei,12);
    store64(fei+16,load64(vr+200));gui__put32(fei+24,1);
    if should {
        store64(fei+40,layer);gui__put32(fei+28,1);store64(fei+32,fei+40);
    }
    ffi_call_i32(render__vr_fn(vr,18),load64(vr+120),fei,0,0,0,0);
    return 1;
}
fn render_vr_hand_tracking_supported(vr) {
    if !vr {return 0;}
    return load64(vr+272);
}
fn render_vr_hand_joints(vr,hand,out_joints) {
    if !vr || (hand!=0 && hand!=1) || !out_joints {return 0;}
    let hands=load64(vr+264);if !hands {return 0;}
    let dst=hands+32+hand*960;
    if !load64(dst) {return 0;}
    bytes_copy(out_joints,dst+128,VR_HAND_JOINTS*32);
    return 1;
}
fn render_vr_hand_gesture(vr,hand,out_32) {
    if !vr || (hand!=0 && hand!=1) || !out_32 {return 0;}
    gui__zero(out_32,32);
    let hands=load64(vr+264);if !hands {return 0;}
    let dst=hands+32+hand*960;
    if !load64(dst) {return 0;}
    store64(out_32,load64(dst+8));
    store64(out_32+8,load64(dst+16));
    store64(out_32+16,load64(dst+24));
    store64(out_32+24,1);
    return 1;
}
fn render_vr_hand_pose(vr,hand,pos_out,basis_out) {
    if !vr || (hand!=0 && hand!=1) {return 0;}
    if load64(vr+240) {
        let src=load64(vr+240)+128+hand*144;
        if load64(src) {
            if pos_out {bytes_copy(pos_out,src+8,24);}
            if basis_out {bytes_copy(basis_out,src+32,72);}
            return 1;
        }
    }
    let hands=load64(vr+264);
    if hands {
        let dst=hands+32+hand*960;
        if load64(dst) {
            if pos_out {bytes_copy(pos_out,dst+104,24);}
            if basis_out {bytes_copy(basis_out,dst+32,72);}
            return 2;
        }
    }
    return 0;
}
fn render_vr_hand_input(vr,hand,out) {
    // Writes: valid(0), trigger_x1000(8), grip_x1000(16), stick_x_x1000(24), stick_y_x1000(32), buttons(40).
    if !vr || (hand!=0 && hand!=1) || !out {return 0;}
    gui__zero(out,48);
    let acts=load64(vr+240);if !acts {return 0;}
    let src=acts+128+hand*144;
    store64(out,load64(src));
    store64(out+8,load64(src+104));store64(out+16,load64(src+112));
    store64(out+24,load64(src+120));store64(out+32,load64(src+128));
    store64(out+40,load64(src+136));
    return 1;
}
fn render_vr_close(vr) {
    if !vr {return 1;}
    if load64(vr+80) {render_color_target_close(load64(vr+80));store64(vr+80,0);}
    if load64(vr+88) {render_color_target_close(load64(vr+88));store64(vr+88,0);}
    if load64(vr+248) {
        let acts=load64(vr+240);
        if acts {
            if load64(acts+64) {ffi_call_i32(render__vr_fn(vr,9),load64(acts+64),0,0,0,0,0);}
            if load64(acts+72) {ffi_call_i32(render__vr_fn(vr,9),load64(acts+72),0,0,0,0,0);}
        }
        let hands=load64(vr+264);
        if hands && render__vr_fn(vr,36) {
            if load64(hands) {ffi_call_i32(render__vr_fn(vr,36),load64(hands),0,0,0,0,0);}
            if load64(hands+8) {ffi_call_i32(render__vr_fn(vr,36),load64(hands+8),0,0,0,0,0);}
        }
        if load64(vr+136) {ffi_call_i32(render__vr_fn(vr,11),load64(vr+136),0,0,0,0,0);}
        if load64(vr+144) {ffi_call_i32(render__vr_fn(vr,11),load64(vr+144),0,0,0,0,0);}
        if load64(vr+128) {ffi_call_i32(render__vr_fn(vr,9),load64(vr+128),0,0,0,0,0);}
        if load64(vr+232) {ffi_call_i32(render__vr_fn(vr,23),load64(vr+232),0,0,0,0,0);}
        if load64(vr+120) {ffi_call_i32(render__vr_fn(vr,5),load64(vr+120),0,0,0,0,0);}
        if load64(vr+104) {ffi_call_i32(render__vr_fn(vr,0),load64(vr+104),0,0,0,0,0);}
        syscall(11,load64(vr+248),320,0,0,0,0);store64(vr+248,0);
    }
    if load64(vr+152) {syscall(11,load64(vr+152),load64(vr+168)*8,0,0,0,0);store64(vr+152,0);}
    if load64(vr+160) {syscall(11,load64(vr+160),load64(vr+176)*8,0,0,0,0);store64(vr+160,0);}
    if load64(vr+208) {syscall(11,load64(vr+208),128,0,0,0,0);store64(vr+208,0);}
    if load64(vr+216) {syscall(11,load64(vr+216),192,0,0,0,0);store64(vr+216,0);}
    if load64(vr+224) {syscall(11,load64(vr+224),48,0,0,0,0);store64(vr+224,0);}
    if load64(vr+240) {syscall(11,load64(vr+240),416,0,0,0,0);store64(vr+240,0);}
    if load64(vr+264) {syscall(11,load64(vr+264),1952,0,0,0,0);store64(vr+264,0);}
    if load64(vr+256) {syscall(11,load64(vr+256),4096,0,0,0,0);store64(vr+256,0);}
    if load64(vr+96) {ffi_close(load64(vr+96));store64(vr+96,0);}
    syscall(11,vr,280,0,0,0,0);
    return 1;
}
