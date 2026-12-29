// Layer order is independent of the legacy visibility bits (front=1, back=2).
// The two outer bits remain stable when inner layers are added.
import "model.flex";
fn pc_layer_name(count,index) {
    if !index {return "F.Cu";}
    if index==count-1 {return "B.Cu";}
    return m_cat("In",m_cat(m_int(index),".Cu"));
}
fn pc_layer_bit(count,index) {
    if !index {return 1;}
    if index==count-1 {return 2;}
    return 1<<(index+1);
}
fn pc_stack(out,board) {
    let stack=j_get(board,"stackup");let count=2;
    if stack {count=(cg_j_count(stack)+1)/2;}
    if j_get(board,"copperLayerCount") {count=j_integer(board,"copperLayerCount");}
    if j_get(board,"layers") {
        if j_get(board,"copperLayerCount") && j_integer(board,"layers")!=count {return cg_fail("Conflicting board layer counts");}
        count=j_integer(board,"layers");
    }
    if count<2 || count>32 || count%2 {return cg_fail("Use an even number of copper layers from 2 to 32");}
    let layers=j_object();let positions=m_take(count*8);let i=0;
    let depths=j_get(board,"layer_depths");let d=0;
    if depths {
        if j_kind(depths)!=3 || cg_j_count(depths)!=count {return cg_fail("Give one copper depth per layer in stack order");}
        d=load64(depths+16);
    }
    let thickness=j_integer(out,"thickness");let previous=-1;let ply=0;let nm=0;
    if stack {
        if j_kind(stack)!=3 || cg_j_count(stack)!=count*2-1 {return cg_fail("Stackup alternates copper and dielectric from front to back");}
        ply=load64(stack+16);
    }
    while i<count && !cg_error {
        let name=pc_layer_name(count,i);
        cg_j_int(layers,name,i+1);
        let depth=thickness*i/(count-1);
        if ply {
            let foil=cg_number(j_get(ply,"thickness"));
            if foil<1000 || foil>1000000 {return cg_fail("Invalid stackup copper thickness");}
            if i && i!=count-1 {depth=(nm+foil/2+500)/1000;}
            nm=nm+foil;ply=load64(ply+24);
            if ply {
                let gap=cg_number(j_get(ply,"thickness"));
                if gap<=0 {return cg_fail("Stackup dielectric thickness must be positive");}
                nm=nm+gap;ply=load64(ply+24);
            }
        }
        if d {depth=pc_um(d);d=load64(d+24);}
        if depth<=previous || (!i && depth) || (i==count-1 && depth!=thickness) {
            return cg_fail("Copper depths must increase from 0 to the board thickness");
        }
        store64(positions+i*8,depth);previous=depth;i=i+1;
    }
    if stack {cg_j_int(out,"stackup_um",(nm+500)/1000);}
    cg_j_int(out,"layer_count",count);cg_j_int(out,"layer_depths",positions);
    cg_j_int(out,"all_layers",(1<<count)-1);j_add(out,"layer_index",layers);return !cg_error;
}
fn pc_layer_index(board,name) {
    let id=j_integer(j_get(board,"layer_index"),name);
    if !id {return cg_fail(m_cat("Copper layer is not enabled: ",name));}
    return id-1;
}
fn pc_layer(board,name) {
    let index=pc_layer_index(board,name);
    if cg_error {return 0;}
    return pc_layer_bit(j_integer(board,"layer_count"),index);
}
fn pc_via_layers(board,item,via) {
    let span=j_get(item,"layers");let count=j_integer(board,"layer_count");
    let start=0;let end=count-1;
    if span {
        if j_kind(span)!=3 || cg_j_count(span)!=2 {return cg_fail("A via needs two layer names");}
        let a=load64(span+16);let b=load64(a+24);
        if j_kind(a)!=2 || j_kind(b)!=2 {return cg_fail("Via endpoints must be enabled layer names");}
        start=pc_layer_index(board,j_value(a));end=pc_layer_index(board,j_value(b));
        if cg_error {return 0;}
        if start>=end {return cg_fail("Via layers must span distinct layers in front-to-back order");}
    }
    let type="through";
    if start || end!=count-1 {
        type="blind";if start && end!=count-1 {type="buried";}
    }
    let requested=j_string(item,"type");
    if m_eq(requested,"micro") && end==start+1 && m_eq(type,"blind") {type="micro";}
    if j_get(item,"type") && !m_eq(type,requested) {return cg_fail("Via type disagrees with its layer span");}
    let mask=0;let i=start;
    while i<=end {mask=mask|pc_layer_bit(count,i);i=i+1;}
    cg_j_int(via,"layers",mask);cg_j_text(via,"type",type);
    cg_j_text(via,"start_layer",pc_layer_name(count,start));cg_j_text(via,"end_layer",pc_layer_name(count,end));
    let depths=j_integer(board,"layer_depths");
    cg_j_int(via,"span_um",load64(depths+end*8)-load64(depths+start*8));
    return 1;
}
fn pc_drill_layers(a,b) {
    let x=j_integer(a,"layers");let y=j_integer(b,"layers");
    return !x || !y || (x&y);
}
