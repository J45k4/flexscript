import "../../libs/gui/draw.flex";
import "../../libs/math/fixed3.flex";
import "../../libs/fx/particles.flex";

global win=0;
global pixels=0;
global font=0;
global bold=0;
global digits=0;
global asset=0;
global sim=0;
global selected=0;
global curves=0;
global color_key=5;
global path=0;
global status=0;
global playing=1;
global elapsed=0;
global span=5000;
global yaw=32;
global pitch=22;
global zoom=150;
global drag=-1;
global last_x=0;
global last_y=0;
global ink=0xeaf0fa;
global muted=0x9caec6;
global accent=0x64e4ca;
global panel=0x161e2d;
global track=0x2a374b;

// Camera basis vectors use thousandths. Both the ground and the billboards
// pass through the same perspective projection, with Y pointing up.
global sy=0;
global cy=0;
global sp=0;
global cp=0;
global px=0;
global py=0;
global depth=0;

fn clamp(n,lo,hi){
    if n<lo{return lo;} if n>hi{return hi;} return n;
}
fn number(n){
    let p=digits+31;
    store8(p,0);
    let negative=n<0;
    if negative{n=-n;}
    while n>=10{p=p-1;store8(p,48+n%10);n=n/10;}
    p=p-1;store8(p,48+n);
    if negative{p=p-1;store8(p,45);}
    return p;
}
fn label(x,y,s,c){return gui_text_draw(win,font,s,c,x,y);}
fn title(x,y,s){return gui_text_draw(win,bold,s,ink,x,y);}
fn rect(x,y,w,h,c){return gui_fill(win,x,y,w,h,c);}
fn button(x,y,w,s,primary){
    let bg=track;let fg=ink;
    if primary{bg=accent;fg=0x0d1a26;}
    rect(x,y,w,32,bg);
    return label(x+(w-gui_text_width(font,s))/2,y+7,s,fg);
}
fn swatch(i){
    if i==0{return 0x64e4ca;} if i==1{return 0x59bbff;}
    if i==2{return 0xad91ff;} if i==3{return 0xff72b4;}
    if i==4{return 0xff7759;} if i==5{return 0xffd06a;}
    if i==6{return 0xb5ed76;} return 0xf6faff;
}
fn field(row){
    if curves{
        if row<4{return 12+row;}
        if row==4{return 18;}
        if row==5{return 19;}
        return 20;
    }
    if row>=5{return row+1;}return row;}
fn caption(row){
    if curves{
        if row==0{return "Size at 50%   /1000";}
        if row==1{return "Size at end   /1000";}
        if row==2{return "Opacity at birth";}
        if row==3{return "Opacity at 50%";}
        if row==4{return "Opacity at end";}
        if row==5{return "Drag";}
        return "Wobble   mm";
    }
    if row==0{return "Rate   /s";} if row==1{return "Lifetime   ms";}
    if row==2{return "Speed   mm/s";} if row==3{return "Gravity   mm/s²";}
    if row==4{return "Size   mm";} if row==5{return "Delay   ms";}
    return "Duration   ms";
}
fn low(row){
    if curves{return 0;}
    if row==3{return -15000;} if row==1{return 100;}
    if row==4{return 1;} return 0;
}
fn high(row){
    if curves{if row<2{return 4000;}return 1000;}
    if row==0{return 600;} if row==1{return 5000;}
    if row==2{return 8000;} if row==3{return 5000;}
    if row==4{return 600;} if row==5{return 5000;} return 10000;
}
fn value(row){return fx_asset_get(asset,selected,field(row));}
fn loop_length(){
    let i=0;span=5000;
    while i<fx_asset_count(asset){
        let end=fx_asset_get(asset,i,6)+fx_asset_get(asset,i,7)+fx_asset_get(asset,i,1);
        if end>span{span=end;}
        i=i+1;
    }
    return 0;
}
fn seek(target){
    elapsed=target;
    fx_sim_seek(sim,asset,target);
    return 0;
}
fn changed(){
    status="Edited";
    loop_length();
    return seek(clamp(elapsed,16,span));
}
fn add_layer(){
    let i=fx_asset_add(asset);
    if i<0{status="Emitter limit";return 0;}
    selected=i;
    fx_asset_set(asset,i,5,swatch((i*5)%8));
    return changed();
}
fn preset(i){
    let next=0;
    if i==0{next=fx_preset_fire();}else{next=fx_preset_explosion();}
    if !next{return 0;}
    fx_asset_free(asset);asset=next;selected=0;status="Edited";loop_length();seek(400);
    return 1;
}
fn save_file(){
    if fx_asset_save(asset,path){status="Saved";return 1;}
    status="Save failed";return 0;
}
fn load_file(){
    let next=fx_asset_load(path);
    if !next{status="Load failed";return 0;}
    fx_asset_free(asset);asset=next;selected=0;status="Loaded";loop_length();seek(0);return 1;
}

fn project(x,y,z){
    let forward=(x*sy+z*cy)/1000;
    depth=900000/zoom+(forward*cp-y*sp)/1000;
    if depth<200{return 0;}
    px=368+(x*cy-z*sy)*900/(depth*1000);
    py=392-(y*cp+forward*sp)*900/(depth*1000);
    return px>=0 && px<736 && py>=60 && py<576;
}
fn preview(){
    sy=fixed3_sin(yaw*1000)/1000;cy=fixed3_cos(yaw*1000)/1000;
    sp=fixed3_sin(pitch*1000)/1000;cp=fixed3_cos(pitch*1000)/1000;
    gui_canvas_clip(win,0,60,736,516);
    let x=-4000;
    while x<=4000{
        let z=-4000;
        while z<=4000{
            if project(x,0,z){
                let c=0x29354a;
                if x==0 || z==0{c=0x526581;}
                rect(px,py,2,2,c);
            }
            z=z+250;
        }
        x=x+250;
    }
    rect(355,392,27,1,accent);rect(368,379,1,27,accent);
    let i=0;
    while i<fx_sim_count(sim){
        if project(fx_sim_get(sim,i,0),fx_sim_get(sim,i,1),fx_sim_get(sim,i,2)){
            let r=clamp(fx_sim_get(sim,i,3)*450/depth,1,40);
            let rgb=fx_sim_get(sim,i,4);
            let alpha=fx_sim_get(sim,i,5);
            gui_canvas_rgba(win,px-r*2,py-r*2,r*4,r*4,((28*alpha/1000)<<24)|rgb);
            gui_canvas_rgba(win,px-r,py-r,r*2,r*2,((255*alpha/1000)<<24)|rgb);
        }
        i=i+1;
    }
    gui_canvas_unclip(win);
    label(24,82,"PERSPECTIVE",muted);
    label(24,540,"Drag to orbit    /    Scroll to zoom",muted);
    label(555,82,"Live particles",muted);label(662,82,number(fx_sim_count(sim)),accent);
    return 0;
}
fn inspector(){
    rect(736,60,344,640,panel);
    title(760,81,"Emitters");
    button(903,76,36,"<",0);button(945,76,36,">",0);button(987,76,69,"+ Add",1);
    let color=fx_asset_get(asset,selected,color_key);
    rect(760,122,296,36,track);rect(760,122,5,36,color);
    label(778,131,"Emitter",ink);label(840,131,number(selected+1),ink);
    label(987,131,"of",muted);label(1012,131,number(fx_asset_count(asset)),ink);
    let row=0;
    while row<7{
        let y=179+row*61;
        label(760,y,caption(row),muted);
        let v=value(row);let s=number(v);
        label(1056-gui_text_width(font,s),y,s,ink);
        let w=clamp((v-low(row))*296/(high(row)-low(row)),0,296);
        rect(760,y+33,296,4,track);
        if w{rect(760,y+33,w,4,accent);}
        rect(756+w,y+28,8,14,ink);
        row=row+1;
    }
    button(760,600,94,"Birth",color_key==5);
    button(861,600,94,"Mid",color_key==16);
    button(962,600,94,"End",color_key==17);
    let col=0;while col<296{
        let rgb=fx_gradient(fx_asset_get(asset,selected,5),fx_asset_get(asset,selected,16),fx_asset_get(asset,selected,17),col*1000/295);
        rect(760+col,591,1,5,rgb);col=col+1;
    }
    let i=0;
    while i<8{
        if color==swatch(i){rect(757+i*38,638,36,36,ink);}
        rect(760+i*38,641,30,30,swatch(i));i=i+1;
    }
    return 0;
}
fn frame(){
    gui_clear(win,0x0c1220);
    preview();inspector();
    rect(0,0,1080,60,panel);rect(24,20,6,20,accent);
    title(42,18,"Particle studio");
    label(220,21,status,accent);
    button(342,14,100,"Emission",!curves);button(450,14,100,"Lifetime",curves);
    label(576,21,"Presets",muted);
    button(646,14,80,"Fire",0);button(736,14,108,"Explosion",0);
    button(900,14,72,"Load",0);button(984,14,72,"Save",1);
    rect(0,576,736,124,panel);
    let toggle="Play";if playing{toggle="Pause";}
    button(24,594,80,toggle,1);button(114,594,80,"Restart",0);
    label(490,601,number(elapsed),ink);label(548,601,"/",muted);
    label(570,601,number(span),muted);label(635,601,"ms",muted);
    label(678,601,"Loop",accent);
    rect(24,657,688,5,track);
    let start=24+fx_asset_get(asset,selected,6)*688/span;
    let width=fx_asset_get(asset,selected,7)*688/span;
    if !fx_asset_get(asset,selected,7){width=712-start;}
    if width>0{rect(start,650,width,3,fx_asset_get(asset,selected,5));}
    let pos=elapsed*688/span;
    if pos{rect(24,657,pos,5,accent);}
    rect(21+pos,647,6,24,ink);
    if pixels && !gui_read_pixels(win,pixels,4320,3024000){return 0;}
    return gui_present(win);
}

fn motion(x,y){
    if drag==8{
        yaw=(yaw+x-last_x)%360;
        pitch=clamp(pitch+y-last_y,2,85);
        last_x=x;last_y=y;
    }else if drag==7{
        seek(clamp(x-24,0,688)*span/688);
    }else if drag>=0{
        let v=low(drag)+(high(drag)-low(drag))*clamp(x-760,0,296)/296;
        if v!=value(drag) && fx_asset_set(asset,selected,field(drag),v){changed();}
    }
    return 0;
}
fn press(x,y){
    drag=-1;
    if y>=14 && y<46{
        if x>=342 && x<442{curves=0;}
        if x>=450 && x<550{curves=1;}
        if x>=646 && x<726{preset(0);}
        if x>=736 && x<844{preset(1);}
        if x>=900 && x<972{load_file();}
        if x>=984 && x<1056{save_file();}
    }else if x<736{
        if y>=60 && y<576{drag=8;last_x=x;last_y=y;}
        if y>=594 && y<626{
            if x>=24 && x<104{playing=!playing;}
            if x>=114 && x<194{seek(0);playing=1;}
        }
        if y>=640 && y<680{playing=0;drag=7;}
    }else if y>=76 && y<108{
        let n=fx_asset_count(asset);
        if x>=903 && x<939{selected=(selected+n-1)%n;}
        if x>=945 && x<981{selected=(selected+1)%n;}
        if x>=987 && x<1056{add_layer();}
    }else if x>=752 && x<=1064 && y>=196 && y<589{
        drag=(y-196)/61;
    }else if y>=600 && y<632{
        if x>=760 && x<854{color_key=5;}
        if x>=861 && x<955{color_key=16;}
        if x>=962 && x<1056{color_key=17;}
    }else if y>=641 && y<671 && x>=760 && x<1056{
        fx_asset_set(asset,selected,color_key,swatch((x-760)/38));changed();
    }
    return motion(x,y);
}
fn event_loop(){
    let event=gui_event();let then=gui_ticks();
    while 1{
        while gui_poll(event){
            let kind=gui_event_kind(event);
            if kind==GUI_QUIT || kind==GUI_CLOSE{return 0;}
            if kind==GUI_KEY_DOWN && !gui_event_repeat(event){
                let code=gui_event_code(event);
                if code==GUI_KEY_ESCAPE{return 0;}
                if code==44{playing=!playing;}
                if code==21{seek(0);}
                if code==22{save_file();}
                if code==15{load_file();}
            }
            if kind==GUI_MOUSE_DOWN{press(gui_event_x(event),gui_event_y(event));}
            if kind==GUI_MOUSE_MOVE{motion(gui_event_x(event),gui_event_y(event));}
            if kind==GUI_MOUSE_UP || kind==GUI_FOCUS{drag=-1;}
            if kind==GUI_WHEEL{zoom=clamp(zoom+gui_event_dy(event)*10,30,500);}
        }
        let now=gui_ticks();let dt=clamp(now-then,0,100);then=now;
        if playing && dt{
            if elapsed+dt>=span{seek((elapsed+dt)%span);}
            else{fx_sim_step(sim,asset,dt);elapsed=elapsed+dt;}
        }
        if !frame(){return 1;}
        gui_delay(16);
    }
    return 0;
}
fn check_editor(){
    pixels=alloc(3024000);
    seek(800);
    if !fx_sim_count(sim) || !frame(){return 2;}
    // Count mint particle cores above the origin, excluding UI and grid.
    let hits=0;let y=110;
    while y<370{
        let x=100;
        while x<636{
            let p=pixels+(y*1080+x)*4;
            if load8(p)==100 && load8(p+1)==228 && load8(p+2)==202{hits=hits+1;}
            x=x+1;
        }
        y=y+1;
    }
    if hits<100{return 11;}
    press(1000,90);
    if selected!=1 || fx_asset_count(asset)!=2{return 3;}
    press(908,214);press(780,653);
    if value(0)!=300 || fx_asset_get(asset,1,5)!=swatch(0){return 4;}
    press(910,90);
    if selected!=0 || value(0)==300{return 5;}
    press(368,660);
    if playing || elapsed!=span/2{return 6;}
    press(180,300);motion(220,330);drag=-1;
    if yaw!=72 || pitch!=52 || !frame(){return 7;}
    press(480,30);press(908,214);press(888,616);press(808,653);
    if value(0)!=2000 || fx_asset_get(asset,0,16)!=swatch(1) || !frame(){return 14;}
    press(370,30);
    if !save_file(){return 8;}
    fx_asset_set(asset,1,0,1);
    if !load_file() || fx_asset_get(asset,1,0)!=300{return 9;}
    press(130,606);seek(700);
    if !playing || !fx_sim_count(sim) || !frame(){return 10;}
    press(675,30);
    if !fx_sim_count(sim) || !frame(){return 12;}
    press(785,30);
    if !fx_sim_count(sim) || !frame(){return 13;}
    return 0;
}
fn main(argc,argv){
    path="effect.fxpa";status="New effect";
    if argc>1{path=load64(argv+8);}
    let testing=argc==3 && wl_equal(load64(argv+16),"--test");
    if argc>2 && !testing{return 1;}
    digits=alloc(32);asset=fx_asset_new();sim=fx_sim_new(4096);
    if !asset || !sim{return 1;}
    fx_asset_set(asset,0,5,swatch(0));
    if !testing && !syscall(21,path,0,0,0,0,0){load_file();}
    win=gui_open("Particle studio",1080,700,0);
    if win{gui_title(win,path);}
    let result=1;
    if win && gui_canvas_open(win,testing) && gui_canvas_size(win,1080,700){
        font=gui_font_open("sans-serif",14,0);bold=gui_font_open("sans-serif",18,1);
        if font && bold{
            if testing{result=check_editor();}else{result=event_loop();}
        }
        if font{gui_font_close(font);}if bold{gui_font_close(bold);}
    }
    if result && gui_error{syscall(1,2,gui_error,gui__length(gui_error),0,0,0);}
    if win{gui_close(win);}gui_quit();return result;
}
