// Fixed actor pools for the CPU SetaScript frontend. Actor declarations,
// handler bodies and generated mailbox operations share the FIR program and
// its normal recursion, bounds, instruction and state limits. No host runtime.
//
// Lists share a header: name, length, next, file index and name offset.
// A Handle<T> type is the interned actor record for T (i32=1, bool=2).
global sa_actors=0;
global sa_messages=0;
global sa_actor=0;
global sa_bound=0;
global sa_first=0;
global sa_helpers=0;
global sa_indices=0;
global sa_declarations=0;
// Actor record
global sa_span=40;
global sa_capacity=48;
global sa_fields=56;
global sa_local_messages=64;
global sa_handlers=72;
global sa_count=80;
global sa_head=88;
global sa_data=96;
global sa_drain=104;
global sa_reset=112;
global sa_batch=120;
// Field record
global sa_type=40;
global sa_default=48;
global sa_public=56;
global sa_storage=64;
// Message and handler records
global sa_args=40;
global sa_arity=48;
global sa_reply=56;
global sa_body=64;
global sa_signature=72;
global sa_call=80;
global sa_post=88;

fn sa_begin() {
    sa_actors=0;sa_messages=0;sa_actor=0;sa_bound=0;sa_helpers=0;sa_declarations=0;
    return 0;
}
fn sa_alloc(bytes) {
    let p=alloc(bytes);if p<0 {s_fail("frontend allocation failed");}return p;
}
fn sa_find(list,name,size) {
    while list {
        if s_equal(load64(list),load64(list+8),name,size) {return list;}
        list=load64(list+16);
    }return 0;
}
fn sa_node(bytes,next) {
    if sa_declarations>=16384 {s_fail("too many SetaScript actor declarations and members");}
    sa_declarations=sa_declarations+1;
    s_name();let p=sa_alloc(bytes);
    store64(p,ir_source+s_start);store64(p+8,s_size);store64(p+16,next);
    store64(p+24,s_file_index);store64(p+32,s_start);return p;
}
fn sa_location(p) {s_file(load64(p+24));s_start=load64(p+32);return 0;}
fn sa_identity(name,size) {return s_equal(name,size,"id",2) || s_equal(name,size,"self",4);}
fn sa_intern() {
    s_name();let a=sa_find(sa_actors,ir_source+s_start,s_size);
    if !a {
        if sa_bound {s_fail("unknown SetaScript actor");}
        a=sa_node(128,sa_actors);sa_actors=a;
    }
    return a;
}
fn sa_handle_type() {
    s_next();s_expect(60);let a=0;
    if sa_actor && s_is("Self") {a=sa_actor;}else {a=sa_intern();}
    s_next();
    // In "let x:Handle<A>=A" the lexer has already joined '>' and '='.
    if s_token==262 {s_token=61;s_start=s_start+1;s_size=1;}else {s_expect(62);}
    return a;
}
fn sa_state(a) {
    s_next();s_expect(123);
    while s_token!=125 {
        let visible=s_is("pub");if visible {s_next();}
        s_name();
        if sa_identity(ir_source+s_start,s_size) {s_fail("actor id and self are read-only");}
        if sa_find(load64(a+sa_fields),ir_source+s_start,s_size) {s_fail("duplicate actor state field");}
        let field=sa_node(72,load64(a+sa_fields));store64(a+sa_fields,field);s_next();
        let ty=0;let value=0;
        if s_token==58 {s_next();ty=s_type();if ty>2 {s_fail("actor state requires i32 or bool");}}
        if s_token==61 {
            s_next();if !ty {ty=1;if s_is("true") || s_is("false") {ty=2;}}
            value=s_initializer(ty);
        }else if !ty {s_fail("actor state requires a type or initializer");}
        store64(field+sa_type,ty);store64(field+sa_default,value);store64(field+sa_public,visible);
        if s_token==44 {s_next();}else {s_semicolon();}
    }
    s_next();return 0;
}
// Handler types may be omitted. Names bind positionally to the declaration,
// which may occur in a later file. Keep its names for named send arguments.
fn sa_message(a) {
    s_next();s_name();let list=sa_messages;if a {list=load64(a+sa_local_messages);}
    if s_is("spawned") || s_is("despawning") {s_fail("reserved SetaScript lifecycle event");}
    if sa_find(list,ir_source+s_start,s_size) {s_fail("duplicate SetaScript message");}
    let m=sa_node(64,list);if a {store64(a+sa_local_messages,m);}else {sa_messages=m;}
    s_next();s_parameters(m+sa_args,1);
    if s_token==270 {s_next();store64(m+sa_reply,s_type());}
    s_semicolon();return 0;
}
fn sa_handler(a) {
    s_next();s_name();
    if sa_find(load64(a+sa_handlers),ir_source+s_start,s_size) {s_fail("duplicate SetaScript handler");}
    let h=sa_node(96,load64(a+sa_handlers));store64(a+sa_handlers,h);
    s_next();s_parameters(h+sa_args,2);store64(h+sa_body,s_start);return s_skip_body();
}
fn sa_definition() {
    s_next();let a=sa_intern();
    if load64(a+sa_span) {s_fail("duplicate SetaScript actor");}
    // Replace a forward reference's location with the definition.
    store64(a+24,s_file_index);store64(a+32,s_start);sa_actor=a;
    s_next();let span=1;let capacity=16;
    if s_token==91 {s_next();span=s_literal();s_expect(93);}
    if span<1 || span>16777216 {s_fail("invalid SetaScript actor count");}
    if s_is("inbox") {s_next();capacity=s_literal();}
    if capacity<1 || capacity>1000000 {s_fail("invalid SetaScript inbox capacity");}
    store64(a+sa_span,span);store64(a+sa_capacity,capacity);s_expect(123);
    while s_token!=125 {
        if s_is("state") {sa_state(a);}
        else if s_is("message") {sa_message(a);}
        else if s_is("on") {sa_handler(a);}
        else {s_fail("expected actor state, message or on handler");}
    }
    s_next();sa_actor=0;return 0;
}

// Generated functions come after every source function. Their symbols must be
// valid FIR names, but are deliberately absent from the source lookup table.
fn sa_helper(a,h,kind,arity,reply) {
    if s_count>=ir_function_capacity {s_fail("too many SetaScript functions (maximum 16384)");}
    let name=sa_alloc(18);let i=0;
    while i<13 {store8(name+i,load8("__seta_actor_"+i));i=i+1;}
    let n=s_count;i=18;while i>13 {i=i-1;store8(name+i,48+n%10);n=n/10;}
    if s_find_function(name,18)>=0 {s_fail("reserved SetaScript actor function name");}
    let f=s_functions+s_count*64;
    store64(f,name);store64(f+8,18);store64(f+24,arity);store64(f+32,reply);
    let helper=sa_helpers+(s_count-sa_first)*24;
    store64(helper,a);store64(helper+8,h);store64(helper+16,kind);
    s_count=s_count+1;return s_count-1;
}
fn sa_link(a,h) {
    sa_location(h);
    if s_equal(load64(h),load64(h+8),"spawned",7) || s_equal(load64(h),load64(h+8),"despawning",10) {
        if load64(h+sa_arity) {s_fail("actor lifecycle handlers take no arguments");}
        store64(h+sa_call,sa_helper(a,h,1,1,0));return 0;
    }
    let m=sa_find(load64(a+sa_local_messages),load64(h),load64(h+8));
    if !m {m=sa_find(sa_messages,load64(h),load64(h+8));}
    if !m {s_fail("unknown SetaScript message in on handler");}
    store64(h+sa_signature,m);
    let count=load64(m+sa_arity);
    if count!=load64(h+sa_arity) {s_fail("wrong SetaScript handler argument count");}
    let i=0;while i<count {
        let p=load64(h+sa_args)+i*32;
        let ty=load64(load64(m+sa_args)+i*32+16);
        if load64(p+16) && load64(p+16)!=ty {s_fail("SetaScript handler parameter type mismatch");}
        store64(p+16,ty);i=i+1;
    }
    let reply=load64(m+sa_reply);
    store64(h+sa_call,sa_helper(a,h,1,count+1,reply));
    if !reply {store64(h+sa_post,sa_helper(a,h,2,count+1,2));}
    return 0;
}
// Return a packed checked-array operand, shared by every FIR consumer.
fn sa_array(span,value) {
    if span>16777216-ir_state_count {s_fail("SetaScript actor storage exceeds IR state limit");}
    let base=ir_state_count;let i=0;
    while i<span {ir_state_word(value);i=i+1;}
    return (span<<32)|base;
}
fn sa_bind() {
    sa_first=s_count;sa_bound=1;if !sa_actors {return 0;}
    sa_helpers=sa_alloc((ir_function_capacity-s_count)*24+8);
    let max_span=0;let a=sa_actors;
    while a {
        sa_location(a);let span=load64(a+sa_span);
        if !span {s_fail("unknown SetaScript actor");}
        if span>max_span {max_span=span;}
        let field=load64(a+sa_fields);
        while field {
            store64(field+sa_storage,sa_array(span,load64(field+sa_default)));
            field=load64(field+16);
        }
        let h=load64(a+sa_handlers);let width=0;
        while h {
            sa_link(a,h);
            if load64(h+sa_post) && width<=load64(h+sa_arity) {width=1+load64(h+sa_arity);}
            h=load64(h+16);
        }
        sa_location(a);
        if width {
            let slots=span*load64(a+sa_capacity);
            if slots>16777216 || slots*width+span*3>16777216-ir_state_count {s_fail("SetaScript inbox exceeds IR state limit");}
            store64(a+sa_count,sa_array(span,0));store64(a+sa_head,sa_array(span,0));
            store64(a+sa_batch,sa_array(span,0));
            // One tag column, then columns for the widest message payload.
            store64(a+sa_data,sa_array(slots,0));
            if width>1 {sa_array(slots*(width-1),0);}
            store64(a+sa_drain,sa_helper(a,0,3,1,1));
        }
        store64(a+sa_reset,sa_helper(a,0,4,1,1));a=load64(a+16);
    }
    // A checked identity lookup validates even an unused handle. The same
    // table serves every pool, with the size encoded in each read.
    if max_span>16777216-ir_state_count {s_fail("SetaScript actor storage exceeds IR state limit");}
    sa_indices=ir_state_count;let i=0;while i<max_span {ir_state_word(i);i=i+1;}
    return 0;
}

// A receiver is a singleton, an indexed pool, self or a typed local. Values
// carry only the checked slot number at run time, never an address or pointer.
fn sa_receiver(name,size) {
    if sa_actor && s_equal(name,size,"self",4) {ir_emit(3,0);return sa_actor;}
    let local=s_find_local(name,size);
    if local>=0 {
        let slot=load64(s_locals+local*32+16);let ty=load64(s_types+slot*8);
        if ty<=2 {return 0;}ir_emit(3,slot);return ty;
    }
    let a=sa_find(sa_actors,name,size);if !a {return 0;}
    let span=load64(a+sa_span);
    if s_token==91 {
        s_next();s_require(s_expression(1),1);s_expect(93);
        ir_emit(21,(span<<32)|sa_indices);
    }else {
        if span!=1 {s_fail("actor pool requires an index");}
        ir_emit(1,0);
    }
    return a;
}
fn sa_assign(name,size,op) {
    if sa_identity(name,size) {s_fail("actor id and self are read-only");}
    let field=sa_find(load64(sa_actor+sa_fields),name,size);
    if !field {s_fail("unknown actor field or assignment local");}
    ir_emit(3,0);ir_emit(2,0);
    return s_assignment(load64(field+sa_storage),load64(field+sa_type),op,22);
}
fn sa_argument_name(m) {
    if s_token!=256 {return -1;}
    let start=s_start;let size=s_size;s_next();
    if s_token!=58 {s_pos=start;s_next();return -1;}
    let i=0;while i<load64(m+sa_arity) {
        let p=load64(m+sa_args)+i*32;
        if s_equal(load64(p),load64(p+8),ir_source+start,size) {s_next();return i;}
        i=i+1;
    }
    s_start=start;s_fail("unknown named argument to SetaScript message");return -1;
}
fn sa_arguments(m) {
    let count=load64(m+sa_arity);let used=0;let seen=0;let base=s_slots;
    s_expect(40);
    while s_token!=41 {
        if used>=count {s_fail("wrong SetaScript message argument count");}
        let index=sa_argument_name(m);
        if !used && index>=0 {
            if s_slots+count>4096 {s_fail("too many SetaScript locals");}
            seen=sa_alloc(count*8);s_slots=s_slots+count;
        }
        if seen {
            if index<0 {s_fail("cannot mix named and positional message arguments");}
            if load64(seen+index*8) {s_fail("duplicate named argument to SetaScript message");}
            store64(seen+index*8,1);
        }else {
            if index>=0 {s_fail("cannot mix named and positional message arguments");}
            index=used;
        }
        s_require(s_expression(1),load64(load64(m+sa_args)+index*32+16));
        if seen {ir_emit(4,base+index);}else {ir_emit(2,0);}
        used=used+1;if s_token!=41 {s_expect(44);}
    }
    if used!=count {s_fail("wrong SetaScript message argument count");}
    s_next();
    // Evaluate in source order but pass named arguments in declaration order.
    if seen {let i=0;while i<count {ir_emit(3,base+i);ir_emit(2,0);i=i+1;}}
    return 0;
}
fn sa_send(request) {
    s_name();let name=ir_source+s_start;let size=s_size;s_next();
    let a=sa_receiver(name,size);
    if !a {s_fail("expected SetaScript actor receiver");}
    ir_emit(2,0);s_expect(46);s_name();
    let h=sa_find(load64(a+sa_handlers),ir_source+s_start,s_size);
    if !h {s_fail("actor has no handler for this message");}
    if !load64(h+sa_signature) {s_fail("use spawn or despawn for actor lifecycle events");}
    let m=load64(h+sa_signature);let reply=load64(m+sa_reply);
    if request && !reply {s_fail("one-way message requires send");}
    if !request && reply {s_fail("message with a reply requires ask");}
    s_next();sa_arguments(m);
    if request {ir_emit(8,load64(h+sa_call));return reply;}
    ir_emit(8,load64(h+sa_post));return 2;
}
fn sa_operation(name,size) {
    let pending=s_equal(name,size,"pending",7);let deliver=s_equal(name,size,"deliver",7);
    let spawn=s_equal(name,size,"spawn",5);let despawn=s_equal(name,size,"despawn",7);
    if !pending && !deliver && !spawn && !despawn && !s_equal(name,size,"reset",5) {return 0;}
    s_next();let a=s_expression(1);if a<=2 {s_fail("expected SetaScript actor handle");}s_expect(41);
    if !pending && !deliver {
        // Slots are static. Only the scheduler decides when a lifetime starts
        // or ends. A plain reset runs neither callback.
        let hook=0;
        if spawn {hook=sa_find(load64(a+sa_handlers),"spawned",7);}
        if despawn {hook=sa_find(load64(a+sa_handlers),"despawning",10);}
        ir_emit(2,0);
        if hook && despawn {ir_emit(2,0);ir_emit(8,load64(hook+sa_call));}
        ir_emit(8,load64(a+sa_reset));
        if hook && spawn {ir_emit(2,0);ir_emit(8,load64(hook+sa_call));}
        ir_emit(1,0);
    }
    else if !load64(a+sa_count) {ir_emit(1,0);}
    else if pending {ir_emit(21,load64(a+sa_count));}
    else {ir_emit(2,0);ir_emit(8,load64(a+sa_drain));}
    return 1;
}
// Actor words are contextual. Legacy function calls and ordinary locals
// named send, ask, pending, deliver or reset retain their normal meaning.
fn sa_prefix(name,size) {
    if s_token==40 {
        if s_find_function(name,size)>=0 {return 0;}
        return sa_operation(name,size);
    }
    if s_token==256 && s_find_local(name,size)<0 {
        if s_equal(name,size,"send",4) {return sa_send(0);}
        if s_equal(name,size,"ask",3) {return sa_send(1);}
    }
    if sa_actor {
        if s_equal(name,size,"id",2) {ir_emit(3,0);return 1;}
        if s_find_local(name,size)<0 {
            let field=sa_find(load64(sa_actor+sa_fields),name,size);
            if field {ir_emit(3,0);ir_emit(21,load64(field+sa_storage));return load64(field+sa_type);}
        }
    }
    let a=sa_receiver(name,size);if !a || s_token!=46 {return a;}
    s_next();s_name();let field=sa_find(load64(a+sa_fields),ir_source+s_start,s_size);
    if !field {s_fail("unknown actor state field");}
    if !load64(field+sa_public) && !(sa_actor==a && s_equal(name,size,"self",4)) {s_fail("private actor state field");}
    s_next();if s_token==61 || (s_token>=272 && s_token<=275) {s_fail("write actor state only in its own handler");}
    ir_emit(21,load64(field+sa_storage));return load64(field+sa_type);
}

// FIR emission. All helpers take the receiver in slot 0. Queue sizes and
// offsets are checked at compile time. IR 21/22 check every dynamic access.
fn sa_read(column) {ir_emit(3,0);ir_emit(21,column);return 0;}
fn sa_push_id() {ir_emit(3,0);ir_emit(2,0);return 0;}
fn sa_binary(op,value) {ir_emit(2,0);ir_emit(1,value);ir_emit(7,op);return 0;}
fn sa_put(column,value) {sa_push_id();ir_emit(1,value);ir_emit(22,column);return 0;}
fn sa_add(column,delta) {
    sa_push_id();ir_emit(21,column);sa_binary(43,delta);ir_emit(22,column);return 0;
}
fn sa_payload(a,i) {
    let data=load64(a+sa_data);return data+(data>>32)*i;
}
fn sa_queue_slot(a,tail) {
    let cap=load64(a+sa_capacity);
    ir_emit(3,0);if cap==1 {return 0;}
    sa_binary(42,cap);ir_emit(2,0);sa_read(load64(a+sa_head));
    if tail {
        ir_emit(2,0);sa_read(load64(a+sa_count));ir_emit(7,43);sa_binary(37,cap);
    }
    ir_emit(7,43);return 0;
}
fn sa_enqueue(a,h) {
    let count=load64(a+sa_count);let slot=1+load64(h+sa_arity);
    sa_read(count);sa_binary(60,load64(a+sa_capacity));let full=ir_emit(11,0);
    sa_queue_slot(a,1);ir_emit(4,slot);
    let i=0;while i<slot {
        ir_emit(3,slot);ir_emit(2,0);
        if !i {ir_emit(1,load64(h+sa_call));}else {ir_emit(3,i);}
        ir_emit(22,sa_payload(a,i));i=i+1;
    }
    sa_add(count,1);ir_emit(1,1);ir_emit(9,0);
    ir_patch(full,ir_code_size);ir_emit(1,0);ir_emit(9,0);return slot+1;
}
fn sa_dispatch(a,h) {
    ir_emit(3,3);sa_binary(259,load64(h+sa_call));let skip=ir_emit(11,0);
    sa_push_id();let i=1;
    while i<=load64(h+sa_arity) {
        ir_emit(3,2);ir_emit(21,sa_payload(a,i));ir_emit(2,0);i=i+1;
    }
    ir_emit(8,load64(h+sa_call));ir_patch(skip,ir_code_size);return 0;
}
// batch is zero when idle, otherwise one plus the number still to deliver.
// Pop before invoking the handler. A message sent by that handler can reuse
// the slot, but waits for the next round. Reset cancels the rest of a batch.
fn sa_deliver(a) {
    let count=load64(a+sa_count);let head=load64(a+sa_head);
    let batch=load64(a+sa_batch);let cap=load64(a+sa_capacity);
    ir_emit(1,0);ir_emit(4,1);sa_read(batch);let busy=ir_emit(12,0);
    sa_push_id();sa_read(count);sa_binary(43,1);ir_emit(22,batch);
    let loop=ir_code_size;
    sa_read(batch);sa_binary(62,1);let done=ir_emit(11,0);
    sa_queue_slot(a,0);ir_emit(4,2);ir_emit(21,load64(a+sa_data));ir_emit(4,3);
    if cap>1 {
        sa_push_id();ir_emit(21,head);sa_binary(43,1);sa_binary(37,cap);ir_emit(22,head);
    }
    sa_add(count,-1);sa_add(batch,-1);
    let h=load64(a+sa_handlers);
    while h {if load64(h+sa_post) {sa_dispatch(a,h);}h=load64(h+16);}
    ir_emit(3,1);sa_binary(43,1);ir_emit(4,1);ir_emit(10,loop);
    ir_patch(done,ir_code_size);sa_put(batch,0);ir_patch(busy,ir_code_size);
    ir_emit(3,1);ir_emit(9,0);return 4;
}
fn sa_clear(a) {
    let field=load64(a+sa_fields);
    while field {
        sa_put(load64(field+sa_storage),load64(field+sa_default));field=load64(field+16);
    }
    if load64(a+sa_count) {
        sa_put(load64(a+sa_count),0);sa_put(load64(a+sa_head),0);sa_put(load64(a+sa_batch),0);
    }
    ir_emit(3,0);ir_emit(9,0);return 1;
}
fn sa_emit_handler(a,h,reply) {
    sa_location(h);s_pos=load64(h+sa_body);s_next();sa_actor=a;
    s_bind_parameters(load64(h+sa_args),load64(h+sa_arity),1);
    if !s_block() && reply {s_fail("SetaScript handler must return on every path");}
    ir_emit(1,0);ir_emit(9,0);sa_actor=0;return s_slots;
}
fn sa_emit() {
    let helper=sa_helpers+(s_current-sa_first)*24;
    let a=load64(helper);let h=load64(helper+8);let kind=load64(helper+16);
    let f=s_functions+s_current*64;let slots=0;
    sa_location(a);ir_begin(load64(f),load64(f+8),load64(f+24));
    if kind==1 {slots=sa_emit_handler(a,h,load64(f+32));}
    else if kind==2 {slots=sa_enqueue(a,h);}
    else if kind==3 {slots=sa_deliver(a);}
    else {slots=sa_clear(a);}
    return ir_end(slots);
}
