// The runner supplies the production operand helpers up to no_arguments,
// frame accessors, branch helpers and annotated 32-bit writers. Dependencies
// outside the selected paths set a sticky failure flag. The runner also
// checks the verifier's call closure for the producers, patches and decoder.
global ns_excluded=0;
global native_reg_map=0;
global native_parameter_count=0;
global slots=0;
global native_keep_unused=0;
global native_link_replay=0;
global vm_mode=0;
fn ns_outside() {ns_excluded=1;return 0;}
fn fail(message) {ns_excluded=1;return 0;}
fn native_expression_push() {return ns_outside();}
fn native_binary_literal(op,begin,pushed) {return ns_outside();}
fn immediate(n) {return ns_outside();}
fn emit64(n) {return ns_outside();}
fn vm_emit_jump(op) {return ns_outside();}
fn vm_patch_jump(pc,target) {return ns_outside();}

// For the near JGE the four-byte field starts at offset five. The writer
// reserves four zeros, then the patcher installs the relative distance.
// The runner inserts the production bodies and loop annotations here.
requires output==4096 && output_limit==67108864 && output_size==5 && value==0;
requires writable_bytes(4096,32);
modifies output_size,native_address_site,native_boolean_end,bytes(4101,4);
ensures output_size==9;
ensures load8(4101)==(value&255) && load8(4102)==((value>>8)&255);
ensures load8(4103)==((value>>16)&255) && load8(4104)==((value>>24)&255);
fn emit32(value) {return ns_outside();}

requires output==4096 && !vm_mode && at==5;
requires writable_bytes(4096,32);
modifies bytes(4101,4);
ensures load8(4101)==(value&255) && load8(4102)==((value>>8)&255);
ensures load8(4103)==((value>>16)&255) && load8(4104)==((value>>24)&255);
fn patch32(at,value) {return ns_outside();}

fn ns_ir_begin(x,y,z) {
    output=4096;output_size=0;output_limit=67108864;vm_mode=0;
    no_stack=8192;no_depth=0;no_used=0;no_acc_reg(0);
    native_boolean_end= -1;ns_excluded=0;
    ns_pc=0;ns_guard_checked=0;ns_flags= -1;
    ns_rax=x;ns_r11=y;ns_rsi=z;
}

fn ns_ir_apply(op) {
    let record=no_pop();
    no_alu(op,load64(record),load64(record+8));
}

fn ns_ir_step() {return ns_step(4096,0,output_size,0,0,0);}

// The live outer value in RAX must survive the inner subtraction in R11.
requires writable_bytes(4096,32);
requires writable_bytes(8192,32);
ensures !ns_excluded && !no_depth && !no_used && no_kind==3 && !no_value && !no_truth;
ensures ns_pc==output_size && ns_r11==y-z && ns_rsi==z;
ensures result==(x^(y-z));
fn ns_ir_nested(x,y,z) {
    ns_ir_begin(x,y,z);
    no_push();no_acc_reg(11);no_push();no_acc_reg(6);
    assert no_depth==2 && no_used==2049;
    ns_ir_apply(45);
    assert no_depth==1 && no_used==1 && no_kind==3 && no_value==11;
    ns_ir_apply(94);
    assert output_size==6;
    let ok=ns_ir_step();assert ok==1;
    ok=ns_ir_step();assert ok==1;
    return ns_rax;
}

// REX.R and REX.B matter when materializing and extending a byte in R11.
requires writable_bytes(4096,32);
requires writable_bytes(8192,16);
ensures !ns_excluded && !no_depth && !no_used && no_kind==3 && no_value==11 && no_truth;
ensures ns_pc==output_size && ns_rax==x && ns_rsi==z;
ensures result==(y<=z);
fn ns_ir_extended_boolean(x,y,z) {
    ns_ir_begin(x,y,z);
    no_acc_reg(11);no_push();no_acc_reg(6);ns_ir_apply(261);
    assert output_size==11 && native_boolean_end==11;
    let ok=ns_ir_step();assert ok==1;
    ok=ns_ir_step();assert ok==1;
    ok=ns_ir_step();assert ok==1;
    return ns_r11;
}

requires writable_bytes(4096,32);
requires writable_bytes(8192,16);
ensures !ns_excluded && !no_depth && !no_used && no_kind==3 && !no_value && !no_truth;
ensures ns_pc==output_size && ns_r11==y && ns_rsi==z;
ensures result==((x-y)*3>>z);
fn ns_ir_arithmetic(x,y,z) {
    ns_ir_begin(x,y,z);
    no_push();no_acc_reg(11);ns_ir_apply(45);
    no_push();no_kind=1;no_value=3;ns_ir_apply(42);
    no_push();no_acc_reg(6);ns_ir_apply(266);
    assert output_size==13;
    let ok=ns_ir_step();assert ok==1;
    ok=ns_ir_step();assert ok==1;
    ok=ns_ir_step();assert ok==1;
    ok=ns_ir_step();assert ok==1;
    return ns_rax;
}

// One replay record for a branch already selected for short encoding.
// The comparison's SETL and MOVZX are discarded. JGE must observe the
// producer flags for every signed operand pair, even on subtraction overflow.
requires writable_bytes(4096,32);
requires writable_bytes(8192,16);
requires writable_bytes(12288,64);
requires disp>= -128 && disp<=127;
ensures !ns_excluded && no_truth && ns_rax==x && ns_r11==y;
ensures (x<y && result==5) || (x>=y && result==5+disp);
fn ns_ir_signed_branch(x,y,disp) {
    ns_ir_begin(x,y,0);
    no_push();no_acc_reg(11);ns_ir_apply(60);
    assert output_size==11 && native_boolean_start==3 && native_boolean_end==11;
    native_branches=12288;native_branch_mode=2;
    native_branch_cursor=0;native_branch_count=1;
    store64(12288+16,141);store64(12288+24,1);
    let handle=condition_jump(0,1);
    assert handle== -1 && native_branch_cursor==1 && output_size==5;
    native_branch_patch(handle,output_size+disp);
    let ok=ns_ir_step();assert ok==1 && ns_pc==3;
    let take=ns_condition(13,ns_flags);
    assert take==(x>=y);
    ok=ns_ir_step();assert ok==3;
    assert ns_imm==disp;
    if take {assert ns_pc==5+disp;}else {assert ns_pc==5;}
    return ns_pc;
}

// Spill both live operands, then materialize them for the nested
// subtraction. Ten source slots put the two homes at RBP-120 and RBP-128,
// exercising the signed disp8 boundary and reuse of the original registers.
fn ns_ir_frame_step() {return ns_step(4096,0,output_size,0,12416,0);}

requires writable_bytes(4096,32);
requires writable_bytes(8192,32);
requires writable_bytes(12288,16);
requires readable_bytes(12408,8);
ensures !ns_excluded && !no_depth && !no_used && no_kind==3 && no_value==11 && !no_truth;
ensures ns_pc==output_size && ns_sp== -136 && !ns_bp && ns_rsi==z;
ensures load64(12408)==old(load64(12408)) && load64(12296)==x && load64(12288)==y;
ensures result==x-(y-z);
fn ns_ir_spilled(x,y,z) {
    ns_ir_begin(x,y,z);
    slots=10;ns_bp=0;ns_sp= -136;ns_floor=ns_sp;
    no_push();no_acc_reg(11);no_push();no_acc_reg(6);
    no_spill(0);no_spill(1);
    assert no_depth==2 && !no_used && output_size==8;
    assert load64(8192)==4 && load64(8200)==0 && load64(8208)==4 && load64(8216)==1;
    ns_ir_apply(45);ns_ir_apply(45);
    assert output_size==22;
    let ok=ns_ir_frame_step();assert ok==1;
    ok=ns_ir_frame_step();assert ok==1;
    ok=ns_ir_frame_step();assert ok==1;
    ok=ns_ir_frame_step();assert ok==1;
    ok=ns_ir_frame_step();assert ok==1;
    ok=ns_ir_frame_step();assert ok==1;
    return ns_r11;
}

// No short-branch replay here. condition_jump emits the near form and
// patch32 stores the distance from the end of its four-byte field.
requires writable_bytes(4096,32);
requires writable_bytes(8192,16);
requires disp>= -2147483648 && disp<=2147483647;
ensures !ns_excluded && ns_rax==x && ns_r11==y;
ensures (x<y && result==9) || (x>=y && result==9+disp);
fn ns_ir_near_branch(x,y,disp) {
    ns_ir_begin(x,y,0);
    no_push();no_acc_reg(11);ns_ir_apply(60);
    native_branch_mode=0;
    let site=condition_jump(0,1);
    assert site==5 && output_size==9 && (load64(4101)&0xffffffff)==0;
    patch32(site,disp);
    // Repack only the words proved equal to the final CMP and near JGE.
    let first=0x8d0fd8394c|(disp<<40);
    assert load64(4096)==first && load8(4104)==((disp>>24)&255);
    store64(4096,first);store8(4104,disp>>24);
    let ok=ns_ir_step();assert ok==1 && ns_pc==3;
    ok=ns_ir_step();assert ok==3 && ns_imm==disp;
    return ns_pc;
}
