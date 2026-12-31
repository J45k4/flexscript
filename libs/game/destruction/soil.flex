import "ground.flex";

fn ds_write_soil(g,node,height,soil){
    game_short(node,height);
    // Conservative high-water marks per 8x8 block of permanent nodes.
    // A cut may lower an old peak, never invalidate this upper bound.
    if height>0 {
        let n=(node-load64(g+24))/4;let stride=load64(g)+1;
        let peak=load64(g+32)+8*((n%stride)/8+(load64(g)/8+1)*(n/(stride*8)));
        if height>load64(peak) {store64(peak,height);}
    }
    store8(node+2,game_max(load8(node+2),soil));
    store8(node+3,game_min(255,load8(node+3)+soil/4));
}
fn ds_displace(g,node,height,soil){
    // Compact at 2.4 m. A subsequent skid cannot raise a deeper crater
    // floor back to that limit.
    ds_write_soil(g,node,game_clamp(height,game_min(-2400,sa_s16(node)),680),soil);
}
fn destruction_set_height(g,i,j,height,soil){
    if !g || i<2 || j<2 || i>load64(g)-2 || j>load64(g)-2 || soil<0 || soil>255 {return 0;}
    ds_displace(g,ds_node(g,i,j),height,soil);ds_ground_change(g,i,j,i,j);return 1;
}

// A deterministic seed for each strike keeps environmental noise and
// unrelated effects independent from the evolving terrain.
fn destruction_crater(g,x,z,radius,depth,serial) {
    if !g || radius<400 || radius>6000 || depth<=0 || depth>30000 {return 0;}
    let cx=x-load64(g+8);let cz=z-load64(g+16);
    let extent=radius*3/2+300;
    let x0=game_max(2,(cx-extent)/200);let x1=game_min(load64(g)-2,(cx+extent)/200);
    let z0=game_max(2,(cz-extent)/200);let z1=game_min(load64(g)-2,(cz+extent)/200);
    if x0>=x1 || z0>=z1 {return 0;}
    ds_ground_change(g,x0,z0,x1,z1);
    let j=z0;
    while j<=z1 {
        let i=x0;let dz=j*200-cz;
        while i<=x1 {
            let dx=i*200-cx;
            let seed=(i*3301+j*7349+serial*19)*1103515245;
            let grit=(((seed^(seed>>13))>>7)&127)-64;
            let r=fixed3_root(dx*dx+dz*dz)*1000/radius;
            // Small irregularities affect the lip more than the centre.
            r=r+r*grit/2730;
            if r<1410 {
                let node=ds_node(g,i,j);
                let old=sa_s16(node);
                let bowl=game_max(0,1000-r*r/1000);
                let cut=depth*bowl/1000*(1110-r/4)/1000;
                let lip=game_max(0,355-game_abs(r-1055));
                let spoil=depth*lip*lip/425000*(512+grit)/512;
                // Repeated strikes deepen a hole with diminishing returns.
                // Displaced soil can fill an older crater where rims overlap.
                if old<0 {cut=cut*game_max(0,2*depth+old)/(2*depth);}
                if old>0 {spoil=spoil*game_max(0,depth-old*2)/depth;}
                let stain=game_clamp((1410-r)*255/445,0,255);
                ds_displace(g,node,old-cut+spoil,stain);
            }
            i=i+1;
        }
        j=j+1;
    }
    return 1;
}

// A sliding edge ploughs a trough. Its rounded footprint is swept from
// the actual strike along the tangential motion. The disturbed rim is
// highest at the far end, where the edge pushes soil ahead of itself.
fn destruction_gouge(g,x,z,radius,depth,dx,dz,serial){
    if !g || depth<=0 || depth>30000 || radius<300 || radius>6000 || game_abs(dx)>200000 || game_abs(dz)>200000 {return 0;}
    let a=x-load64(g+8);let b=z-load64(g+16);
    let extent=radius*3/2+220;
    let x0=game_max(2,(a+game_min(dx,0)-extent)/200);
    let x1=game_min(load64(g)-2,(a+game_max(dx,0)+extent)/200);
    let z0=game_max(2,(b+game_min(dz,0)-extent)/200);
    let z1=game_min(load64(g)-2,(b+game_max(dz,0)+extent)/200);
    if x0>=x1 || z0>=z1 {return 0;}
    let span=game_max(1,dx*dx+dz*dz);
    let j=z0;let changed=0;
    while j<=z1 {
        let i=x0;let v=j*200-b;
        while i<=x1 {
            let u=i*200-a;
            let along=game_clamp((u*dx+v*dz)*1000/span,0,1000);
            let q=u-dx*along/1000;let w=v-dz*along/1000;
            let seed=(i*3301+j*7349+serial*191)*1103515245;
            let grit=(((seed^(seed>>13))>>7)&127)-64;
            let r=fixed3_root(q*q+w*w)*1000/radius;
            r=r+r*grit/2100;
            if r<1440 {
                let node=ds_node(g,i,j);let old=sa_s16(node);
                let bowl=game_max(0,1000-r*r/1000);
                let lip=game_max(0,372-game_abs(r-1068));
                // Compaction reduces subsequent penetration. At the ends
                // of a skid the gouge tapers and the displaced bank grows.
                let cut=depth*bowl/1000*(1000-along/4)/1000;
                cut=cut*(1024-load8(node+3)*2)/1024;
                let bank=depth*lip*lip/510000*(870+along/3+grit*2)/1000;
                if old>0 {bank=bank*(680-old)/680;}
                let stain=game_clamp((1440-r)*255/450,0,255);
                ds_displace(g,node,old-cut+bank,stain);
                changed=1;
            }
            i=i+1;
        }
        j=j+1;
    }
    if changed {ds_ground_change(g,x0,z0,x1,z1);}
    return changed;
}


// A reusable radial excavation. Multiple charges can operate on one
// ground patch. Differences per tick preserve concurrent impacts.
// Each packed eight-byte entry stores X/Z node, signed delta in mm,
// arrival tick of the radial front, and the exposed soil fraction.
fn destruction_pit(radius,depth){
    if radius<400 || radius>16000 || depth<1 || depth>30000 {return 0;}
    let span=radius*14/1000+3;
    let pit=gr_zero(alloc(64+span*span*8),64);
    store64(pit,radius);store64(pit+8,depth);return pit;
}
fn destruction_pit_ticks(){return 20;}
fn destruction_excavate(pit,g,x,z){
    if !pit || !g {return 0;}
    let pitRadius=load64(pit);let pitDepth=load64(pit+8);
    let pitEnd=pit+64;store64(pit+16,0);
    let cx=x-load64(g+8);let cz=z-load64(g+16);let extent=pitRadius*14/10;
    let x0=game_max(2,(cx-extent)/200);let x1=game_min(load64(g)-2,(cx+extent)/200);
    let pitRow=game_max(2,(cz-extent)/200);let pitLast=game_min(load64(g)-2,(cz+extent)/200);
    if x0>=x1 || pitRow>=pitLast {return 0;}
    let j=pitRow;
    while j<=pitLast {
        let i=x0;let dz=j*200-cz;
        while i<=x1 {
            let dx=i*200-cx;
            let r=fixed3_root(dx*dx+dz*dz)*1000/pitRadius;
            if r<1370 {
                let key=(i*3301+j*7349)*1103515245;
                let grit=(((key^(key>>13))>>7)&127)-64;
                r=r+r*grit/4000;
                // Rounded floor, steep cut through the bank, thrown-up lip.
                let wall=game_clamp((r-535)*1000/480,0,1000);
                let bowl=1000-wall*wall*(3000-2*wall)/1000000;
                let depth=pitDepth*(1000-r*r/1780)/1000+grit;
                let lip=game_max(0,305-game_abs(r-1060));
                let spoil=lip*lip*(550+grit*2)/93025;
                let old=sa_s16(ds_node(g,i,j));
                let cut=game_max(0,old+depth)*bowl/1000;
                let delta=game_min(680-old,spoil-cut);
                game_short(pitEnd,i);game_short(pitEnd+2,j);
                game_short(pitEnd+4,delta);
                store8(pitEnd+6,game_min(10,r/113));
                store8(pitEnd+7,game_clamp((1370-r)*255/335,0,255));
                pitEnd=pitEnd+8;
            }
            i=i+1;
        }
        j=j+1;
    }
    if pitEnd==pit+64 {return 0;}
    ds_ground_change(g,x0,pitRow,x1,pitLast);
    store64(pit+16,g);store64(pit+24,pitEnd);store64(pit+32,pitRow);store64(pit+40,pitLast);
    store64(pit+48,load64(g+136));store64(pit+56,0);
    return destruction_excavate_step(pit,0);
}
// Apply the differences of a ten-tick ease-out. Repeating an elapsed
// tick is harmless. Resetting the ground cancels all pending cuts.
fn destruction_excavate_step(pit,elapsed){
    if !pit || elapsed<0 {return 0;}
    let g=load64(pit+16);
    if !g || load64(pit+48)!=load64(g+136) {return 0;}
    let start=load64(pit+56);let end=game_min(elapsed+1,destruction_pit_ticks());
    if start>=end {return 0;}
    let pitDepth=load64(pit+8);let p=pit+64;let stop=load64(pit+24);
    while p<stop {
        let delay=load8(p+6);
        let lo=game_clamp(start-delay,0,10);let hi=game_clamp(end-delay,0,10);
        if hi>lo {
            let node=ds_node(g,sa_s16(p),sa_s16(p+2));let delta=sa_s16(p+4);
            let before=delta*lo*(20-lo)/100;let after=delta*hi*(20-hi)/100;
            let soil=0;if !lo {soil=load8(p+7);}
            ds_write_soil(g,node,game_clamp(sa_s16(node)+after-before,-pitDepth-200,680),soil);
        }
        p=p+8;
    }
    store64(pit+56,end);ds_row_change(g,load64(pit+32),load64(pit+40));return 1;
}

// A successful debris impact emits an 80-byte event: contact xyz before
// deformation, tick, strength, radius, depth, furrow dx/dz, energy in J.
// The position can be used directly with the spatial audio mixer.
fn destruction_impact_bytes(){return 80;}
fn destruction_impact_energy(mark){return load64(mark+72);}
fn destruction_impact_strength(mark){return load64(mark+32);}
fn destruction_impact_radius(mark){return load64(mark+40);}
fn destruction_impact_depth(mark){return load64(mark+48);}
fn destruction_slide(radius,speed){return game_min(radius*6/5,speed*85/1000);}
fn destruction_impact(g,mark,tick,x,z,energy,bodyRadius,vx,vz,serial){
    if !g || !mark || energy<500 || energy>9000000000 || bodyRadius<0 ||
       game_abs(vx)>100000000 || game_abs(vz)>100000000 {return 0;}
    let surface=destruction_height(g,x,z);
    // Radius grows roughly with the fourth root of work. Broad plates
    // spread their energy farther, while a corner cuts more deeply.
    let scale=fixed3_root(fixed3_root(energy*1000000000));
    let width=game_min(bodyRadius/10,scale/6);
    let radius=game_clamp(scale*42/100+width,420,3400);
    let speed=game_max(1,fixed3_root(vx*vx+vz*vz));
    let slide=destruction_slide(radius,speed);
    let dx=vx*slide/speed;let dz=vz*slide/speed;
    let area=radius*radius+radius*slide/2;
    let depth=game_clamp(energy*12000/area,32,1340);
    if !destruction_gouge(g,x,z,radius,depth,dx,dz,serial) {return 0;}
    // Preserve the launch height, even after overlapping landings alter
    // the site. Sheets and clods fall back onto the new moving surface.
    game_vector(mark,x,surface,z);
    store64(mark+24,tick);store64(mark+32,game_clamp(scale*33/100,260,1800));
    store64(mark+40,radius);store64(mark+48,depth);
    store64(mark+56,dx);store64(mark+64,dz);store64(mark+72,energy);
    destruction_kick(g,x,z,2150+radius,game_min(4900,fixed3_root(energy*24)));
    return 1;
}
