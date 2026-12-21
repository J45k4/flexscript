import "../../libs/fx.flex";
// A small traveller in a wind-blown mantle. Ring radii and heights in mm.
fn mantle_point(buf,i,angle,r,y,kind) {
    let ripple=fixed3_sin(angle*9)*r/9000000;
    let x=fixed3_cos(angle)*(r+ripple)/1000000;
    let z=fixed3_sin(angle)*(r+ripple)/1400000;
    return render_packed_vertex(buf,i,x,y,3110+z,0,0,0,angle/360,y,kind);
}
fn mantle_band(buf,i,r0,r1,y0,y1,kind) {
    let a=0;
    while a<360000 {
        let b=a+5000;
        i=mantle_point(buf,i,a,r0,y0,kind);i=mantle_point(buf,i,b,r0,y0,kind);i=mantle_point(buf,i,b,r1,y1,kind);
        i=mantle_point(buf,i,a,r0,y0,kind);i=mantle_point(buf,i,b,r1,y1,kind);i=mantle_point(buf,i,a,r1,y1,kind);
        a=b;
    }
    return i;
}
fn ruins(mesh) {
    let buf=alloc(12000*36);let i=0;
    let row=0;
    while row<15 {
        let j=0;while j<5 {
            let id=row*5+j;
            let x=(j-2)*410;
            let z=2100+row*357;
            let y=20+id*173%37;
            if j==0 || j==4 {y=y-95+id*137%165;}
            i=render_packed_box(buf,i,x,y-135,z,402,360,346,0);
            j=j+1;
        }
        row=row+1;
    }
    let side=-1;
    while side<=1 {
        let j=0;while j<12 {
            let x=side*(4250+(j*179)%1160);
            let z=2100-j*580;
            let h=850+((j+side+2)*791)%2550;
            i=render_packed_box(buf,i,x,h/2-300,z,470,h+600,500,1);
            i=render_packed_box(buf,i,x-side*236,h-740,z,6,1040,24,2);
            j=j+1;
        }
        side=side+2;
    }
    i=render_packed_box(buf,i,-58,211,3100,60,270,95,3);
    i=render_packed_box(buf,i,58,211,3100,60,270,95,3);
    i=mantle_band(buf,i,225,129,257,660,4);
    i=mantle_band(buf,i,129,155,660,826,4);
    i=mantle_band(buf,i,155,82,826,872,4);
    i=mantle_band(buf,i,78,92,851,965,3);
    i=mantle_band(buf,i,92,58,965,1016,3);
    i=mantle_band(buf,i,58,0,1016,1034,3);
    i=mantle_band(buf,i,147,146,810,823,2);
    let ok=render_mesh_upload(mesh,buf,i,0x88e4);syscall(11,buf,12000*36,0,0,0,0);
    if !ok {return 0;}return i;
}
