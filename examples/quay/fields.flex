import "engine";
import "arena.flex";
import "yard.flex";
import "aim.flex";
import "foundry.flex";
import "greenhouse.flex";
import "radar.flex";

fn quay_field(e,id) {
    q_live_field=id;q_small_map=id>=3;q_wall_count=0;
    if id==0 {return quay_yard(e);}
    if id==1 {return quay_foundry(e);}
    if id==2 {return quay_greenhouse(e);}
    if id==3 {return quay_aim_map(e);}
    if id==4 {return quay_radar(e);}
    return 0;
}
