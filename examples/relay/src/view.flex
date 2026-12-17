import "play.flex";
// Canvas device commands. All positions, effects and ordering originate in
// the game. Logical view is 1200 x 640, with ten millimetres per pixel.
global relay_buffer=0;
global relay_n=0;
global relay_online=0;
global relay_tm=0;
global relay_white=0xeafcff;
global relay_blue=0x5ae8ff;
global relay_gold=0xffc15a;
fn relay_s(a) {return as_sin(a*4194304);}
fn relay_c(a) {return relay_s(a+256);}
fn relay_color(id) {
    let i=(id-1)%8;
    if i==0 {return relay_blue;}if i==1 {return 0xff70bc;}
    if i==2 {return 0xa2ff68;}if i==3 {return 0xb69bff;}
    if i==4 {return 0xff775c;}if i==5 {return 0x43f8bf;}
    if i==6 {return 0x68a1ff;}return 0xffed94;
}
fn relay_draw(op,color,alpha,x,y,a,b,d,f) {
    if relay_n>=1024 || alpha<=0 {return 0;}
    let p=relay_buffer+relay_n*72;relay_n=relay_n+1;
    store64(p,op);store64(p+8,color);store64(p+16,alpha);store64(p+24,x);store64(p+32,y);
    store64(p+40,a);store64(p+48,b);store64(p+56,d);store64(p+64,f);return 1;
}
fn relay_line(x,y,u,v,w,c,a) {return relay_draw(1,c,a,x,y,u,v,w,0);}
fn relay_orb(x,y,r,c,a) {return relay_draw(2,c,a,x,y,r,0,0,0);}
fn relay_ring(x,y,r,w,c,a) {return relay_draw(3,c,a,x,y,r,w,0,0);}
fn relay_glow(x,y,r,c,a) {return relay_draw(4,c,a,x,y,r,0,0,0);}
fn relay_beacon(e) {
    let x=600+game_entity_x(e)/10;let y=320+game_entity_z(e)/10;
    let owner=game_entity_flags(e);let color=relay_gold;
    if owner {color=relay_color(owner);}
    let turn=relay_tm*2+game_entity_value(e)*87;
    let pulse=relay_s(turn*3)/4096;
    relay_glow(x,y,86+pulse,color,276);
    relay_ring(x,y,39,1,color,230);relay_ring(x,y,27,2,color,680);
    let i=0;
    while i<4 {
        let a=i*256+turn;
        let dx=relay_c(a);let dy=relay_s(a);
        relay_line(x+dx*31/32768,y+dy*31/32768,x+dx*38/32768,y+dy*38/32768,3,color,920);
        i=i+1;
    }
    if owner {
        relay_glow(x,y,54,color,1000);relay_orb(x,y,17,color,960);
        relay_line(x-8,y,x-2,y+6,3,0x07132b,1000);
        relay_line(x-2,y+6,x+9,y-7,3,0x07132b,1000);
    } else {
        relay_glow(x,y,35,color,700);
        relay_draw(5,color,1000,x-10,y,x,y-14,x+10,y);
        relay_draw(5,color,685,x-10,y,x,y+14,x+10,y);
        relay_line(x,y-11,x-7,y,2,relay_white,800);
    }
    return 0;
}
fn relay_pilot(e,x,y,yaw,local) {
    let id=game_entity_id(e);let color=relay_color(id);
    let angle=yaw*1024/360000;
    let vx=relay_s(angle);let vy= -relay_c(angle);
    let tx=x+vx*25/32768;let ty=y+vy*25/32768;
    let cx=x-vx*7/32768;let cy=y-vy*7/32768;
    let back=36+relay_s(relay_tm*28+id)/8192;
    let timer=game_entity_flags(e)&255;
    if timer>51 {back=93;}
    relay_glow(x,y,72,color,464);
    relay_line(cx,cy,x-vx*back/32768,y-vy*back/32768,5,color,490);
    relay_line(cx,cy,x-vx*back/42000,y-vy*back/42000,2,relay_white,870);
    let sign= -1;
    while sign<=1 {
        let ax=x-(vx*16+sign*vy*16)/32768;
        let ay=y-(vy*16-sign*vx*16)/32768;
        let a=940;if sign<0 {a=655;}
        relay_draw(5,color,a,tx,ty,ax,ay,cx,cy);
        relay_line(tx,ty,ax,ay,1,relay_white,840);
        sign=sign+2;
    }
    relay_line(tx,ty,cx,cy,2,relay_white,930);
    if local {
        relay_ring(x,y,31,1,color,525);
        if timer {relay_ring(x,y,22+timer/7,2,relay_white,340);}
    }
    relay_draw(6,color,1000,x,y-42,id,local,0,0);
    return 0;
}
fn relay_view(c,now) {
    if !relay_buffer {relay_buffer=alloc(1024*72);as_audio_init(22050);}
    relay_n=0;relay_online=0;relay_tm=now/16667;
    let i=0;
    while i<185 {
        let x=(i*173+i*i*31+57)%1200;let y=(i*37+i*i*3+13)%640;
        relay_orb(x,y,1+i%2,0xa6c9ff,228+relay_s(i*31+relay_tm*2)/204);
        i=i+1;
    }
    let fraction=as_clamp((now-relay_last)*20,0,1000000);
    i=1;
    while i<relay_count {
        let a=load64(relay_path+(i-1)*8);let b=load64(relay_path+i*8);
        let x=600+relay_x(a)/10;let y=320+relay_z(a)/10;
        let u=600+relay_x(b)/10;let v=320+relay_z(b)/10;
        relay_line(x,y,u,v,10,relay_blue,87);
        relay_line(x,y,u,v,2,relay_blue,788);
        let t=(relay_tm+i*11)%90;
        relay_orb(x+(u-x)*t/90,y+(v-y)*t/90,3,relay_white,896);
        i=i+1;
    }
    i=0;
    while i<game_client_count(c) {
        let e=game_client_entity(c,i);
        if game_entity_kind(e)==2 {relay_beacon(e);}
        i=i+1;
    }
    i=game_client_count(c);
    while i {
        i=i-1;let e=game_client_entity(c,i);
        if game_entity_kind(e)==1 {
            relay_online=relay_online+1;
            if i==0 {
                e=game_client_local(c);
                relay_pilot(e,600+game_entity_x(e)/10,320+game_entity_z(e)/10,game_entity_yaw(e),1);
            } else {
                relay_pilot(e,600+game_client_lerp(c,i,0,fraction)/10,320+game_client_lerp(c,i,2,fraction)/10,game_client_lerp(c,i,3,fraction),0);
            }
        }
    }
    return relay_n;
}
fn relay_commands() {return relay_buffer;}
fn relay_players() {return relay_online;}
fn relay_lights() {return relay_count;}
fn main() {return 0;}
