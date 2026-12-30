import "ware.flex";

// Turned oak kitchen table with a darker apron just under the planks.
fn ki_table(e) {
    let g=ki_group(e,0,85,0,2120,0);
    ki_box(e,g,ki_walnut,0,754,0,1890,85,794,7);
    let plank=engine_rounded_box(e,2080,59,187,4,2);
    let figured=ki_map(e,6,512,1024,0xffeee0,495,50,0);
    let i=0;
    while i<5 {
        let grain=ki_oak;if i==4 || i==1 {grain=figured;}
        let n=ki_add(e,g,plank,grain,0,820,(i-2)*188);
        if i%2 {ki_rotate(e,n,0,180000,0);}
        let t=ki_hash(117,i)/62;
        ki_tint(e,n,0xfff4e4-t*0x010101);
        i=i+1;
    }
    let p=ki_profile();
    ki_pt(p,0,0);ki_pt(p,42,0);ki_pt(p,46,8);
    ki_pt(p,48,28);ki_pt(p,46,39);ki_pt(p,39,47);ki_pt(p,38,53);
    ki_pt(p,43,59);ki_pt(p,43,65);ki_pt(p,40,69);
    ki_pt(p,48,423);ki_pt(p,52,465);ki_pt(p,48,493);ki_pt(p,39,512);
    ki_pt(p,39,517);ki_pt(p,46,520);ki_pt(p,47,532);ki_pt(p,37,537);
    ki_pt(p,38,548);ki_pt(p,52,563);ki_pt(p,57,579);
    ki_pt(p,56,610);ki_pt(p,50,626);ki_pt(p,46,631);ki_pt(p,46,643);
    ki_pt(p,54,650);ki_pt(p,54,666);ki_pt(p,0,666);
    let leg=ki_turn(e,p,40);i=0;
    while i<4 {
        let x=(i%2*2-1)*886;let z=(i/2*2-1)*337;
        ki_add(e,g,leg,ki_oak,x,0,z);
        ki_box(e,g,ki_oak,x,724,z,120,128,120,4);i=i+1;
    }
    return g;
}

// The steam-bent hoop is a pair of cubic sweeps. Tilt the spindles
// together so they meet the top rail as the back leans away.
fn ki_chair(e,x,z,yaw) {
    let g=ki_group(e,0,x,0,z,yaw);
    let p=ki_profile();
    ki_pt(p,0,0);ki_pt(p,15,0);ki_pt(p,17,14);ki_pt(p,14,103);
    ki_pt(p,18,151);ki_pt(p,19,414);ki_pt(p,23,461);ki_pt(p,18,523);ki_pt(p,0,523);
    let leg=ki_turn(e,p,24);
    let i=0;
    while i<4 {
        let sx=2*(i%2)-1;let sz=2*(i/2)-1;
        ki_rotate(e,ki_add(e,g,leg,ki_walnut,sx*196,2,sz*196),-sz*7700,0,sx*7700);
        if i<2 {
            ki_rotate(e,ki_disc(e,g,ki_walnut,sx*174,156,0,13,354,2),90000,0,0);
            ki_rotate(e,ki_disc(e,g,ki_walnut,0,398,sx*143,13,292,2),0,0,90000);
        }
        i=i+1;
    }
    ki_rotate(e,ki_disc(e,g,ki_walnut,0,156,0,13,352,2),0,0,90000);
    ki_disc(e,g,ki_walnut,0,515,0,230,51,14);
    ki_disc(e,g,ki_oak,0,533,0,204,21,9);
    ki_ring(e,g,ki_walnut,0,541,0,208,8);
    let hoop=ki_group(e,g,0,525,107,0);ki_rotate(e,hoop,8600,0,0);
    i= -1;
    while i<=1 {
        ki_tube(e,hoop,ki_walnut,182*i,0,238*i,352,198*i,455,0,455,18,17,32);
        i=i+2;
    }
    i= -2;
    while i<=2 {
        let n=i*i;
        // The small outward fan follows the curved cap.
        ki_tube(e,hoop,ki_walnut,i*49,8,i*51,172,i*57,277,i*61,457-n*5,10,9,10);
        i=i+1;
    }
    return g;
}

// A flat face has straight grain running to the edge of the disc.
fn ki_board_face(e,g,x,y,z,r) {
    let count=80*3;let data=engine_buffer(count*32);if !data {ki_failed=1;return 0;}
    let i=0;
    while i<count {
        let a=(i/3+(i%3==2))*4500;let u=0;let v=0;
        if i%3 {u=fixed3_cos(a);v=fixed3_sin(a);}
        engine_vertex(data,i,r*u/1000000,r*v/1000000,0,0,0,1000,500+u/2010,500+v/3120);
        i=i+1;
    }
    ki_add(e,g,engine_mesh(e,data,count),ki_oak,x,y,z);
    engine_buffer_free(data,count*32);return 1;
}

// A paddle and a round chopping block propped against the backsplash.
fn ki_boards(e) {
    let g=ki_group(e,0,-977,908,117,8000);ki_rotate(e,g,-8400,8000,2000);
    ki_box(e,g,ki_walnut,0,149,0,217,310,31,15);
    ki_box(e,g,ki_walnut,0,347,0,62,133,30,14);
    ki_rotate(e,ki_ring(e,g,ki_walnut,0,426,0,21,12),90000,0,0);
    let a=ki_group(e,0,-835,906,200,0);ki_rotate(e,a,-13500,-5000,-17800);
    ki_rotate(e,ki_disc(e,a,ki_oak,-43,139,0,141,32,8),90000,0,0);
    ki_board_face(e,a,-43,139,17,134);
    ki_box(e,a,ki_oak,-43,319,0,59,122,31,15);
    ki_rotate(e,ki_ring(e,a,ki_oak,-43,390,0,19,11),90000,0,0);
    return 1;
}

// A slip-glazed utensil jar and a fan of olivewood tools.
fn ki_utensils(e) {
    let g=ki_group(e,0,1084,905,223,-6000);
    let p=ki_profile();
    ki_pt(p,0,0);ki_pt(p,66,0);ki_pt(p,77,9);ki_pt(p,82,40);ki_pt(p,81,172);
    ki_pt(p,83,183);ki_pt(p,81,188);ki_pt(p,73,188);ki_pt(p,71,169);ki_pt(p,69,41);ki_pt(p,0,20);
    ki_add(e,g,ki_turn(e,p,48),ki_cream,0,0,0);
    ki_ring(e,g,ki_glaze,0,172,0,81,3);ki_ring(e,g,ki_glaze,0,162,0,81,2);
    let i= -2;
    while i<=2 {
        let tool=ki_group(e,g,i*16,160,20-i*i*11,0);
        ki_rotate(e,tool,ki_hash(i,73)*32-14000,ki_hash(i,64)*120-43000,-13400*i);
        let len=279+ki_hash(382,i)/11;
        let mat=ki_oak;if i==1 || i== -2 {mat=ki_walnut;}
        ki_disc(e,tool,mat,0,len/2-127,0,8,len,2);
        if i {
            let q=ki_profile();ki_pt(q,0,0);ki_pt(q,9,0);ki_pt(q,14,17);
            ki_pt(q,25,39);ki_pt(q,28,58);ki_pt(q,26,70);ki_pt(q,20,78);
            ki_pt(q,12,84);ki_pt(q,0,86);
            ki_add(e,tool,ki_turn(e,q,20),mat,0,len-151,0);
        }else {ki_box(e,tool,mat,0,len-104,0,65,99,10,4);}
        i=i+1;
    }
    return 1;
}
