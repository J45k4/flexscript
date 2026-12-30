// Bots have independent destinations. A reverse search belongs to a goal
// cell, so teammates heading to the same objective share the result. The
// escort and single-player route fields in arena.flex remain untouched.
import "arena.flex";

global qbp_data=0;
global qbp_revision= -1;
global qbp_walls=0;
global qbp_count= -1;
global qbp_stamp=0;
global QBP_BYTES=10752; // 32 * 42 cells, eight bytes each

// A swept square against the same expanded obstacles as q_clear(x,z,350).
// After testing X and Z overlap, a separating axis normal to the segment
// catches diagonal corner clips without sampling or rounding a ray.
fn qbp_line(x,z,gx,gz,radius) {
    let left=en_min(x,gx)-radius;let right=en_max(x,gx)+radius;
    let back=en_min(z,gz)-radius;let front=en_max(z,gz)+radius;
    let dx=gx-x;let dz=gz-z;
    let p=q_walls;let end=p+40*q_wall_count;
    while p<end {
        if right>load64(p) && left<load64(p+8) && front>load64(p+16) && back<load64(p+24) {
            let a=load64(p)-radius;let b=load64(p+8)+radius;
            let c=load64(p+16)-radius;let d=load64(p+24)+radius;
            let side=dx*(c+d-2*z)-dz*(a+b-2*x);
            if render__abs(side)<render__abs(dx)*(d-c)+render__abs(dz)*(b-a) {return 0;}
        }
        p=p+40;
    }
    return 1;
}

// One walkability template, a BFS queue and up to five cached fields.
// Static cover only changes when the game switches between the two maps.
fn qbp_prepare() {
    if qbp_data && qbp_revision==q_grid_revision && qbp_walls==q_walls && qbp_count==q_wall_count {return 1;}
    if !qbp_data {
        let data=alloc(2*QBP_BYTES+5*(QBP_BYTES+16));
        h_assert(data>0,"bot route storage");qbp_data=data;
    }
    qbp_revision=q_grid_revision;qbp_walls=q_walls;qbp_count=q_wall_count;
    let i=0;
    while i<1344 {
        store64(qbp_data+i*8,q_clear(q_cx(i),q_cz(i),350)-1);i=i+1;
    }
    i=0;
    while i<5 {
        let entry=qbp_data+2*QBP_BYTES+i*(QBP_BYTES+16);
        store64(entry,-1);store64(entry+8,0);i=i+1;
    }
    return 1;
}

// A 260 mm courier can approach a wall more closely than a 350 mm player.
// In that gap use the courier clearance to find the nearest player-sized
// cell on the same side of the wall. The bot itself always uses 350 mm.
fn qbp_anchor(x,z,radius) {
    let cell=q_cell(x,z);
    if !load64(qbp_data+cell*8) && qbp_line(x,z,q_cx(cell),q_cz(cell),radius) {return cell;}
    let best= -1;let nearest=100000000;let row= -2;
    while row<=2 {
        let col= -2;
        while col<=2 {
            let k=cell+row*32+col;
            if k>=0 && k<1344 && !load64(qbp_data+k*8) {
                let dx=q_cx(k)-x;let dz=q_cz(k)-z;let dist=dx*dx+dz*dz;
                if dist<nearest && qbp_line(x,z,q_cx(k),q_cz(k),radius) {best=k;nearest=dist;}
            }
            col=col+1;
        }
        row=row+1;
    }
    return best;
}
fn qbp_route(i,goal) {
    qbp_stamp=qbp_stamp+1;
    let first=qbp_data+2*QBP_BYTES;let victim=first+(i-1)*(QBP_BYTES+16);
    let k=0;
    while k<5 {
        let entry=first+k*(QBP_BYTES+16);
        if load64(entry)==goal {store64(entry+8,qbp_stamp);return entry+16;}
        if load64(entry+8)<load64(victim+8) {victim=entry;}
        k=k+1;
    }
    store64(victim,goal);store64(victim+8,qbp_stamp);
    let field=victim+16;let queue=qbp_data+QBP_BYTES;
    en_copy(field,qbp_data,QBP_BYTES);
    // -1 solid, 0 unseen, otherwise one plus the next cell toward goal.
    store64(field+goal*8,goal+1);store64(queue,goal);
    let at=0;let count=1;
    while at<count {
        let cell=load64(queue+at*8);k=0;
        while k<4 {
            let next=q_neighbor(cell,k);
            if !load64(field+next*8) {
                store64(field+next*8,cell+1);store64(queue+count*8,next);count=count+1;
            }
            k=k+1;
        }
        at=at+1;
    }
    return field;
}
// A negative result means the bot can head straight to its exact goal.
// Skip intermediate cell centres while the swept path remains clear.
fn qb_waypoint(i,x,z,gx,gz) {
    let radius=350;
    if !q_clear(gx,gz,350) {
        radius=260;
        if !q_clear(gx,gz,260) {radius=0;}
        // A courier beside a wall may be farther from the nearest cell
        // centre than the pickup radius. Leave the grid once the approach
        // to within 350 mm is walkable, well inside the 700 mm stop range.
        let dx=gx-x;let dz=gz-z;let d=q_dist(dx,dz);
        if radius && d>350 {
            let tx=gx-dx*350/d;let tz=gz-dz*350/d;
            if q_clear(tx,tz,350) && qbp_line(x,z,tx,tz,350) {return -1;}
        }
        gx=render__limit(gx,-15650,15650);gz=render__limit(gz,-20650,20650);
    }else if qbp_line(x,z,gx,gz,350) {return -1;}
    qbp_prepare();
    let cell=qbp_anchor(x,z,350);let goal=qbp_anchor(gx,gz,radius);
    if cell<0 || goal<0 {return cell;}
    let field=qbp_route(render__limit(i,1,5),goal);
    let steps=0;
    while cell!=goal && steps<8 {
        let next=load64(field+cell*8)-1;
        if next<0 || !qbp_line(x,z,q_cx(next),q_cz(next),350) {return cell;}
        cell=next;steps=steps+1;
    }
    return cell;
}
