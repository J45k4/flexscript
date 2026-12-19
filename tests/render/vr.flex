import "../../libs/render.flex";
import "../../scripts/lib/build.flex";

global vr_checks=0;
fn vcheck(ok,msg) {h_assert(ok,msg);vr_checks=vr_checks+1;return 0;}
fn v_abs(x) {if x<0 {return -x;}return x;}

fn check_f32_decode() {
    let buf=alloc(16);
    gui__put32(buf,render_f32(15,10));
    vcheck(render_load_f32(buf,1000)==1500,"Decode +1.5m to 1500mm");
    gui__put32(buf,render_f32(-275,100));
    vcheck(render_load_f32(buf,1000)== -2750,"Decode -2.75m to -2750mm");
    gui__put32(buf,0);
    vcheck(render_load_f32(buf,1000)==0,"Decode 0.0f");
    gui__put32(buf,0x7fc00000);
    vcheck(render_load_f32(buf,1000)==0,"NaN decodes safely to 0");
    gui__put32(buf,render_f32(707107,1000000));
    vcheck(v_abs(render_load_f32(buf,1000000)-707107)<=2,"Decode unit float to millionths");
    syscall(11,buf,16,0,0,0,0);
}
fn check_trig_and_quat() {
    vcheck(render_tan_millionths(0)==0,"tan(0) == 0");
    vcheck(v_abs(render_tan_millionths(785398)-1000000)<=25,"tan(45 deg) ~= 1.0");
    vcheck(v_abs(render_tan_millionths(-523599)+577350)<=30,"tan(-30 deg) ~= -0.57735");
    vcheck(v_abs(render_tan_millionths(1047198)-1732051)<=50,"tan(60 deg) ~= 1.73205");

    let b=alloc(72);
    // Identity quaternion (0, 0, 0, 1) -> forward -Z, right +X, up +Y.
    vcheck(render_quat_basis(b,0,0,0,1000000),"Identity quaternion basis");
    vcheck(load64(b+16)== -1000000 && load64(b+24)==1000000 && load64(b+56)==1000000,
        "Identity quaternion yields (-Z forward, +X right, +Y up)");
    // +90 deg yaw CCW around +Y: (0, sin(45), 0, cos(45)) -> forward -X, right -Z.
    vcheck(render_quat_basis(b,0,707107,0,707107),"+90 deg yaw quaternion basis");
    vcheck(v_abs(load64(b)+1000000)<=2 && v_abs(load64(b+40)+1000000)<=2 && load64(b+56)==1000000,
        "+90 deg yaw quaternion faces -X with right -Z");
    vcheck(!render_quat_basis(b,0,0,0,0),"Zero quaternion rejected");
    syscall(11,b,72,0,0,0,0);
}
fn check_frustum_and_stereo() {
    let m1=alloc(64);let m2=alloc(64);
    let eye=alloc(24);let tgt=alloc(24);let up=alloc(24);
    let basis=alloc(72);let eye_lr=alloc(24);
    store64(eye,0);store64(eye+8,0);store64(eye+16,5000);
    store64(tgt,0);store64(tgt+8,0);store64(tgt+16,0);
    store64(up,0);store64(up+8,1000000);store64(up+16,0);
    vcheck(render_camera(m1,eye,tgt,up,800,600,1000000,100,10000),"Reference perspective camera");
    vcheck(render_camera_basis(basis,basis+24,basis+48,eye,tgt,up),"Basis extraction");
    let tw=1000000*800/600;
    vcheck(render_frustum_into(m2,eye,basis,-tw,tw,-1000000,1000000,100,10000),
        "Symmetric frustum succeeds");
    let i=0;
    while i<16 {
        vcheck(gui__u32(m1+i*4)==gui__u32(m2+i*4),"Symmetric frustum matches render_camera bit-for-bit");
        i=i+1;
    }
    vcheck(!render_frustum_into(m2,eye,basis,500000,500000,-1000000,1000000,100,10000),
        "Degenerate horizontal frustum rejected");
    vcheck(render_frustum_into(m2,eye,basis,0,1000000,-1000000,1000000,100,10000),
        "Asymmetric off-axis frustum succeeds");
    // Column 2 (indices 8..11) + Column 3 carries asymmetry ax = (1 + 0)/1 = 1.0 -> -f*ax in row 0.
    vcheck(gui__u32(m2)==render_f32(2,1) && gui__u32(m2+32)==render_f32(1,1),
        "Asymmetric frustum encodes off-axis horizontal shift");

    // Stereo eyes: verify IPD spacing and opposite horizontal shifts.
    let ml=alloc(64);let mr=alloc(64);let el=alloc(24);let er=alloc(24);
    vcheck(render_stereo_eye(ml,el,eye,basis,0,64,5000,640,720,1732051,55,180000),
        "Left stereo eye matrix");
    vcheck(render_stereo_eye(mr,er,eye,basis,1,64,5000,640,720,1732051,55,180000),
        "Right stereo eye matrix");
    vcheck(load64(er)-load64(el)==64,"Stereo eye separation equals 64mm IPD");
    vcheck(render_load_f32(ml+32,1000)!=render_load_f32(mr+32,1000),
        "Left and right eyes have opposite convergence shift");
    syscall(11,m1,64,0,0,0,0);syscall(11,m2,64,0,0,0,0);
    syscall(11,eye,24,0,0,0,0);syscall(11,tgt,24,0,0,0,0);syscall(11,up,24,0,0,0,0);
    syscall(11,basis,72,0,0,0,0);syscall(11,eye_lr,24,0,0,0,0);
    syscall(11,ml,64,0,0,0,0);syscall(11,mr,64,0,0,0,0);
    syscall(11,el,24,0,0,0,0);syscall(11,er,24,0,0,0,0);
}
fn check_decode_xr_view() {
    let xv=gui__zero(alloc(64),64);
    gui__put32(xv,7);
    // +90 deg yaw orientation: (0, 0.707107, 0, 0.707107)
    gui__put32(xv+20,render_f32(707107,1000000));
    gui__put32(xv+28,render_f32(707107,1000000));
    // position = (1.25m, 1.6m, -0.5m)
    gui__put32(xv+32,render_f32(125,100));
    gui__put32(xv+36,render_f32(16,10));
    gui__put32(xv+40,render_f32(-5,10));
    // fov = (-45deg, +30deg, +45deg, -30deg) in radians
    gui__put32(xv+44,render_f32(-785398,1000000));
    gui__put32(xv+48,render_f32(523599,1000000));
    gui__put32(xv+52,render_f32(785398,1000000));
    gui__put32(xv+56,render_f32(-523599,1000000));

    let pos=alloc(24);let basis=alloc(72);let tans=alloc(32);
    vcheck(render_vr_decode_view(xv,pos,basis,tans),"Decode raw XrView struct");
    vcheck(load64(pos)==1250 && load64(pos+8)==1600 && load64(pos+16)== -500,
        "Decoded XrView position matches mm");
    vcheck(v_abs(load64(basis)+1000000)<=2 && v_abs(load64(basis+40)+1000000)<=2,
        "Decoded XrView quaternion matches +90 deg yaw basis");
    vcheck(v_abs(load64(tans)+1000000)<=20 && v_abs(load64(tans+8)-577350)<=30 &&
           v_abs(load64(tans+16)+577350)<=30 && v_abs(load64(tans+24)-1000000)<=20,
        "Decoded XrView FOV angles match tangents");
    syscall(11,xv,64,0,0,0,0);syscall(11,pos,24,0,0,0,0);
    syscall(11,basis,72,0,0,0,0);syscall(11,tans,32,0,0,0,0);
}
fn set_raw_joint(xr_locs,idx,x_mm,y_mm,z_mm,rad_mm,tracked_ori) {
    let p=xr_locs+idx*40;
    let flg=2;
    if tracked_ori {flg=3;}
    store64(p,flg);
    // Identity quaternion (0, 0, 0, 1)
    gui__put32(p+8,0);gui__put32(p+12,0);gui__put32(p+16,0);gui__put32(p+20,1065353216);
    gui__put32(p+24,render_f32(x_mm,1000));
    gui__put32(p+28,render_f32(y_mm,1000));
    gui__put32(p+32,render_f32(z_mm,1000));
    gui__put32(p+36,render_f32(rad_mm,1000));
}
fn check_hand_tracking() {
    let raw=gui__zero(alloc(VR_HAND_JOINTS*40),VR_HAND_JOINTS*40);
    let joints=alloc(VR_HAND_JOINTS*32);
    let ppos=alloc(24);let pbasis=alloc(72);let gest=alloc(24);
    // Open palm at (-200mm, 1400mm, -400mm) with all 26 joints valid.
    let i=0;
    while i<VR_HAND_JOINTS {
        set_raw_joint(raw,i,-200+(i%5)*14,1400+(i/5)*15,-400,10,1);
        i=i+1;
    }
    set_raw_joint(raw,VR_JOINT_PALM,-200,1400,-400,18,1);
    set_raw_joint(raw,VR_JOINT_WRIST,-200,1320,-350,22,0);
    set_raw_joint(raw,VR_JOINT_THUMB_TIP,-270,1430,-420,9,0);
    set_raw_joint(raw,VR_JOINT_INDEX_TIP,-230,1505,-420,8,0);
    set_raw_joint(raw,VR_JOINT_MIDDLE_TIP,-205,1515,-415,8,0);
    set_raw_joint(raw,VR_JOINT_RING_TIP,-180,1508,-410,8,0);
    set_raw_joint(raw,VR_JOINT_LITTLE_TIP,-155,1495,-405,7,0);
    vcheck(render_vr_decode_hand_joints(raw,VR_HAND_JOINTS,joints,ppos,pbasis)==26,
        "Decode all 26 OpenXR hand joints");
    vcheck(load64(ppos)== -200 && load64(ppos+8)==1400 && load64(ppos+16)== -400,
        "Palm position decoded in mm");
    vcheck(load64(pbasis+16)== -1000000 && load64(pbasis+56)==1000000,
        "Palm orientation quaternion decoded to basis");
    vcheck(render_vr_analyze_hand(joints,gest),
        "Analyze open hand pose");
    vcheck((load64(gest)&VR_GESTURE_OPEN)!=0 && load64(gest+8)==0 && load64(gest+16)<250,
        "Open palm sets VR_GESTURE_OPEN with zero pinch");

    // Index pinch: thumb tip and index tip within 10mm.
    set_raw_joint(raw,VR_JOINT_THUMB_TIP,-225,1495,-420,9,0);
    set_raw_joint(raw,VR_JOINT_INDEX_TIP,-220,1502,-420,8,0);
    render_vr_decode_hand_joints(raw,VR_HAND_JOINTS,joints,ppos,pbasis);
    render_vr_analyze_hand(joints,gest);
    vcheck((load64(gest)&VR_GESTURE_PINCH_INDEX)!=0 && load64(gest+8)==1000,
        "Thumb-index pinch sets VR_GESTURE_PINCH_INDEX and max strength");

    // Closed fist: fingertips curled near palm (~35-45mm).
    set_raw_joint(raw,VR_JOINT_THUMB_TIP,-245,1410,-430,9,0);
    set_raw_joint(raw,VR_JOINT_INDEX_TIP,-215,1430,-420,8,0);
    set_raw_joint(raw,VR_JOINT_MIDDLE_TIP,-200,1435,-415,8,0);
    set_raw_joint(raw,VR_JOINT_RING_TIP,-185,1432,-410,8,0);
    set_raw_joint(raw,VR_JOINT_LITTLE_TIP,-170,1425,-405,7,0);
    render_vr_decode_hand_joints(raw,VR_HAND_JOINTS,joints,ppos,pbasis);
    render_vr_analyze_hand(joints,gest);
    vcheck((load64(gest)&VR_GESTURE_GRAB)!=0 && load64(gest+16)==1000,
        "Curled fist sets VR_GESTURE_GRAB and max grab strength");

    // Untracked joint (locationFlags = 0) yields radius_mm == 0.
    store64(raw+VR_JOINT_LITTLE_TIP*40,0);
    vcheck(render_vr_decode_hand_joints(raw,VR_HAND_JOINTS,joints,ppos,pbasis)==25,
        "Untracked joint excluded from valid joint count");
    vcheck(load64(joints+VR_JOINT_LITTLE_TIP*32+24)==0,
        "Untracked joint leaves radius_mm == 0");

    syscall(11,raw,VR_HAND_JOINTS*40,0,0,0,0);syscall(11,joints,VR_HAND_JOINTS*32,0,0,0,0);
    syscall(11,ppos,24,0,0,0,0);syscall(11,pbasis,72,0,0,0,0);syscall(11,gest,24,0,0,0,0);
}
fn check_gpu_sbs() {
    let probe=render_vr_openxr_available();
    vcheck(probe==0 || probe==1,"OpenXR availability probe returns boolean");
    let dev=render_open_headless(256,128,1);
    vcheck(dev,"Open headless EGL device for VR stereo check");

    // Verify VR_AUTO succeeds (falls back cleanly to VR_SBS when no headset active).
    let vr_auto=render_vr_open(dev,VR_AUTO,"FlexVRTest",128,128);
    vcheck(vr_auto,"VR_AUTO initializes active VR session");
    vcheck(render_vr_backend(vr_auto)==VR_SBS || render_vr_backend(vr_auto)==VR_OPENXR,
        "VR_AUTO selects OpenXR or SBS fallback");
    render_vr_close(vr_auto);

    // Explicitly render a near bright box in VR_SBS and verify left/right parallax.
    let vr=render_vr_open(dev,VR_SBS,"FlexVRSBS",128,128);
    vcheck(vr && render_vr_backend(vr)==VR_SBS,"Explicit VR_SBS session opens");
    let jbuf=alloc(VR_HAND_JOINTS*32);let gbuf=alloc(32);let hpos=alloc(24);let hbas=alloc(72);
    vcheck(render_vr_hand_tracking_supported(vr)==0 && render_vr_hand_joints(vr,0,jbuf)==0 &&
           render_vr_hand_gesture(vr,0,gbuf)==0 && render_vr_hand_pose(vr,0,hpos,hbas)==0,
        "VR_SBS reports hand tracking and poses inactive without OpenXR");
    syscall(11,jbuf,VR_HAND_JOINTS*32,0,0,0,0);syscall(11,gbuf,32,0,0,0,0);
    syscall(11,hpos,24,0,0,0,0);syscall(11,hbas,72,0,0,0,0);
    let vs="#version 330 core\nlayout(location=0) in vec3 p;\nlayout(location=1) in vec4 c;\nuniform mat4 uMVP;\nout vec4 vC;\nvoid main(){gl_Position=uMVP*vec4(p,1.0);vC=c;}\n";
    let fs="#version 330 core\nin vec4 vC;\nout vec4 o;\nvoid main(){o=vC;}\n";
    let mat=render_material(dev,vs,fs);
    let mesh=render_colored_mesh(dev);
    vcheck(mat && mesh,"Compile stereo test shader and colored mesh");

    // Quad vertices facing +Z at z = -2.2m (closer than convergence 5m -> horizontal disparity).
    let verts=alloc(6*16);
    render_float(verts+0,-200,1000);render_float(verts+4,-200,1000);render_float(verts+8,-2200,1000);gui__put32(verts+12,0xff3060ff);
    render_float(verts+16,200,1000);render_float(verts+20,-200,1000);render_float(verts+24,-2200,1000);gui__put32(verts+28,0xff3060ff);
    render_float(verts+32,200,1000);render_float(verts+36,200,1000);render_float(verts+40,-2200,1000);gui__put32(verts+44,0xff3060ff);
    render_float(verts+48,-200,1000);render_float(verts+52,-200,1000);render_float(verts+56,-2200,1000);gui__put32(verts+60,0xff3060ff);
    render_float(verts+64,200,1000);render_float(verts+68,200,1000);render_float(verts+72,-2200,1000);gui__put32(verts+76,0xff3060ff);
    render_float(verts+80,-200,1000);render_float(verts+84,200,1000);render_float(verts+88,-2200,1000);gui__put32(verts+92,0xff3060ff);
    vcheck(render_mesh_upload(mesh,verts,6,0x88e0),"Upload stereo test quad");

    vcheck(render_vr_begin_frame(vr) && render_vr_should_render(vr),"Begin VR frame");
    let mvp=alloc(64);let eye_pos=alloc(24);let basis=alloc(72);let org=gui__zero(alloc(24),24);
    let e=0;
    while e<2 {
        gui__zero(basis,72);
        vcheck(render_vr_eye_begin(vr,e),"Begin VR eye");
        render_clear_color(dev,10,12,18,255);
        vcheck(render_vr_eye_camera(vr,e,mvp,eye_pos,basis,org,0,1732051,55,100000),
            "Compute stereo eye camera");
        render_material_state(mat,0,0);
        vcheck(render_matrix(mat,0,"uMVP",mvp) && render_mesh_draw(mesh,mat,0,0,6),
            "Draw quad into stereo eye target");
        vcheck(render_vr_eye_end(vr,e),"End VR eye");
        e=e+1;
    }
    render_begin(dev,0,256,128);
    vcheck(render_vr_end_frame(vr,256,128) && render_finish(dev,0),"Submit SBS frame");

    let px=alloc(256*128*3);
    vcheck(render_read_rgb8(dev,0,0,256,128,px,256*128*3),"Read back SBS framebuffer");
    let lc=0;let ls=0;let rc=0;let rs=0;
    let y=0;
    while y<128 {
        let x=0;
        while x<128 {
            let p0=px+(y*256+x)*3;
            if load8(p0)>200 {lc=lc+x;ls=ls+1;}
            let p1=px+(y*256+128+x)*3;
            if load8(p1)>200 {rc=rc+x;rs=rs+1;}
            x=x+1;
        }
        y=y+1;
    }
    vcheck(ls>100 && rs>100,"Both SBS eyes rendered visible quad pixels");
    vcheck((lc/ls)>(rc/rs),"Near quad exhibits correct horizontal stereo parallax");
    vcheck(!render_gl(dev,"glGetError",0,0,0,0,0,0),"Zero GL errors across VR SBS pass");

    syscall(11,px,256*128*3,0,0,0,0);syscall(11,verts,6*16,0,0,0,0);
    syscall(11,mvp,64,0,0,0,0);syscall(11,eye_pos,24,0,0,0,0);
    syscall(11,basis,72,0,0,0,0);syscall(11,org,24,0,0,0,0);
    render_vr_close(vr);render_mesh_close(mesh);render_material_close(mat);render_close(dev);gui_quit();
}

fn main(argc,argv) {
    check_f32_decode();
    check_trig_and_quat();
    check_frustum_and_stereo();
    check_decode_xr_view();
    check_hand_tracking();
    let gpu=0;let i=1;
    while i<argc {if h_equal(load64(argv+i*8),"--gpu") {gpu=1;}i=i+1;}
    if gpu {check_gpu_sbs();}
    h_print(1,h_cat(h_int(vr_checks)," VR renderer checks passed\n"));
    return 0;
}
