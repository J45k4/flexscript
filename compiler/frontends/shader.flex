import "../backends/shaders.flex";
// Typed SetaScript shader frontend. Both text backends consume the same AST;
// shader arithmetic is explicitly i32/u32/f32, separate from CPU word FIR.
global shader_target=0; // 1: desktop GLSL 450, 2: WGSL, 3: WebGL2 GLSL ES300
global sg_stage=0; // 1 vertex, 2 fragment, 3 compute
global sg_work=0;
global sg_decls=0;
global sg_decl_count=0;
global sg_functions=0;
global sg_function_count=0;
global sg_current=0;
global sg_locals=0;
global sg_local_count=0;
global sg_local_id=0;
global sg_depth=0;
global sg_loop_depth=0;
global sg_nesting=0;
global sg_nodes=0;
global sg_node_count=0;
global sg_edges=0;
global sg_output=0;
global sg_output_size=0;
global sg_entry=-1;
global sg_structs=0;
global sg_struct_count=0;

// Types: i32/bool/u32/f32=1..4; float/signed/unsigned vectors=5..13;
// mat4f=14, void=15, textures=16..18/21, mat2f/3f=19..20, structs=100+index.
// Fixed arrays encode count*256+element. Storage buffer references add 32
// until indexed. Struct records (64 bytes): name, length, fields, count,
// portable size (0 when it contains bool). Fields (32 bytes): name, length,
// type, offset. Host-shareable structs use one std140-compatible layout on
// every target; WGSL members receive explicit @size padding to match it.
// Declaration records (64 bytes): name, length, type, kind, slot, builtin, GL unit.
// Function records (64 bytes): name, length, return type, parameters, count,
// source offset, body AST. Locals (48 bytes): name, length, type, ID,
// read-only flag, depth. Nodes (64 bytes): kind, type, a, b, c, source offset,
// guaranteed-return flag, next; loop nodes use source offset for their body.
fn sg_type_word(ty) {
    if ty==1 {return "i32";}if ty==2 {return "bool";}if ty==3 {return "u32";}if ty==4 {return "f32";}
    if ty==5 {return "vec2f";}if ty==6 {return "vec3f";}if ty==7 {return "vec4f";}
    if ty==8 {return "vec2i";}if ty==9 {return "vec3i";}if ty==10 {return "vec4i";}
    if ty==11 {return "vec2u";}if ty==12 {return "vec3u";}if ty==13 {return "vec4u";}
    if ty==14 {return "mat4f";}if ty==15 {return "void";}if ty==19 {return "mat2f";}if ty==20 {return "mat3f";}
    if ty==16 {return "texture2d";}if ty==17 {return "depth_texture";}if ty==18 {return "texture_cube";}if ty==21 {return "texture3d";}
    s_fail("invalid shader type");return "";
}
fn sg_type_id() {
    let i=1;while i<=21 {if s_is(sg_type_word(i)) {return i;}i=i+1;}
    i=sg_find(sg_structs,sg_struct_count,64,ir_source+s_start,s_size);if i>=0 {return 100+i;}return 0;
}
fn sg_is_struct(ty) {return ty>=100 && ty<132;}
fn sg_struct(ty) {return sg_structs+(ty-100)*64;}
fn sg_is_ref(ty) {return (ty>32 && ty<=48) || (ty>=132 && ty<164);}
fn sg_texture(ty) {return (ty>=16 && ty<=18) || ty==21;}
fn sg_matrix(ty) {if ty==14 {return 4;}if ty==19 {return 2;}if ty==20 {return 3;}return 0;}
fn sg_round(value,align) {return (value+align-1)/align*align;}
fn sg_shareable(ty) {
    if sg_is_struct(ty) {return load64(sg_struct(ty)+32)>0;}
    // mat2 columns have different strides in std140 and WGSL.
    if ty>=256 {return sg_shareable(ty%256) && sg_align(ty%256)==16;}
    return ty==14 || ty==20 || (sg_numeric(ty) && sg_scalar(ty)!=2);
}
fn sg_align(ty) {let width=sg_width(ty);if width==1 {return 4;}if width==2 {return 8;}return 16;}
fn sg_size(ty) {
    if ty>=256 {return (ty/256)*sg_round(sg_size(ty%256),16);}
    if sg_is_struct(ty) {return load64(sg_struct(ty)+32);}
    if sg_matrix(ty) {return 16*sg_matrix(ty);}
    return sg_width(ty)*4;
}
fn sg_type() {
    if s_is("array") {
        s_next();s_expect(60);let element=sg_type_id();
        if !sg_numeric(element) && !sg_matrix(element) && !sg_is_struct(element) && element!=2 {s_fail("invalid shader array element type");}
        s_next();s_expect(44);let count=s_literal();s_expect(62);
        if count<1 || count>4096 || sg_round(sg_size(element),16)>65536/count {s_fail("shader array size out of range");}
        return count*256+element;
    }
    let ty=sg_type_id();if !ty {s_fail("unsupported shader type");}s_next();return ty;
}
fn sg_width(ty) {if ty>=5 && ty<=13 {return 2+(ty-5)%3;}if ty>=1 && ty<=4 {return 1;}return 0;}
fn sg_scalar(ty) {if ty>=5 && ty<=7 {return 4;}if ty>=8 && ty<=10 {return 1;}if ty>=11 && ty<=13 {return 3;}return ty;}
fn sg_vector(scalar,width) {if width==1 {return scalar;}if scalar==4 {return width+3;}if scalar==1 {return width+6;}return width+9;}
fn sg_numeric(ty) {let scalar=sg_scalar(ty);return sg_width(ty)>0 && (scalar==1 || scalar==3 || scalar==4);}
fn sg_find(table,count,stride,name,size) {
    let i=0;while i<count {let p=table+i*stride;if s_equal(name,size,load64(p),load64(p+8)) {return i;}i=i+1;}return -1;
}
fn sg_name() {
    s_name();
    if sg_type_id() || s_is("array") || s_is("break") || s_is("continue") || s_is("discard") ||
       s_is("shader") || (!sg_pipeline && (s_is("input") || s_is("output") || s_is("texture"))) ||
       s_is("uniform") || s_is("buffer") || s_is("struct") {s_fail("reserved shader name");}
    return 0;
}
fn sg_node(kind,ty,a,b,c) {
    if sg_node_count>=65536 {s_fail("shader AST exceeds 65536 nodes");}
    let n=sg_nodes+sg_node_count*64;sg_node_count=sg_node_count+1;
    store64(n,kind);store64(n+8,ty);store64(n+16,a);store64(n+24,b);store64(n+32,c);store64(n+40,s_start);return n;
}
fn sg_require(a,b) {if a!=b {s_fail("shader type mismatch");}return 0;}
fn sg_local(name,size,ty,readonly) {
    if sg_local_count>=1024 || sg_local_id>=4096 {s_fail("too many shader locals");}
    let i=sg_local_count-1;while i>=0 && load64(sg_locals+i*48+40)==sg_depth {
        if s_equal(name,size,load64(sg_locals+i*48),load64(sg_locals+i*48+8)) {s_fail("duplicate shader local");}i=i-1;
    }
    let id=sg_local_id;sg_local_id=id+1;let p=sg_locals+sg_local_count*48;sg_local_count=sg_local_count+1;
    store64(p,name);store64(p+8,size);store64(p+16,ty);store64(p+24,id);store64(p+32,readonly);store64(p+40,sg_depth);return id;
}
fn sg_lookup(name,size) {
    let i=sg_local_count-1;while i>=0 {let p=sg_locals+i*48;if s_equal(name,size,load64(p),load64(p+8)) {return sg_node(2,load64(p+16),load64(p+24),load64(p+32),0);}i=i-1;}
    i=sg_find(sg_decls,sg_decl_count,64,name,size);if i<0 {s_fail("unknown shader value");}
    let p=sg_decls+i*64;let ty=load64(p+16);if load64(p+24)==4 || load64(p+24)==5 {ty=ty+32;}
    return sg_node(3,ty,i,load64(p+24)!=2 && load64(p+24)!=5,0);
}
// Builtins use backend-independent IDs; arbitrary host calls are never emitted.
fn sg_builtin(name,size) {
    if s_equal(name,size,"sin",3) {return 1;}if s_equal(name,size,"cos",3) {return 2;}
    if s_equal(name,size,"abs",3) {return 3;}if s_equal(name,size,"sqrt",4) {return 4;}
    if s_equal(name,size,"floor",5) {return 5;}if s_equal(name,size,"ceil",4) {return 6;}
    if s_equal(name,size,"fract",5) {return 7;}if s_equal(name,size,"normalize",9) {return 8;}
    if s_equal(name,size,"length",6) {return 9;}if s_equal(name,size,"dot",3) {return 10;}
    if s_equal(name,size,"cross",5) {return 11;}if s_equal(name,size,"min",3) {return 12;}
    if s_equal(name,size,"max",3) {return 13;}if s_equal(name,size,"clamp",5) {return 14;}
    if s_equal(name,size,"mix",3) {return 15;}if s_equal(name,size,"pow",3) {return 16;}
    if s_equal(name,size,"sample",6) {return 17;}if s_equal(name,size,"sample_level",12) {return 18;}
    if s_equal(name,size,"array_length",12) {return 19;}
    if s_equal(name,size,"sample_compare",14) {return 20;}
    if s_equal(name,size,"dpdx",4) {return 21;}if s_equal(name,size,"dpdy",4) {return 22;}
    if s_equal(name,size,"fwidth",6) {return 23;}if s_equal(name,size,"sample_grad",11) {return 24;}
    if s_equal(name,size,"texture_size",12) {return 25;}
    if s_equal(name,size,"bitcast_u32",11) {return 26;}if s_equal(name,size,"bitcast_f32",11) {return 27;}
    if s_equal(name,size,"step",4) {return 28;}if s_equal(name,size,"smoothstep",10) {return 29;}
    if s_equal(name,size,"sign",4) {return 30;}if s_equal(name,size,"round",5) {return 31;}
    if s_equal(name,size,"exp",3) {return 32;}if s_equal(name,size,"inversesqrt",11) {return 33;}
    if s_equal(name,size,"acos",4) {return 34;}if s_equal(name,size,"atan",4) {return 35;}
    if s_equal(name,size,"atan2",5) {return 36;}if s_equal(name,size,"reflect",7) {return 37;}
    if s_equal(name,size,"distance",8) {return 38;}if s_equal(name,size,"transpose",9) {return 39;}
    if s_equal(name,size,"mod",3) {return 40;}if s_equal(name,size,"select",6) {return 41;}
    if s_equal(name,size,"sample_compare_level",20) {return 42;}
    if s_equal(name,size,"log",3) {return 43;}
    if s_equal(name,size,"log2",4) {return 44;}
    if s_equal(name,size,"exp2",4) {return 45;}
    if s_equal(name,size,"texture_load",12) {return 46;}
    if s_equal(name,size,"origin_top_left",15) {return 47;}
    return 0;
}
fn sg_arg_type(args,i) {return load64(load64(args+i*8)+8);}
// Compare decimal literals to the exact finite f32 maximum without depending
// on the host's floating point parser or changing CPU word arithmetic.
fn sg_float_literal(text,size) {
    let digits=alloc(39);let i=0;while i<39 {store8(digits+i,48);i=i+1;}
    let at=0;let count=0;let whole=0;let first=-1;let fraction=0;let beyond=0;
    while at<size && load8(text+at)!=101 && load8(text+at)!=69 {
        let c=load8(text+at);
        if c==46 {fraction=1;}else {
            if !fraction {whole=whole+1;}if first<0 && c!=48 {first=count;}
            if first>=0 {let offset=count-first;if offset<39 {store8(digits+offset,c);}else if c!=48 {beyond=1;}}
            count=count+1;
        }at=at+1;
    }
    let exponent=0;let sign=1;
    if at<size {at=at+1;if load8(text+at)==45 {sign=-1;at=at+1;}else if load8(text+at)==43 {at=at+1;}
        while at<size {exponent=exponent*10+load8(text+at)-48;at=at+1;}
    }
    if first<0 {return 0;}let order=whole-first-1+sign*exponent;
    if order>38 {s_fail("shader f32 literal out of range");}
    if order==38 {let maximum="340282346638528859811704183484516925440";i=0;
        while i<39 && load8(digits+i)==load8(maximum+i) {i=i+1;}
        if (i<39 && load8(digits+i)>load8(maximum+i)) || (i==39 && beyond) {s_fail("shader f32 literal out of range");}
    }return 0;
}
// Insert explicit splats for GLSL scalar overloads that WGSL lacks.
fn sg_splat(value,ty) {
    if load64(value+8)==ty {return value;}
    sg_require(load64(value+8),sg_scalar(ty));
    let args=alloc(8);store64(args,value);return sg_node(6,ty,args,1,0);
}
fn sg_call_type(id,args,count) {
    let expected=1;
    if id==10 || id==11 || id==12 || id==13 || id==16 || id==17 || id==25 || id==28 ||
       id==36 || id==37 || id==38 || id==40 {expected=2;}
    if id==14 || id==15 || id==18 || id==20 || id==29 || id==41 || id==42 || id==46 {expected=3;}
    if id==47 {expected=0;}
    if id==24 {expected=4;}
    if count!=expected {s_fail("wrong shader builtin argument count");}
    if id==47 {return 2;}
    let ty=sg_arg_type(args,0);let scalar=sg_scalar(ty);
    if id==46 {
        if ty!=16 && ty!=21 {s_fail("texture_load requires a 2D or 3D texture");}
        let coord=8;if ty==21 {coord=9;}
        sg_require(sg_arg_type(args,1),coord);sg_require(sg_arg_type(args,2),1);return 7;
    }
    if id==17 || id==18 || id==24 {
        if ty!=16 && ty!=18 && ty!=21 {s_fail("sample requires a declared texture");}
        let coord=5;if ty==18 || ty==21 {coord=6;}sg_require(sg_arg_type(args,1),coord);
        if id==18 {sg_require(sg_arg_type(args,2),4);}
        else if id==24 {sg_require(sg_arg_type(args,2),coord);sg_require(sg_arg_type(args,3),coord);}
        else if sg_stage!=2 {s_fail("implicit texture sampling requires fragment stage; use sample_level");}
        return 7;
    }
    if id==25 {
        if !sg_texture(ty) {s_fail("texture_size requires a texture");}
        sg_require(sg_arg_type(args,1),1);if ty==21 {return 9;}return 8;
    }
    if id==20 || id==42 {
        if ty!=17 {s_fail("sample_compare requires a declared depth_texture");}
        sg_require(sg_arg_type(args,1),5);sg_require(sg_arg_type(args,2),4);
        if id==20 && sg_stage!=2 {s_fail("sample_compare requires fragment stage");}return 4;
    }
    if id==19 {
        if ty>=256 {return 3;}
        if !sg_is_ref(ty) {s_fail("array_length requires a buffer or fixed array");}return 3;
    }
    if id==39 {if !sg_matrix(ty) {s_fail("transpose requires a matrix");}return ty;}
    if id==41 {
        if !sg_numeric(ty) && ty!=2 {s_fail("select requires scalar or vector values");}
        sg_require(sg_arg_type(args,1),ty);sg_require(sg_arg_type(args,2),2);return ty;
    }
    if id==28 || id==29 {
        ty=sg_arg_type(args,count-1);scalar=sg_scalar(ty);
        if scalar!=4 {s_fail("step requires f32 values");}
        let j=0;while j<count-1 {store64(args+j*8,sg_splat(load64(args+j*8),ty));j=j+1;}
    }
    if !sg_numeric(ty) {s_fail("shader builtin requires numeric values");}
    if id==26 {sg_require(scalar,4);return sg_vector(3,sg_width(ty));}
    if id==27 {sg_require(scalar,3);return sg_vector(4,sg_width(ty));}
    if id>=21 && id<=23 && sg_stage!=2 {s_fail("shader derivatives require fragment stage");}
    if id!=3 && id!=12 && id!=13 && id!=14 && id!=30 && scalar!=4 {s_fail("shader builtin requires f32 values");}
    if (id==3 || id==30) && scalar==3 {s_fail("abs and sign require signed or floating values");}
    if id==8 || id==9 || id==10 || id==37 {if sg_width(ty)<2 {s_fail("shader builtin requires a vector");}}
    if id==11 {sg_require(ty,6);}if id==9 {return 4;}
    let i=1;while i<count {
        if id==12 || id==13 || id==14 || id==40 {
            store64(args+i*8,sg_splat(load64(args+i*8),ty));
        }else if id!=15 || i!=2 || sg_arg_type(args,i)!=4 {sg_require(sg_arg_type(args,i),ty);}
        i=i+1;
    }
    if id==10 || id==38 {return 4;}return ty;
}
fn sg_prefix() {
    let n=0;
    if s_token==257 || s_token==258 || s_token==276 {
        let ty=1;if s_token==258 {ty=4;}if s_token==276 {ty=3;}
        if ty==1 && s_value>2147483647 {s_fail("shader i32 literal out of range");}
        if ty==3 && s_value>4294967295 {s_fail("shader u32 literal out of range");}
        if ty==4 {sg_float_literal(ir_source+s_start,s_size);}
        n=sg_node(1,ty,ir_source+s_start,s_size,s_value);s_next();
    }else if s_is("true") || s_is("false") {n=sg_node(1,2,ir_source+s_start,s_size,0);s_next();}
    else if s_token==45 || s_token==33 || s_token==126 {
        let op=s_token;s_next();
        if op==45 && s_token==257 && s_value==2147483648 {n=sg_node(12,1,0,0,0);s_next();}
        else {let value=sg_expression(11);let ty=load64(value+8);
            if op==33 {sg_require(ty,2);}
            else if op==45 {
                if !sg_matrix(ty) && (!sg_numeric(ty) || sg_scalar(ty)==3) {s_fail("invalid shader unary operand");}
            }else if !sg_numeric(ty) || sg_scalar(ty)==4 {s_fail("invalid shader unary operand");}
            n=sg_node(4,ty,op,value,0);
        }
    }else if s_token==40 {s_next();n=sg_expression(1);s_expect(41);}
    else if s_token==256 {
        let name=ir_source+s_start;let size=s_size;let ctor=sg_type_id();if s_is("array") {ctor=sg_type();}else {s_next();}
        if s_token==40 {
            s_next();let limit=16;if ctor>=256 {limit=ctor/256;}
            let args=alloc(limit*8);let count=0;
            let more=s_token!=41;
            while more {
                if count==limit {s_fail("too many shader arguments");}
                store64(args+count*8,sg_expression(1));count=count+1;
                if s_token==44 {s_next();}else {more=0;}
            }
            s_expect(41);
            if ctor {
                if !count || ctor==15 || sg_texture(ctor) {s_fail("invalid shader constructor");}let width=sg_width(ctor);let scalar=sg_scalar(ctor);
                if ctor>=256 {
                    if count!=ctor/256 {s_fail("shader array constructor requires every element");}
                    let i=0;while i<count {sg_require(sg_arg_type(args,i),ctor%256);i=i+1;}
                }else if sg_is_struct(ctor) {
                    let st=sg_struct(ctor);if count!=load64(st+24) {s_fail("shader struct constructor requires every field in order");}
                    let i=0;while i<count {sg_require(sg_arg_type(args,i),load64(load64(st+16)+i*32+16));i=i+1;}
                }else if sg_matrix(ctor) {
                    let dim=sg_matrix(ctor);let first=sg_arg_type(args,0);
                    if count==1 && sg_matrix(first)>dim {}
                    else {
                        let column=dim+3;if count==dim*dim {column=4;}
                        else if count!=dim {s_fail("matrix requires matching columns or scalar components");}
                        let i=0;while i<count {sg_require(sg_arg_type(args,i),column);i=i+1;}
                    }
                }else if count==1 && width>1 && sg_numeric(sg_arg_type(args,0)) && sg_width(sg_arg_type(args,0))==width {}
                else if width==1 {
                    if count!=1 || sg_width(sg_arg_type(args,0))!=1 {s_fail("scalar constructor requires one scalar");}
                    if (ctor==2 || sg_arg_type(args,0)==2) && ctor!=sg_arg_type(args,0) {s_fail("shader bool and numeric conversions require an explicit if");}
                }
                else {let total=0;let i=0;while i<count {let ty=sg_arg_type(args,i);if sg_scalar(ty)!=scalar {s_fail("shader vector constructor type mismatch");}total=total+sg_width(ty);i=i+1;}if !(count==1 && total==1) && total!=width {s_fail("shader vector constructor component count");}}
                n=sg_node(6,ctor,args,count,0);
            }else {
                let builtin=sg_builtin(name,size);if builtin {n=sg_node(7,sg_call_type(builtin,args,count),builtin,args,count);}
                else {let f=sg_find(sg_functions,sg_function_count,64,name,size);if f<0 {s_fail("unknown shader function; host calls are unavailable");}
                    let function=sg_functions+f*64;let params=load64(function+24);if count!=load64(function+32) {s_fail("wrong shader function argument count");}
                    let i=0;while i<count {sg_require(sg_arg_type(args,i),load64(params+i*24+16));i=i+1;}
                    store8(sg_edges+sg_current*128+f,1);n=sg_node(8,load64(function+16),f,args,count);
                }
            }
        }else {if ctor {s_fail("expected shader constructor");}n=sg_lookup(name,size);}
    }else {s_fail("expected shader expression");}
    while s_token==46 || s_token==91 {
        if s_token==91 {
            let base=load64(n+8);let limit=0;let element=0;
            if sg_is_ref(base) {element=base-32;}
            else if base>=256 {limit=base/256;element=base%256;}
            else if sg_matrix(base) {limit=sg_matrix(base);element=limit+3;}
            else if sg_width(base)>1 {limit=sg_width(base);element=sg_scalar(base);}
            else {s_fail("indexing requires an array, vector, matrix or storage buffer");}
            s_next();let index=sg_expression(1);let ty=load64(index+8);
            if ty!=1 && ty!=3 {s_fail("index must be i32 or u32");}
            if (limit && load64(index)==1 && load64(index+32)>=limit) ||
               (load64(index)==4 && load64(index+16)==45 && load64(load64(index+24))==1 && load64(load64(index+24)+32)>0) {
                s_fail("shader index out of bounds");
            }
            s_expect(93);n=sg_node(10,element,n,index,0);
        }else {
            s_next();if s_token!=256 {s_fail("expected shader vector component");}
            if sg_is_struct(load64(n+8)) {let st=sg_struct(load64(n+8));let f=sg_find(load64(st+16),load64(st+24),32,ir_source+s_start,s_size);
                if f<0 {s_fail("unknown shader struct field");}n=sg_node(11,load64(load64(st+16)+f*32+16),n,f,0);s_next();
            }else {let width=sg_width(load64(n+8));if width<2 || s_size<1 || s_size>4 {s_fail("invalid shader swizzle");}
            let bits=0;let i=0;let family=-1;while i<s_size {let c=load8(ir_source+s_start+i);let component=-1;let group=0;
                if c==120 || c==114 {component=0;}if c==121 || c==103 {component=1;}if c==122 || c==98 {component=2;}if c==119 || c==97 {component=3;}
                if c==114 || c==103 || c==98 || c==97 {group=1;}if component<0 || component>=width || (family>=0 && family!=group) {s_fail("invalid shader swizzle");}family=group;bits=bits|(component<<(i*2));i=i+1;
            }n=sg_node(9,sg_vector(sg_scalar(load64(n+8)),s_size),n,bits,s_size);s_next();
            }
        }
    }return n;
}
fn sg_expression(minimum) {
    sg_nesting=sg_nesting+1;if sg_nesting>128 {s_fail("shader expression nesting exceeds 128");}
    let left=sg_prefix();while s_priority(s_token)>=minimum {
        let op=s_token;let priority=s_priority(op);s_next();let right=sg_expression(priority+1);let ty=load64(left+8);let other=load64(right+8);let result=ty;
        if op==263 || op==264 {sg_require(ty,2);sg_require(other,2);}
        else if op==259 || op==260 || op==60 || op==62 || op==261 || op==262 {
            sg_require(other,ty);if sg_width(ty)!=1 {s_fail("shader comparison requires scalar operands");}if ty==2 && op!=259 && op!=260 {s_fail("ordered comparison requires numeric operands");}result=2;
        }else if op==42 && sg_matrix(ty) && (other==sg_matrix(ty)+3 || other==ty) {result=other;}
        else if op==42 && sg_matrix(other) && ty==sg_matrix(other)+3 {result=ty;}
        else if op==42 && sg_matrix(ty) && other==4 {result=ty;}
        else if op==42 && sg_matrix(other) && ty==4 {result=other;}
        else if (op==43 || op==45) && sg_matrix(ty) && other==ty {result=ty;}
        else if op==265 || op==266 {
            if !sg_numeric(ty) || sg_scalar(ty)==4 || !sg_numeric(other) || sg_scalar(other)==4 {s_fail("shader shifts require integers");}
            if load64(right)==1 {
                if load64(right+32)>31 {s_fail("shader shift count must be 0..31");}
                store64(right+8,3);
            }
            right=sg_splat(right,sg_vector(3,sg_width(ty)));
        }
        else {
            if !sg_numeric(ty) || !sg_numeric(other) {s_fail("shader arithmetic requires numeric values");}
            if sg_scalar(ty)==sg_scalar(other) && (sg_width(ty)==1 || sg_width(other)==1) {
                if sg_width(other)>1 {result=other;}
                if op!=42 {left=sg_splat(left,result);right=sg_splat(right,result);}
            }
            else {sg_require(other,ty);}
            if (op==37 || op==38 || op==124 || op==94) && sg_scalar(ty)==4 {s_fail("shader bit operations require integers");}
        }left=sg_node(5,result,op,left,right);
    }
    if minimum==1 && s_token==63 {s_fail("shader conditional expressions require if/else for now");}
    sg_nesting=sg_nesting-1;return left;
}
fn sg_assignable(n) {
    let kind=load64(n);
    if (kind==2 || kind==3) && !load64(n+24) {
        if sg_is_ref(load64(n+8)) {s_fail("buffer assignment requires an index");}
        return 1;
    }
    if kind==10 {
        let base=load64(n+16);
        if sg_is_ref(load64(base+8)) && !load64(base+24) {return 1;}
    }
    if kind==10 || kind==11 || (kind==9 && load64(n+32)==1) {return sg_assignable(load64(n+16));}
    s_fail("shader assignment target is read-only or not assignable");return 0;
}
fn sg_block() {
    sg_depth=sg_depth+1;if sg_depth>128 {s_fail("shader block nesting exceeds 128");}let before=sg_local_count;s_expect(123);let first=0;let last=0;let returned=0;
    while s_token!=125 {if !s_token {s_fail("unterminated shader block");}let n=sg_statement();if returned {s_fail("unreachable shader statement");}
        if !first {first=n;}else {store64(last+56,n);}last=n;returned=load64(n+48);
    }s_expect(125);sg_local_count=before;sg_depth=sg_depth-1;let block=sg_node(30,15,first,0,0);store64(block+48,returned);return block;
}
fn sg_statement() {
    sg_nesting=sg_nesting+1;if sg_nesting>128 {s_fail("shader statement nesting exceeds 128");}
    let n=0;
    if s_is("let") {
        s_next();sg_name();let name=ir_source+s_start;let size=s_size;s_next();let ty=0;if s_token==58 {s_next();ty=sg_type();}s_expect(61);let value=sg_expression(1);if ty {sg_require(load64(value+8),ty);}else {ty=load64(value+8);}
        if ty==15 || sg_texture(ty) || sg_is_ref(ty) {s_fail("invalid shader local type");}
        let id=sg_local(name,size,ty,0);n=sg_node(20,ty,id,value,0);s_semicolon();
    }else if s_is("return") {
        s_next();let ty=load64(sg_functions+sg_current*64+16);let value=0;if ty!=15 {value=sg_expression(1);sg_require(load64(value+8),ty);}n=sg_node(21,ty,value,0,0);store64(n+48,1);s_semicolon();
    }else if s_is("if") {
        s_next();let condition=sg_expression(1);sg_require(load64(condition+8),2);let yes=sg_block();let no=0;
        if s_is("else") {s_next();if s_is("if") {no=sg_statement();}else {no=sg_block();}}
        n=sg_node(22,15,condition,yes,no);if no {store64(n+48,load64(yes+48) && load64(no+48));}
    }else if s_is("for") {
        s_next();sg_name();let name=ir_source+s_start;let size=s_size;s_next();if !s_is("in") {s_fail("expected in");}s_next();let low=s_literal();s_expect(271);let high=s_literal();
        if low< -1000000 || high>1000000 || high<low || high-low>1000000 {s_fail("shader loop bounds exceed one million");}
        let before=sg_local_count;sg_depth=sg_depth+1;let id=sg_local(name,size,1,1);
        sg_loop_depth=sg_loop_depth+1;let body=sg_block();sg_loop_depth=sg_loop_depth-1;
        sg_depth=sg_depth-1;sg_local_count=before;n=sg_node(23,15,id,low,high);store64(n+40,body);
    }else if s_is("discard") {
        if sg_stage!=2 {s_fail("shader discard requires fragment stage");}
        s_next();s_semicolon();n=sg_node(26,15,0,0,0);
    }else if s_is("break") || s_is("continue") {
        if !sg_loop_depth {s_fail("shader break and continue require a loop");}
        n=sg_node(27,15,s_is("continue"),0,0);s_next();s_semicolon();
    }else if s_is("while") || s_is("repeat") {s_fail("shader loops require literal-bounded for");}
    else if s_token==123 {n=sg_block();}
    else {
        let value=sg_expression(1);let op=s_token;
        if op==61 || (op>=272 && op<=275) {
            sg_assignable(value);s_next();let right=sg_expression(1);
            if op!=61 && sg_width(load64(value+8))>1 {right=sg_splat(right,load64(value+8));}
            sg_require(load64(value+8),load64(right+8));
            if op!=61 && !sg_numeric(load64(value+8)) {s_fail("shader compound assignment requires numeric values");}
            n=sg_node(24,15,value,right,op);
        }else {if load64(value)!=8 || load64(value+8)!=15 {s_fail("shader statement requires an assignment or void function call");}n=sg_node(25,15,value,0,0);}s_semicolon();
    }sg_nesting=sg_nesting-1;return n;
}
fn sg_builtin_id() {
    if s_is("position") {return 1;}if s_is("vertex_index") {return 2;}if s_is("instance_index") {return 3;}
    if s_is("front_facing") {return 4;}if s_is("frag_depth") {return 5;}
    if s_is("global_id") {return 6;}if s_is("local_id") {return 7;}if s_is("workgroup_id") {return 8;}
    if s_is("point_size") {return 9;}if s_is("point_coord") {return 10;}return 0;
}
fn sg_builtin_valid(kind,ty,builtin) {
    if builtin==1 {return ty==7 && ((sg_stage==1 && kind==2) || (sg_stage==2 && kind==1));}
    if builtin==2 || builtin==3 {return sg_stage==1 && kind==1 && ty==3;}
    if builtin==4 {return sg_stage==2 && kind==1 && ty==2;}
    if builtin==5 {return sg_stage==2 && kind==2 && ty==4;}
    if builtin==9 {return sg_stage==1 && kind==2 && ty==4;}
    if builtin==10 {return sg_stage==2 && kind==1 && ty==5;}
    if builtin>=6 {return sg_stage==3 && kind==1 && ty==12;}return 0;
}
fn sg_declaration(kind) {
    if sg_decl_count==128 {s_fail("too many shader interface declarations");}s_next();sg_name();let name=ir_source+s_start;let size=s_size;
    if sg_find(sg_decls,sg_decl_count,64,name,size)>=0 {s_fail("duplicate shader interface name");}
    s_next();let ty=16;if kind==7 {ty=17;}if kind==8 {ty=18;}if kind==9 {ty=21;}
    if kind<6 {s_expect(58);ty=sg_type();if sg_texture(ty) {s_fail("use a texture declaration");}if ty==15 {s_fail("void shader interface type");}}
    let builtin=0;let slot=0;let unit=0;
    if kind==1 || kind==2 {
        if s_is("builtin") {s_next();s_expect(40);builtin=sg_builtin_id();if !builtin || !sg_builtin_valid(kind,ty,builtin) {s_fail("invalid shader builtin for stage, direction or type");}s_next();s_expect(41);}
        else {if !s_is("location") {s_fail("shader input/output requires location or builtin");}s_next();s_expect(40);slot=s_literal();s_expect(41);if slot<0 || slot>15 || !sg_numeric(ty) || sg_stage==3 {s_fail("invalid shader location or interface type");}if kind==2 && sg_stage==2 && ty!=7 {s_fail("fragment color output must be vec4f");}}
    }else {
        if !s_is("binding") {s_fail("shader resource requires binding");}
        s_next();s_expect(40);slot=s_literal();s_expect(41);
        if slot<0 || slot>63 || (kind>=6 && slot==63) {s_fail("shader binding out of range");}
        unit=slot;
        if kind>=6 && s_is("unit") {
            s_next();s_expect(40);unit=s_literal();s_expect(41);
            if unit<0 || unit>63 {s_fail("shader texture unit out of range");}
        }
        if sg_pipeline==2 {
            // Blocks 0..7 and draw state 8 are common to both stages.
            // Scene lighting and per-object maps have private bindings
            // so adding a material never renumbers application resources.
            // Give each 2D image a WGSL texture/sampler pair while keeping
            // its logical slot as the GL texture unit.
            if kind==3 && slot>8 && !(slot==9 && s_equal(name,size,"epLighting",10)) {s_fail("engine uniform binding must be 0..8");}
            if kind>=6 {
                if kind!=6 {s_fail("engine images must be Texture2D");}
                let private_image=(slot==8 && s_equal(name,size,"epProbe",7)) ||
                    (slot==9 && s_equal(name,size,"epShadow",8)) || (slot==10 && s_equal(name,size,"epBaseMap",9)) ||
                    (slot==11 && s_equal(name,size,"epNormalMap",11)) || (slot==12 && s_equal(name,size,"epOrmMap",8));
                if (slot>7 && !private_image) || slot!=unit {s_fail("engine texture binding must be 0..7 and match its unit");}
                slot=10+2*unit;
            }
        }
        if kind==4 {if s_is("read_write") {kind=5;}else if !s_is("read") {s_fail("buffer requires read or read_write");}s_next();}
        if kind<6 && !sg_shareable(ty) {s_fail("shader resource type is not host-shareable");}
        if (kind==4 || kind==5) && (sg_stage!=3 || (ty!=1 && ty!=3 && ty!=4 && !sg_is_struct(ty))) {s_fail("storage buffers currently require compute stage and scalar or struct elements");}
    }
    let i=0;while i<sg_decl_count {let p=sg_decls+i*64;let other=load64(p+24);
        if kind<=2 && other==kind && ((builtin && builtin==load64(p+40)) || (!builtin && !load64(p+40) && slot==load64(p+32))) {s_fail("duplicate shader location or builtin");}
        if kind>=3 && other>=3 {
            let end=slot;if kind>=6 {end=end+1;}
            let other_end=load64(p+32);if other>=6 {other_end=other_end+1;}
            if slot<=other_end && load64(p+32)<=end {s_fail("overlapping shader resource bindings");}
            if kind>=6 && other>=6 && unit==load64(p+48) {s_fail("duplicate shader texture unit");}
        }
        i=i+1;
    }
    let p=sg_decls+sg_decl_count*64;store64(p,name);store64(p+8,size);store64(p+16,ty);store64(p+24,kind);
    store64(p+32,slot);store64(p+40,builtin);store64(p+48,unit);
    sg_decl_count=sg_decl_count+1;s_semicolon();return 0;
}
fn sg_struct_declaration() {
    if sg_struct_count==32 {s_fail("too many shader structs");}s_next();sg_name();let name=ir_source+s_start;let size=s_size;
    if sg_builtin(name,size) || sg_find(sg_decls,sg_decl_count,64,name,size)>=0 {s_fail("duplicate or reserved shader struct name");}
    s_next();s_expect(123);let fields=alloc(32*32);let count=0;let offset=0;let shareable=1;
    while s_token!=125 {
        if count==32 {s_fail("too many shader struct fields");}s_name();let field=ir_source+s_start;let length=s_size;
        if sg_find(fields,count,32,field,length)>=0 {s_fail("duplicate shader struct field");}
        s_next();s_expect(58);let ty=sg_type();if ty==15 || sg_texture(ty) {s_fail("invalid shader struct field");}
        if !sg_shareable(ty) {shareable=0;}else if sg_is_struct(ty) {offset=sg_round(offset,16);}else {offset=sg_round(offset,sg_align(ty));}
        let p=fields+count*32;store64(p,field);store64(p+8,length);store64(p+16,ty);store64(p+24,offset);
        offset=offset+sg_size(ty);if offset>65536 {s_fail("shader struct exceeds 65536 bytes");}
        count=count+1;if s_token==44 {s_next();}
    }s_expect(125);if !count {s_fail("shader struct requires fields");}
    let p=sg_structs+sg_struct_count*64;store64(p,name);store64(p+8,size);store64(p+16,fields);store64(p+24,count);store64(p+32,shareable*sg_round(offset,16));
    sg_struct_count=sg_struct_count+1;s_semicolon();return 0;
}
fn sg_signatures() {
    // Pipeline stages already contain their reachable Flexscript helpers.
    // Standalone stages use the same local-only module graph as SetaScript.
    s_file_index=0;
    if sg_pipeline {
        s_next();s_plugin_header();
    }else {
        seta_files(ir_source,ir_source_size,ir_path);
        let entry=si_sources();s_pos=load64(entry+24);s_next();
    }
    if !s_is("shader") {s_fail("shader target requires a shader declaration");}s_next();
    if s_is("vertex") {sg_stage=1;}else if s_is("fragment") {sg_stage=2;}else if s_is("compute") {sg_stage=3;}else {s_fail("expected vertex, fragment or compute shader stage");}s_next();
    if shader_target==3 && sg_stage==3 {s_fail("WebGL2 does not support compute shaders");}
    if sg_stage==3 {s_expect(40);let i=0;let product=1;while i<3 {let value=s_literal();if value<1 || value>256 {s_fail("shader workgroup dimension must be 1..256");}store64(sg_work+i*8,value);product=product*value;i=i+1;if i<3 {s_expect(44);}}s_expect(41);if product>256 {s_fail("shader workgroup exceeds 256 invocations");}}
    if !sg_pipeline && s_order_count>1 {
        let resume=s_start;let i=0;
        while i<s_order_count-1 {
            let f=s_file(load64(s_order+i*8));s_pos=load64(f+24);s_next();
            sg_members(1);i=i+1;
        }
        s_file(0);s_pos=resume;s_next();
    }
    s_expect(123);sg_members(0);s_expect(125);
    if s_token {s_fail("only one shader module is supported per file");}if sg_entry<0 {s_fail("missing shader main function");}
    if sg_stage==1 {let found=0;let i=0;while i<sg_decl_count {let p=sg_decls+i*64;if load64(p+24)==2 && load64(p+40)==1 {found=1;}i=i+1;}if !found {s_fail("vertex shader requires builtin(position) output");}}
    return 0;
}
fn sg_members(imported) {
    let functions_started=0;
    while (imported && s_token) || (!imported && s_token!=125) {
        if imported && !s_is("struct") && !s_is("fn") {s_fail("shader imports may only declare structs and functions");}
        let kind=0;if s_is("input") {kind=1;}if s_is("output") {kind=2;}if s_is("uniform") {kind=3;}if s_is("buffer") {kind=4;}
        if s_is("texture") {kind=6;}if s_is("depth_texture") {kind=7;}if s_is("texture_cube") {kind=8;}if s_is("texture3d") {kind=9;}
        if s_is("struct") {if functions_started {s_fail("shader interface declarations must precede functions");}sg_struct_declaration();}
        else if kind {if functions_started {s_fail("shader interface declarations must precede functions");}sg_declaration(kind);}
        else {
            functions_started=1;if !s_is("fn") {s_fail("expected shader function or interface declaration");}s_next();sg_name();let name=ir_source+s_start;let size=s_size;
            if sg_function_count==128 {s_fail("too many shader functions");}if sg_find(sg_functions,sg_function_count,64,name,size)>=0 || sg_builtin(name,size) {s_fail("duplicate or reserved shader function name");}
            let f=sg_functions+sg_function_count*64;store64(f,name);store64(f+8,size);s_next();s_expect(40);let params=alloc(16*24);let count=0;
            if s_token!=41 {let more=1;while more {if count==16 {s_fail("too many shader parameters");}sg_name();let arg=ir_source+s_start;let length=s_size;
                if sg_find(params,count,24,arg,length)>=0 {s_fail("duplicate shader parameter");}store64(params+count*24,arg);store64(params+count*24+8,length);s_next();s_expect(58);let ty=sg_type();if ty==15 {s_fail("void shader parameter");}store64(params+count*24+16,ty);count=count+1;if s_token==44 {s_next();}else {more=0;}
            }}s_expect(41);s_expect(270);let result=sg_type();if sg_texture(result) || result>=256 {s_fail("invalid shader return type");}
            store64(f+16,result);store64(f+24,params);store64(f+32,count);store64(f+40,s_start);
            store64(f+56,s_file_index);
            if s_equal(name,size,"main",4) {if imported {s_fail("shader imports cannot define main");}sg_entry=sg_function_count;if count || load64(f+16)!=15 {s_fail("shader main must take no parameters and return void");}}
            s_expect(123);let braces=1;while braces {if !s_token {s_fail("unterminated shader function");}if s_token==123 {braces=braces+1;if braces>128 {s_fail("shader block nesting exceeds 128");}}else if s_token==125 {braces=braces-1;}s_next();}sg_function_count=sg_function_count+1;
        }
    }
    return 0;
}
fn sg_no_recursion() {
    let degree=alloc(128*8);let i=0;while i<sg_function_count {let j=0;while j<sg_function_count {if load8(sg_edges+i*128+j) {store64(degree+j*8,load64(degree+j*8)+1);}j=j+1;}i=i+1;}
    let removed=0;let progress=1;while progress {progress=0;i=0;while i<sg_function_count {if !load64(degree+i*8) {store64(degree+i*8,-1);removed=removed+1;progress=1;let j=0;while j<sg_function_count {if load8(sg_edges+i*128+j) {store64(degree+j*8,load64(degree+j*8)-1);}j=j+1;}}i=i+1;}}
    if removed!=sg_function_count {s_fail("shader recursion is not allowed");}return 0;
}

fn seta_shader_frontend(text,size,path) {
    ir_source=text;ir_source_size=size;ir_path=path;s_shader_mode=1;s_pos=0;sg_stage=0;
    sg_decl_count=0;sg_struct_count=0;sg_function_count=0;sg_node_count=0;sg_entry=-1;sg_nesting=0;sg_loop_depth=0;
    sg_work=alloc(24);sg_decls=alloc(128*64);sg_functions=alloc(128*64);sg_locals=alloc(1024*48);sg_nodes=alloc(65536*64);sg_edges=alloc(128*128);sg_structs=alloc(32*64);sg_output=alloc(4194304);sg_output_size=0;
    if sg_work<0 || sg_decls<0 || sg_functions<0 || sg_locals<0 || sg_nodes<0 || sg_edges<0 || sg_structs<0 || sg_output<0 {s_fail("shader frontend allocation failed");}
    sg_signatures();sg_current=0;
    while sg_current<sg_function_count {let f=sg_functions+sg_current*64;sg_local_count=0;sg_local_id=0;sg_depth=1;let i=0;let params=load64(f+24);
        if !sg_pipeline {s_file(load64(f+56));}
        while i<load64(f+32) {let p=params+i*24;sg_local(load64(p),load64(p+8),load64(p+16),sg_texture(load64(p+16)));i=i+1;}
        s_pos=load64(f+40);s_next();sg_depth=0;let block=sg_block();store64(f+48,block);if load64(f+16)!=15 && !load64(block+48) {s_fail("shader function must return on every path");}sg_current=sg_current+1;
    }sg_no_recursion();sg_emit_interface();let i=0;
    i=0;if shader_target!=2 {while i<sg_function_count {sg_emit_function(sg_functions+i*64,i,1);i=i+1;}}
    i=0;while i<sg_function_count {sg_emit_function(sg_functions+i*64,i,0);i=i+1;}sg_emit_entry();s_shader_mode=0;return sg_output;
}
