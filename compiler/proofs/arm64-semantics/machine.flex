import "decode.flex";

fn ae_value(reg) {
    if !reg {return ae_x0;}if reg==1 {return ae_x1;}
    if reg==2 {return ae_x2;}if reg==3 {return ae_x3;}
    if reg==4 {return ae_x4;}if reg==5 {return ae_x5;}
    return 0; // the decoder admits only x0..x5 and xzr as store sources
}
fn ae_immediate(op) {
    if op==3 {return ae_arg;}
    return (ae_x0&~(65535<<ae_reg))|(ae_arg<<ae_reg);
}

// Return 0 on invalid code or a trap, 1 for a linear step, 2 for RET and
// 3 for both successors of a conditional branch. No flags cross a group.
fn ae_step(code,first,end,seal,frame,row,guard) {
    if ae_pc<first || ae_pc>=end {return 0;}
    let op=ae_decode(code,ae_pc,end,row);
    if !op {return 0;}
    if op==11 {return ae_exit(code,end,seal,frame,row,guard);}
    ae_pc=ae_next;
    if op==1 || op==2 {
        if ae_arg<16 || ae_arg> -ae_sp || (ae_arg&7) {return 0;}
        let address=frame-ae_arg;
        if op==1 {store64(address,ae_value(ae_reg));}
        else {
            let value=load64(address);
            if !ae_reg {ae_x0=value;}else if ae_reg==1 {ae_x1=value;}
            else if ae_reg==2 {ae_x2=value;}else if ae_reg==3 {ae_x3=value;}
            else if ae_reg==4 {ae_x4=value;}else {ae_x5=value;}
        }
        return 1;
    }
    if op==3 || op==4 {ae_x0=ae_immediate(op);}
    else if op==5 {ae_x0= -ae_x0;}
    else if op==6 {ae_x0= ~ae_x0;}
    else if op==7 || op==8 {
        if op==7 {ae_x0=ae_condition(ae_arg,ae_x1,ae_x0);}
        else {ae_x0=ae_condition(ae_arg,ae_x0,0);}
        if ae_x0<0 {return 0;}
    }else if op==9 || op==10 {
        // The schedule checks each concrete successor. The expression
        // scheduler only accepts forward edges. The inductive loop check
        // also models a branch back to a decoded instruction in this leaf.
        if ae_target<first || ae_target>=end {return 0;}
        if op==10 {ae_pc=ae_target;return 1;}
        if !ae_condition(ae_arg,ae_x0,0) {ae_pc=ae_target;}
        return 3;
    }else if op==43 {ae_x0=ae_x1+ae_x0;}
    else if op==45 {ae_x0=ae_x1-ae_x0;}
    else if op==42 {ae_x0=ae_x1*ae_x0;}
    else if op==38 {ae_x0=ae_x1&ae_x0;}
    else if op==124 {ae_x0=ae_x1|ae_x0;}
    else if op==94 {ae_x0=ae_x1^ae_x0;}
    else if op==265 {ae_x0=ae_x1<<(ae_x0&63);}
    else if op==266 {ae_x0=ae_x1>>(ae_x0&63);}
    else if op==37 || op==47 {
        if !ae_x0 || (ae_x0== -1 && ae_x1==0x8000000000000000) {return 0;}
        // Treat SDIV followed by MSUB x0,x9,x0,x1 as one signed
        // remainder operation, x1 - trunc(x1 / x0) * x0.
        if op==37 {ae_x0=ae_x1%ae_x0;}else {ae_x0=ae_x1/ae_x0;}
    }else {return 0;}
    return 1;
}
