// Bot teammates and opponents use the same held controls and key presses as a
// network player. Movement, ammunition, hits and objectives stay in versus.
import "navigation.flex";

fn qb_name(i) {
    if !i {return "Pelaaja";}
    if i==1 {return "Kajo [BOT]";}if i==2 {return "Halla [BOT]";}
    if i==3 {return "Pyry [BOT]";}if i==4 {return "Valo [BOT]";}
    return "Routa [BOT]";
}
// The final 112 bytes of a seat are local bot memory. Next decision,
// target, first permitted shot, burst length, navigation goal (x,z,r),
// last sighting (x,z,expiry), previous position (x,z) and blocked steps.
fn qb_reset(i,p) {
    let b=p+400;gui__zero(b,112);store64(b,q_time+13*i);store64(b+8,-1);
    store64(b+80,load64(p+40));store64(b+88,load64(p+56));store64(p+288,0);
    return 1;
}
fn qb_enemy(i,p) {
    let x=load64(p+40);let y=load64(p+48);let z=load64(p+56);
    let yaw=load64(p+64);let fx=fixed3_sin(yaw);let fz= -fixed3_cos(yaw);
    let best=65000;let who= -1;let j=0;
    while j<6 {
        if i!=j && qn_present(j) && !qn_respawn(j) && (!qn_teams() || qn_team(j)!=qn_team(i)) {
            let t=qn_slot(j);let dx=load64(t+40)-x;let dz=load64(t+56)-z;
            let d=en_max(1,q_dist(dx,dz));let cost=d;
            if j==load64(p+408) {cost=cost*2/3;}
            // A nearby footstep, shot or hit also attracts attention from behind.
            if cost<best && (dx*fx+dz*fz>0 || d<5200 || load64(t+120) || load64(p+152)) {
                let dy=load64(t+48)-y;
                if q_cover(x,y,z,dx*1000000/d,dy*1000000/d,dz*1000000/d,d)>=d {
                    who=j;best=cost;
                }
            }
        }
        j=j+1;
    }
    return who;
}
fn qb_goal(b,x,z,radius) {return en_vec(b+32,x,z,radius);}
fn qb_mission(i,b) {
    let team=qn_team(i);let rank=i/2;if qn_coop {rank=i%3;}
    if qn_game==1 {
        // Split the defence. Attackers move together and alternate sites.
        let site=1+qn_generation%2;
        if team {site=1+(rank==2 || (!rank && qn_generation%2));}
        if qn_planted {site=qn_bomb_site;}
        let x=qn_site_x(site);let z=qn_site_z(site);
        if team==qn_planted {return qb_goal(b,x,z,700);}
        return qb_goal(b,x+(rank-1)*1100,z+1500-3000*team,800);
    }
    if qn_game==2 {
        // Carriers go all the way to safety. If a carrier falls, the next
        // rescuer can take over at the courier's actual position.
        let h=rank==2;let k=0;
        while k<2 {
            if load64(qn_hostages+k*24+16)==i {
                return qb_goal(b,qn_site_x(0)+(rank-1)*450,qn_site_z(0),450);
            }
            k=k+1;
        }
        if team {
            if load64(qn_hostages+h*24+16)!= -1 {h=1-h;}
            if load64(qn_hostages+h*24+16)== -1 {return qb_goal(b,qn_hx(h),qn_hz(h),700);}
            return qb_goal(b,qn_site_x(0),qn_site_z(0)+3100,1300);
        }
        if qn_saved(h) {h=1-h;}
        return qb_goal(b,qn_hx(h),qn_hz(h)-1350,900);
    }
    // Search the last visible location before resuming the patrol.
    if q_time<load64(b+72) {return qb_goal(b,load64(b+56),load64(b+64),600);}
    if qn_game==3 {
        // Clear the opponent's starting box from a flank. Swap sides
        // between rounds, then search back across the arena if necessary.
        let sweep=q_time/5600;
        let x=2350*(1-2*((sweep+qn_generation)%2));
        if rank==1 {x= -6250;}if rank==2 {x=6250;}
        return qb_goal(b,x,8950*(2*team-1)*(1-2*(sweep%2)),500);
    }
    let lane=(i+q_time/4200)%5;
    if lane==0 {return qb_goal(b,qn_site_x(1),qn_site_z(1),750);}
    if lane==1 {return qb_goal(b,0,-12500,800);}
    if lane==2 {return qb_goal(b,qn_site_x(2),qn_site_z(2),750);}
    if lane==3 {return qb_goal(b,0,14500,850);}
    return qb_goal(b,0,1500,800);
}
fn qb_walk(i,p,b,enemy) {
    let x=load64(p+40);let z=load64(p+56);
    let gx=load64(b+32);let gz=load64(b+40);
    let distance=q_dist(gx-x,gz-z);
    let stuck=0;
    if (load64(p+288)&15) && q_dist(x-load64(b+80),z-load64(b+88))<85 {
        stuck=load64(b+96)+1;
    }
    en_vec(b+80,x,z,stuck);
    let side=1+((i+q_time/(1050-240*qn_level))%2);
    if enemy>=0 && (!qn_game || qn_game==3 || distance<3000) {
        // Strafe while acquiring the target. Brace briefly for long shots.
        if qn_level && q_time>=load64(b+16) && distance>8500 && q_time%650<215 {return 0;}
        if !qn_level && q_time%1600<850 {return 0;}
        return side;
    }
    if distance<=load64(b+48) {
        if enemy<0 {store64(p+64,fixed3_atan2_mdeg(-x,z));}
        return 0;
    }
    let cell=qb_waypoint(i,x,z,gx,gz);
    if cell>=0 {gx=q_cx(cell);gz=q_cz(cell);}
    let direction=fixed3_atan2_mdeg(gx-x,z-gz);
    if enemy<0 {store64(p+64,direction);store64(p+72,-2300);}
    if stuck>=2 && stuck%5<4 {return side;}
    let angle=direction-load64(p+64);
    let f=fixed3_cos(angle);let s=fixed3_sin(angle);
    return (s< -382683)+2*(s>382683)+4*(f< -382683)+8*(f>382683);
}
fn qb_track(p,b,enemy) {
    let t=qn_slot(enemy);let x=load64(t+40);let z=load64(t+56);
    let dx=x-load64(p+40);let dz=z-load64(p+56);
    let d=en_max(1,q_dist(dx,dz));let dy=load64(t+48)-load64(p+48);
    en_vec(b+56,x,z,q_time+2300);
    if enemy!=load64(b+8) {
        let reaction=950+q_rand(250);
        if qn_level==1 {reaction=510+q_rand(170);}
        if qn_level==2 {reaction=185+q_rand(90);}
        store64(b+16,q_time+reaction);store64(b+24,0);
    }
    let error=3200;let head=0;
    if qn_level==1 {error=1450;head=6;}
    if qn_level==2 {error=400;head=23;}
    // Aim at the visible part of an opponent behind low cover.
    if q_rand(100)>=head && q_cover(load64(p+40),load64(p+48),load64(p+56),
        dx*1000000/d,(dy-390)*1000000/d,dz*1000000/d,d)>=d {dy=dy-390;}
    store64(p+64,fixed3_atan2_mdeg(dx,-dz)+q_rand(2*error+1)-error);
    store64(p+72,render__limit(fixed3_atan2_mdeg(dy,d)+q_rand(2*error+1)-error,-83000,83000));
    return 1;
}
fn qb_control(i,p) {
    let b=p+400;
    if q_time>=load64(b) {
        store64(b,q_time+124-31*qn_level);
        let enemy=qb_enemy(i,p);
        if enemy>=0 {qb_track(p,b,enemy);}
        store64(b+8,enemy);
        qb_mission(i,b);
        let buttons=128;
        if !qn_use(i) {buttons=qb_walk(i,p,b,enemy);}
        if enemy>=0 && qn_level {buttons=buttons|64;}
        store64(p+288,buttons);
    }
    let mag=p+240+16*load64(p+88);let enemy=load64(b+8);
    if load64(p+104) {return 0;}
    if !load64(mag) || (enemy<0 && load64(mag)<9 && load64(mag+8)) {
        if load64(mag+8) {store64(p+296,2);}
        else {
            let next=1-load64(p+88);let spare=p+240+16*next;
            if load64(spare) || load64(spare+8) {store64(p+304,next);}
        }
        return 1;
    }
    if enemy<0 || qn_respawn(enemy) || q_time<load64(b+16) || load64(p+112) {return 0;}
    // Fire individual presses, leaving the shared weapon cooldown intact.
    store64(p+296,4);
    let burst=load64(b+24)+1;
    if burst>=2+qn_level {
        store64(b+16,q_time+760-240*qn_level+q_rand(90));burst=0;
    }
    store64(b+24,burst);return 1;
}
