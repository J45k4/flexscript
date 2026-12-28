import "../arm64-semantics/machine.flex";
import "objects.flex";

fn lm_arm_width(pc) {
    let mov=ae_word(pc);
    if (mov&0xffe0001f)!=0xd2800002 {return 0;}
    if ae_pair(pc+4)!=0xb9400a6ad368fc09 || ae_word(pc+12)!=0xeb0a013f || !ae_fault(0,pc+16,2) {return 0;}
    if ae_pair(pc+20)!=0xf940018d8b09126c || ae_word(pc+28)!=0xeb1f01bf || !ae_fault(0,pc+32,0) {return 0;}
    if ae_pair(pc+36)!=0xd3409c0bb940098a || ae_word(pc+44)!=0xeb0b014a || !ae_fault(0,pc+48,3) {return 0;}
    if ae_word(pc+52)!=0xeb02015f || !ae_fault(0,pc+56,3) || ae_word(pc+60)!=0x8b0b01a0 {return 0;}
    return (mov>>5)&65535;
}
fn lm_arm_access(checked,id,next,offset,length) {
    let pc=ae_pc;let address=ae_x0;let width=0;
    if checked {
        let call=ae_word(pc);
        if call>>26!=37 {return 0;}
        pc=ae_branch(call,pc);
        width=lm_arm_width(pc);
        address=lm_translate(ae_x0,width,id,next,offset,length);
        pc=pc+64;
    }
    let mem=ae_word(pc);let op=0;
    if mem==0x39400000 {op=1;}
    else if mem==0xf9400000 {op=2;}
    else if mem==0x39000001 {op=3;}
    else if mem==0xf9000001 {op=4;}
    else {return 0;}
    pc=pc+4;
    if op>=3 {
        if ae_word(pc)!=0xaa0103e0 {return 0;}
        pc=pc+4;
    }
    if checked {
        if ae_word(pc)!=0xd65f03c0 {return 0;}
        ae_x2=width;ae_pc=ae_pc+4;
    }else {
        if op==1 || op==3 {width=1;}else {width=8;}
        ae_pc=pc;
    }
    if !lm_access(op,width,ae_x1) {return 0;}
    ae_x0=lm_value;return address==20481;
}
