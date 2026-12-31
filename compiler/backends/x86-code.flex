// x86-64 instruction selection shared by the direct and source IR pipelines.
// The parser can also record a word IR. Its VM branches below emit no x86
// bytes. Host services and calls across the foreign ABI live in their adapters.
import "../x86-emission.flex";

// A first parse weights local references; a second emits the selected register
// assignments. Caller-saved locals spill around calls and host syscalls.
global native_parameter_count=0;
global native_frame_hint=-1;
global native_reg_counts=0;
global native_reg_map=0;
global native_reg_replay=0;
global native_reg_callee_count=0;
global native_spill_slots=-1;
global native_spill_mask=-1;
global native_loop_depth=0;
global native_temp_epoch=0;

fn jump(opcode) {
    if vm_mode {return vm_emit_jump(opcode);}
    if native_branch_mode {let handle=native_branch_emit(opcode);if handle {return handle;}}
    if opcode != 233 { emit(15); }
    emit(opcode);
    let at = output_size;
    emit32(0);
    return at;
}

fn patch_jump(at) {native_boolean_end=-1;if vm_mode {return vm_patch_jump(at,output_size);}patch32(at,output_size-at-4);return 0;}
fn test_rax() {if vm_mode {return 0;}emit(72);emit(133);emit(192);return 0;}
// MOV EAX zero-extends; MOV r64,imm32 sign-extends. Both preserve flags, unlike
// XOR-based zeroing, and avoid an imm64 for the common small word constants.
fn immediate(n) {if vm_mode {vm_emit(1,n);return 0;}if n>=0 && n<=4294967295 {emit(184);emit32(n);}else if n>=(-2147483648) && n<0 {emit(72);emit(199);emit(192);emit32(n);}else {emit(72);emit(184);emit64(n);}return 0;}
fn epilogue() {
    if vm_mode {vm_emit(9,0);return 0;}
    nx_check();
    if nm_checked {nm_call(nm_leave);}
    if native_register_frame && native_reg_replay {native_reg_pushes(native_reg_callee_count,1);}
    emit(201);emit(195);return 0;
}
fn push_value() {if vm_mode {vm_emit(2,0);}else {let address=native_address_site;emit(80);native_address_site=address;}return 0;}

fn normalize() {
    if vm_mode {vm_emit(13,0);return 0;}
    if native_boolean_end==output_size {return 0;}
    test_rax();return native_boolean(149);
}
fn native_boolean_not() {
    if native_boolean_end==output_size {let cc=native_boolean_cc;output_size=native_boolean_start;return native_boolean(cc^1);}
    test_rax();return native_boolean(148);
}
fn condition_jump(truth,discard) {
    if !vm_mode && native_boolean_end==output_size {
        let cc=native_boolean_cc;
        // Short-circuit expressions still need the normalized value on their
        // skipped path. Only if/while consumers may discard its materialization.
        if discard {output_size=native_boolean_start;}
        if !truth {cc=cc^1;}return jump(cc-16);
    }
    test_rax();let opcode=132;if truth {opcode=133;}return jump(opcode);
}

fn binary(op) {
    if vm_mode {vm_emit(7,op);return 0;}
    return native_binary(op);
}

fn native_nops(n) {
    if !n {return 0;}if n==1 {emit(144);return 0;}if n==2 {emit(102);emit(144);return 0;}
    if n==6 || n==9 {emit(102);n=n-1;}emit(15);emit(31);
    if n==3 {emit(0);}else if n==4 {emit(64);emit(0);}else if n==5 {emit(68);emit(0);emit(0);}
    else if n==7 {emit(128);emit32(0);}else {emit(132);emit(0);emit32(0);}return 0;
}
fn native_reg_begin() {
    native_register_frame=!vm_mode && !baremetal_target;native_reg_replay=0;native_reg_callee_count=0;native_loop_depth=0;native_temp_epoch=0;native_frame_hint=-1;native_spill_slots=-1;native_spill_mask=-1;
    if native_register_frame && !native_reg_counts {native_reg_counts=alloc(32768);native_reg_map=alloc(32768);if native_reg_counts<0 || native_reg_map<0 {fail("cannot allocate native local cache");}}return 0;
}
fn native_local(slot,storing) {
    let reg=0;if native_register_frame {if native_reg_replay {reg=load64(native_reg_map+slot*8);}else {let shift=native_loop_depth*3;if shift>12 {shift=12;}store64(native_reg_counts+slot*8,load64(native_reg_counts+slot*8)+(1<<shift));}}
    if reg==1 {emit(72);emit(137);if storing {emit(195);}else {emit(216);}return 0;}
    if reg>=2 && reg<=5 {if storing {emit(73);emit(137);emit(194+reg);}else {emit(76);emit(137);emit(208+reg*8);}return 0;}
    if reg>=6 {if storing {emit(73);emit(137);emit(186+reg);}else {emit(76);emit(137);emit(144+reg*8);}return 0;}
    let offset=nx_slot(slot);if baremetal_target {offset=-8*(slot+1);}
    if native_register_frame && native_reg_replay && slot<native_parameter_count {offset=16+(native_parameter_count-slot-1)*8;}
    let op=139;if storing {op=137;}native_rbp(op,0,offset);return 0;
}
fn native_rbp(op,reg,offset) {
    let rex=72;if reg>=8 {rex=76;}emit(rex);emit(op);let bits=((reg&7)<<3)|5;
    if offset>=(-128) && offset<=127 {emit(64|bits);emit(offset&255);}else {emit(128|bits);emit32(offset);}return 0;
}
fn native_reg_pushes(count,popping) {
    let i=0;while i<count {let index=i;if popping {index=count-i-1;}if index {emit(65);if popping {emit(91+index);}else {emit(83+index);}}else {if popping {emit(91);}else {emit(83);}}i=i+1;}return 0;
}
fn native_reg_select() {
    if native_loop_depth {fail("native loop weighting unbalanced");}
    let chosen=0;let more=1;while chosen<8 && more {let slot=-1;let best=2;let i=0;while i<slots {if !load64(native_reg_map+i*8) && load64(native_reg_counts+i*8)>best {slot=i;best=load64(native_reg_counts+i*8);}i=i+1;}if slot<0 {more=0;}else {store64(native_reg_map+slot*8,chosen+1);chosen=chosen+1;}}
    native_reg_callee_count=chosen;if native_reg_callee_count>5 {native_reg_callee_count=5;}return 0;
}
fn native_reg_spill(storing) {
    if !native_register_frame || !native_reg_replay {return 0;}
    if nr_shared_spills {return nr_spill(storing);}
    let limit=slots;if native_spill_slots>=0 {limit=native_spill_slots;}let slot=0;while slot<limit {let reg=load64(native_reg_map+slot*8);if reg>=6 && (native_spill_mask&(1<<(reg-6))) {let op=139;if storing {op=137;}native_rbp(op,reg+2,nx_slot(slot));}slot=slot+1;}return 0;
}
fn native_frame(count) {
    native_parameter_count=count;nx_prologue();let frame=0;let bytes=-1;
    if nm_checked {nm_call(nm_enter);}
    if native_frame_hint>=0 {bytes=nx_frame_bytes(native_frame_hint);}
    if bytes>=4096 {x64_abi_probe(bytes);}
    if bytes!=0 {emit(72);if bytes>0 && bytes<=127 {emit(131);emit(236);frame=(-output_size)-1;emit(bytes);}else {emit(129);emit(236);frame=output_size;emit32(0);}}
    if native_register_frame && native_reg_replay {native_reg_pushes(native_reg_callee_count,0);}
    let i=0;while i<count {let copy=1;if native_register_frame && native_reg_replay && !load64(native_reg_map+i*8) {copy=0;}if copy {native_rbp(139,0,16+(count-i-1)*8);native_local(i,1);}i=i+1;}return frame;
}
fn native_frame_patch(frame) {let bytes=nx_frame_bytes(slots);if frame>0 {patch32(frame,bytes);}else if frame<0 {store8(output-frame-1,bytes);}return 0;}
fn native_stack_drop(bytes) {emit(72);if bytes<=127 {emit(131);emit(196);emit(bytes);}else {emit(129);emit(196);emit32(bytes);}return 0;}

// Fold a whole, pure local-index expression into LEA. The source segment must
// be exactly one local read, optionally shifted by a legal x86 scale.
fn native_binary_index(op,pushed) {
    if vm_mode || op!=43 {return 0;}let at=pushed+native_push_span();let end=output_size;let scale=0;
    if end-at>=7 && load8(output+end-4)==72 && load8(output+end-3)==193 && load8(output+end-2)==224 {scale=load8(output+end-1);if scale>3 {return 0;}end=end-4;}
    let n=end-at;let kind=0;let value=0;let rex=0;
    if n==3 && (load8(output+at)==72 || load8(output+at)==76) && load8(output+at+1)==137 && (load8(output+at+2)&199)==192 {kind=1;rex=load8(output+at);value=load8(output+at+2)|1;}
    else if n==7 && load8(output+at)==72 && load8(output+at+1)==139 && load8(output+at+2)==133 {kind=2;value=(load64(output+at+3)<<32)>>32;}
    else if n==4 && load8(output+at)==72 && load8(output+at+1)==139 && load8(output+at+2)==69 {kind=2;value=load8(output+at+3);if value>=128 {value=value-256;}}
    if !kind {return 0;}output_size=pushed;if kind==1 {emit(rex);emit(137);emit(value);}else {native_rbp(139,1,value);}
    let address=output_size;emit(72);emit(141);emit(4);emit((scale<<6)|8);native_address_site=address;native_address_kind=3;native_address_value=(scale<<6)|8;return 1;
}
// Called only when the immediately preceding address-producing operation is
// known from emitter metadata. Raw byte patterns in literals are never scanned.
fn native_address_load(kind) {
    let at=native_address_site;let address_kind=native_address_kind;let value=native_address_value;output_size=at;
    if address_kind==1 {
        if kind==1 {emit(15);emit(182);}else {if kind==2 {emit(72);}emit(139);}
        if !value {emit(0);}else if value>= -128 && value<=127 {emit(64);emit(value&255);}else {emit(128);emit32(value);}
    }else {
        if kind==1 {emit(15);emit(182);}else {if kind==2 {emit(72);}emit(139);}emit(4);emit(value);
    }return 0;
}

fn native_push_span() {if vm_mode || baremetal_target {return 1;}return 3;}
fn native_expression_push() {push_value();if !vm_mode && !baremetal_target {native_nops(2);}return 0;}
// A pure RHS local needs no operand spill. Keep the left in RAX and load the
// right directly into RCX, avoiding the stack and the shift's register swap.
fn native_binary_local(op,pushed) {
    if vm_mode {return 0;}let at=pushed+native_push_span();let n=output_size-at;let kind=0;let rex=0;let value=0;
    if n==3 && (load8(output+at)==72 || load8(output+at)==76) && load8(output+at+1)==137 && (load8(output+at+2)&199)==192 {kind=1;rex=load8(output+at);value=load8(output+at+2)|1;}
    else if n==7 && load8(output+at)==72 && load8(output+at+1)==139 && load8(output+at+2)==133 {kind=2;value=(load64(output+at+3)<<32)>>32;}
    else if n==4 && load8(output+at)==72 && load8(output+at+1)==139 && load8(output+at+2)==69 {kind=2;value=load8(output+at+3);if value>=128 {value=value-256;}}
    if !kind {return 0;}output_size=pushed;if kind==1 {emit(rex);emit(137);emit(value);}else {native_rbp(139,1,value);}
    if op==43 {let site=output_size;emit(72);emit(1);emit(200);native_address_site=site;native_address_kind=2;native_address_value=8;}
    else if op==45 {emit(72);emit(41);emit(200);}else if op==42 {emit(72);emit(15);emit(175);emit(193);}
    else if op==38 {emit(72);emit(33);emit(200);}else if op==124 {emit(72);emit(9);emit(200);}else if op==94 {emit(72);emit(49);emit(200);}
    else if op==265 || op==266 {emit(72);emit(211);if op==265 {emit(224);}else {emit(248);}}
    else if op==47 || op==37 {emit(72);emit(137);emit(207);emit(72);emit(153);emit(72);emit(247);emit(255);if op==37 {emit(72);emit(137);emit(208);}}
    else {emit(72);emit(57);emit(200);let cc=157;if op==259 {cc=148;}else if op==260 {cc=149;}else if op==60 {cc=156;}else if op==62 {cc=159;}else if op==261 {cc=158;}native_boolean(cc);}return 1;
}

fn native_constant_width(at,end) {
    let n=end-at;if n>=5 && load8(output+at)==184 {return 5;}
    if n>=7 && load8(output+at)==72 && load8(output+at+1)==199 && load8(output+at+2)==192 {return 7;}
    if n>=10 && load8(output+at)==72 && load8(output+at+1)==184 {return 10;}return 0;
}
fn native_constant(at,end) {
    let width=native_constant_width(at,end);if !width {return 0;}let n=end-at;if n==width {return 1;}
    return n==width+3 && load8(output+at+width)==72 && load8(output+at+width+1)==247 && (load8(output+at+width+2)==216 || load8(output+at+width+2)==208);
}
fn native_constant_value(at,end) {
    let width=native_constant_width(at,end);let v=0;
    if width==10 {v=load64(output+at+2);}else {let p=at+1;if width==7 {p=at+3;}v=load8(output+p)|(load8(output+p+1)<<8)|(load8(output+p+2)<<16)|(load8(output+p+3)<<24);if width==7 {v=(v<<32)>>32;}}
    if end-at==width+3 {if load8(output+at+width+2)==216 {return -v;}return ~v;}return v;
}
fn native_immediate_group(group,value) {
    emit(72);if value>= -128 && value<=127 {emit(131);emit(192|(group<<3));emit(value&255);}
    else {emit(129);emit(192|(group<<3));emit32(value);}return 0;
}
// Native literal operands need no expression-stack round trip. Recognize only
// complete side-effect-free immediate sequences, never arbitrary suffix bytes.
fn native_binary_literal(op,begin,pushed) {
    if vm_mode || !native_constant(pushed+native_push_span(),output_size) {return 0;}
    let value=native_constant_value(pushed+native_push_span(),output_size);
    if native_constant(begin,pushed) {
        let a=native_constant_value(begin,pushed);
        if word_binary_can_fold(op,a,value) {
            output_size=begin;immediate(word_binary_result(op,a,value));return 1;
        }
    }
    if op==265 || op==266 {output_size=pushed;emit(72);emit(193);if op==265 {emit(224);}else {emit(248);}emit(value&63);return 1;}
    if op==42 && value>=0 && (value==0 || !(value&(value-1))) {
        output_size=pushed;if !value {immediate(0);return 1;}let shift=0;while value>1 {value=value>>1;shift=shift+1;}
        if shift {emit(72);emit(193);emit(224);emit(shift);}return 1;
    }
    if (op==47 || op==37) && value>0 && !(value&(value-1)) {
        output_size=pushed;if value==1 {if op==37 {immediate(0);}return 1;}
        let k=0;let power=value;while power>1 {power=power>>1;k=k+1;}
        // Bias negative operands before arithmetic shift: signed division must
        // truncate toward zero, and signed remainder keeps the dividend's sign.
        emit(72);emit(137);emit(194);emit(72);emit(193);emit(250);emit(63);
        emit(72);emit(193);emit(234);emit(64-k);emit(72);emit(1);emit(208);
        if op==47 {emit(72);emit(193);emit(248);emit(k);}
        else {if value-1<=2147483647 {native_immediate_group(4,value-1);}else if value==4294967296 {emit(137);emit(192);}else {emit(72);emit(185);emit64(value-1);emit(72);emit(33);emit(200);}emit(72);emit(41);emit(208);}
        return 1;
    }
    if op==38 && value==4294967295 {output_size=pushed;emit(137);emit(192);return 1;}
    if value< -2147483648 || value>2147483647 || op==47 || op==37 {return 0;}
    output_size=pushed;
    if op==43 {let at=output_size;native_immediate_group(0,value);native_address_site=at;native_address_kind=1;native_address_value=value;}else if op==45 {let at=output_size;native_immediate_group(5,value);if value!=(-2147483648) {native_address_site=at;native_address_kind=1;native_address_value=-value;}}
    else if op==38 {native_immediate_group(4,value);}else if op==124 {native_immediate_group(1,value);}else if op==94 {native_immediate_group(6,value);}
    else if op==42 {emit(72);emit(105);emit(192);emit32(value);}
    else {native_immediate_group(7,value);let cc=157;if op==259 {cc=148;}else if op==260 {cc=149;}else if op==60 {cc=156;}else if op==62 {cc=159;}else if op==261 {cc=158;}native_boolean(cc);}
    return 1;
}

fn x64_call(name,n,arity) {
    // The final link patches the same call table for either pipeline.
    if call_count>=source_call_capacity {fail("too many calls");}
    native_temp_epoch=native_temp_epoch+1;native_reg_spill(1);emit(232);let c=calls+call_count*32;call_count=call_count+1;
    store64(c,name);store64(c+8,n);store64(c+16,output_size);store64(c+24,arity);emit32(0);
    if arity {native_stack_drop(arity*8);}native_reg_spill(0);return 0;
}

fn x64_data(op,address) {
    emit(72);emit(op);emit(5);
    if baremetal_target {emit32(address-output_size-4);}else {nx_ref(address);}
    return 0;
}
fn x64_define_global(value) {
    if !baremetal_target {return nx_word(value);}
    let address=output_size;emit64(value);return address;
}
fn x64_literal(address) {
    if nm_checked {return immediate(address);}
    return x64_data(141,address);
}
// The flat image embeds each direct-mode string behind a jump. Desktop
// images keep the bytes in the separate writable data mapping.
fn x64_string_literal(start,end) {
    let skip=0;let address=nx_used;
    if baremetal_target {skip=jump(233);address=output_size;}
    while start<end {
        let c=load8(start);start=start+1;
        if c==92 {
            c=load8(start);start=start+1;
            if c==110 {c=10;}else if c==114 {c=13;}else if c==116 {c=9;}else if c==48 {c=0;}
        }
        if baremetal_target {emit(c);}else {nx_byte(c);}
    }
    if baremetal_target {emit(0);patch_jump(skip);}else {nx_byte(0);}
    if nm_checked {address=nm_literal(address,nx_used-address);}
    return x64_literal(address);
}
fn x64_global(address,storing) {
    if storing {return x64_data(137,address);}
    return x64_data(139,address);
}
fn x64_unary(op) {
    if op==45 {emit(72);emit(247);emit(216);}
    else if op==126 {emit(72);emit(247);emit(208);}
    else {native_boolean_not();}
    return 0;
}
fn x64_binary(op,begin,pushed,same,epoch) {
    if same && (native_binary_literal(op,begin,pushed) || native_binary_index(op,pushed) || native_binary_local(op,pushed)) {return 0;}
    if same && !vm_mode && !baremetal_target && epoch==native_temp_epoch {
        store8(output+pushed,73);store8(output+pushed+1,137);store8(output+pushed+2,195);
        native_binary_cached=1;native_temp_epoch=native_temp_epoch+1;
    }
    return binary(op);
}
fn x64_lower(op) {
    if op==127 || op==129 {native_temp_epoch=native_temp_epoch+1;native_reg_spill(1);}
    if op==122 && native_address_site>=0 {output_size=output_size-1;native_address_load(3);}else {lowering_native(op);}
    if op==127 || op==129 {native_reg_spill(0);}
    return 0;
}
fn native_builtin(builtin) {
    if nm_checked {return nm_builtin(builtin);}
    if builtin==5 || builtin==6 {native_temp_epoch=native_temp_epoch+1;native_reg_spill(1);}
    if builtin == 1 || builtin == 2 {
        let address=native_address_site;output_size=output_size-1;
        if address>=0 {native_address_load(builtin);}else {if builtin==1 {emit(15);emit(182);}else {emit(72);emit(139);}emit(0);}
    } else if builtin == 3 || builtin == 4 {
        output_size=output_size-1;emit(95);
        if builtin == 3 { emit(136); } else { emit(72); emit(137); }
        emit(7);
    } else {x64_service(builtin);}
    if builtin==5 || builtin==6 {native_reg_spill(0);}
    return 0;
}
