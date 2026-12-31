import "world.flex";
import "bins.flex";

fn sc_midpoint(obj,axis) {return sc_box_midpoint(obj+160,axis);}
fn sc_split(ids,tmp,n,span,bins) {return sc_split_boxes(ids,tmp,n,span,bins,160);}
