// Typed functions in .flex files are specialized at direct pipeline calls.
// Preserve line breaks while removing GPU declarations from the CPU parser.
// Records: name, source path, kind (0 function, 1 struct, 2 shared binding), fields/parameters, count, result,
// body text, original declaration, dependency state, source location.
global pl_table=0;
global pl_count=0;
global pl_binding=0;
global pl_cache=0;
global pl_cached=0;
global pl_backend=1;
global pl_retained=0;

fn pl_alloc(n) {
    let p=alloc(n);if p<=0 {fail("pipeline allocation failed");}return p;
}
fn pl_copy(p,n) {
    let q=pl_alloc(n+1);up_copy(q,p,n);store8(q+n,0);return q;
}
fn pl_lookup(p,n) {
    let i=0;while i<pl_count {
        let f=pl_table+i*80;let name=load64(f);
        if equal(p,n,name,length(name)) {return f;}
        i=i+1;
    }
    return 0;
}
fn pl_type(name) {
    let f=pl_lookup(name,length(name));if f && load64(f+16)==1 {return f;}return 0;
}
fn pl_name() {
    if s_token!=256 {s_fail("expected pipeline identifier");}
    let name=pl_copy(ir_source+s_start,s_size);s_next();return name;
}
fn pl_lexer(text,size,path,start) {
    ir_source=text;ir_source_size=size;ir_path=path;s_shader_mode=1;s_pos=start;s_next();return 0;
}
fn pl_collect(start,structure) {
    if !pl_table {pl_table=pl_alloc(512*80);}
    if pl_count==512 {fail("too many typed pipeline declarations");}
    sg_pipeline=1;pl_lexer(source,source_size,source_path,start);s_next();
    let name=pl_name();
    if up_text(name,"main") {s_fail("main must be a CPU function");}
    if pl_lookup(name,length(name)) {s_fail("duplicate pipeline declaration");}
    let f=pl_table+pl_count*80;pl_count=pl_count+1;
    store64(f,name);store64(f+8,source_path);store64(f+16,structure);
    let origin=pl_alloc(24);store64(origin,source);store64(origin+8,source_size);
    store64(origin+16,start);store64(f+72,origin);
    if structure==2 {
        // Explicit bindings may be shared by entry points and typed helpers.
        // Only declarations reached by this stage are included in its ABI.
        while s_token!=59 {
            if !s_token || s_token==123 || s_token==125 {s_fail("expected ; after GPU binding");}
            s_next();
        }
    }else {pl_signature(f,structure);}
    store64(f+56,pl_copy(source+start,s_pos-start));
    let i=start;while i<s_pos {if load8(source+i)!=10 {store8(source+i,32);}i=i+1;}
    pos=s_pos;s_shader_mode=0;sg_pipeline=0;next();return 0;
}
fn pl_signature(f,structure) {
    let params=pl_alloc(32*24);store64(f+24,params);
    let end=41;if structure {end=125;s_expect(123);}else {s_expect(40);}
    let n=0;
    while s_token!=end {
        if n==32 {s_fail("too many pipeline fields or parameters");}
        let p=params+n*24;let key=pl_name();store64(p,key);
        let k=0;while k<n {if up_text(load64(params+k*24),key) {s_fail("duplicate pipeline parameter");}k=k+1;}
        s_expect(58);let ty=pl_name();
        if !structure && s_token==60 {
            store64(p+16,ty);s_next();ty=pl_name();s_expect(62);
        }
        store64(p+8,ty);n=n+1;
        if s_token==44 || (structure && s_token==59) {s_next();}
        else if !structure && s_token!=end {s_fail("expected comma between pipeline parameters");}
    }
    store64(f+32,n);
    if !structure {
        s_next();let result="void";if s_token==270 {s_next();result=pl_name();}
        store64(f+40,result);
        let body=s_start;s_expect(123);let depth=1;
        while depth {
            if !s_token {s_fail("unterminated pipeline function");}
            if s_token==123 {depth=depth+1;}
            if s_token==125 {depth=depth-1;}
            if depth {s_next();}
        }
        store64(f+48,pl_copy(source+body,s_pos-body));
    }
    return 0;
}
fn pl_scan() {
    let depth=0;
    while token {
        if depth==0 && is("struct") {pl_collect(token_start,1);}
        else if depth==0 && (is("uniform") || is("texture") || is("texture3d") || is("texture_cube") || is("depth_texture")) {
            // These are also legal CPU parameter and variable names.
            let start=token_start;next();
            if token==256 {pl_collect(start,2);}
        }
        else if depth==0 && is("fn") {
            let start=token_start;next();
            if token==256 {
                next();if token==40 {
                    next();
                    if token==256 {next();if token==58 {pl_collect(start,0);}}
                    else if token==41 {next();if token==45 {pl_collect(start,0);}}
                }
            }
        }else {
            if token==123 {depth=depth+1;}
            if token==125 {depth=depth-1;}
            next();
        }
    }
    return 0;
}

// A bounded writer for the typed stage and for the rewritten CPU module.
fn pl_writer(cap) {
    let w=pl_alloc(24);store64(w,pl_alloc(cap+1));store64(w+16,cap);return w;
}
fn pl_append(w,p,n) {
    let used=load64(w+8);
    if n<0 || n>load64(w+16)-used {fail("expanded pipeline source too large");}
    up_copy(load64(w)+used,p,n);store64(w+8,used+n);return 0;
}
fn pl_add(w,text) {return pl_append(w,text,length(text));}
fn pl_num(w,i) {return pl_add(w,up_number(i));}
fn pl_line(w,a,b,c) {pl_add(w,a);pl_add(w,b);pl_add(w,c);return pl_add(w,"\n");}
fn pl_slot(w,kind,name,ty,role,index) {
    pl_add(w,kind);pl_add(w,name);pl_add(w,": ");pl_add(w,ty);pl_add(w,role);
    pl_num(w,index);return pl_add(w,")\n");
}
fn pl_resource(w,p,stage) {
    let name=load64(p);let ty=load64(p+8);let wrapper=load64(p+16);
    // The engine has separate uniform and image tables. Keep both cursors
    // across stages and cached specializations. Explicit bindings can be
    // shared by both stages without taking an implicit argument slot.
    if pl_retained {
        if !wrapper && up_text(ty,"Texture2D") {
            let image=pl_binding>>8;
            if image>=8 {fail("too many engine images");}
            pl_add(w,"texture ");pl_add(w,name);pl_add(w," binding(");pl_num(w,image);pl_add(w,")\n");
            pl_binding=pl_binding+256;return 0;
        }
        if up_text(ty,"TextureCube") || up_text(ty,"Texture3D") {fail("engine images must be Texture2D");}
        if wrapper && !up_text(wrapper,"Uniform") {fail("engine pipelines expect Uniform or Texture2D");}
        let block=pl_binding&255;
        if block>=8 {fail("too many engine uniform blocks");}
        pl_slot(w,"uniform ",name,ty," binding(",block);
        pl_binding=pl_binding+1;return 0;
    }
    if pl_binding>31 {fail("too many pipeline resources");}
    if wrapper && (up_text(wrapper,"Buffer") || up_text(wrapper,"ReadBuffer")) {
        if stage!=3 {fail("pipeline buffers require compute");}
        pl_add(w,"buffer ");pl_add(w,name);pl_add(w,": ");pl_add(w,ty);
        pl_add(w," binding(");pl_num(w,pl_binding);
        if up_text(wrapper,"Buffer") {pl_add(w,") read_write\n");}else {pl_add(w,") read\n");}
    }else if !wrapper && (up_text(ty,"Texture2D") || up_text(ty,"Texture3D") || up_text(ty,"TextureCube")) {
        if pl_binding>15 {fail("pipeline texture unit out of range");}
        if up_text(ty,"Texture2D") {pl_add(w,"texture ");}
        else if up_text(ty,"Texture3D") {pl_add(w,"texture3d ");}else {pl_add(w,"texture_cube ");}
        pl_add(w,name);pl_add(w," binding(");pl_num(w,pl_binding);pl_add(w,")\n");pl_binding=pl_binding+1;
    }else {
        if wrapper && !up_text(wrapper,"Uniform") {fail("expected Uniform, Buffer or ReadBuffer");}
        pl_slot(w,"uniform ",name,ty," binding(",pl_binding);
    }
    pl_binding=pl_binding+1;return 0;
}

// A vertex input record expands into attributes. A vertex result record
// carries clip position and ordered varyings, reused as the fragment input.
fn pl_fields(w,record,stage,output_record) {
    let i=0;let slot=0;let position=0;
    let direction="input plIn";if output_record {direction="output plOut";}
    while i<load64(record+32) {
        let p=load64(record+24)+i*24;
        pl_add(w,direction);pl_num(w,i);pl_add(w,": ");pl_add(w,load64(p+8));
        if (stage==2 || output_record) && up_text(load64(p),"position") {
            pl_add(w," builtin(position)\n");position=1;
        }else {
            pl_add(w," location(");pl_num(w,slot);pl_add(w,")\n");slot=slot+1;
        }
        i=i+1;
    }
    if output_record && !position {fail("vertex result requires position: vec4f");}
    return slot;
}
fn pl_parameters(w,f,stage,vertex) {
    let i=0;let slot=0;let record=0;
    while i<load64(f+32) {
        let p=load64(f+24)+i*24;let name=load64(p);let ty=load64(p+8);
        let resource=load64(p+16) || up_text(ty,"Texture2D") || up_text(ty,"Texture3D") || up_text(ty,"TextureCube");
        if resource {pl_resource(w,p,stage);}
        else if stage==3 && !i {
            if !up_text(ty,"vec3u") {fail("compute invocation ID must be vec3u");}
            pl_line(w,"input ",name,": vec3u builtin(global_id)");
        }else if stage==1 && up_text(ty,"u32") && (up_text(name,"vertex_index") || up_text(name,"instance_index")) {
            pl_add(w,"input ");pl_add(w,name);pl_add(w,": u32 builtin(");pl_add(w,name);pl_add(w,")\n");
        }else if stage!=3 && !i && pl_type(ty) {
            if stage==2 && !up_text(ty,load64(vertex+40)) {fail("vertex and fragment interface types differ");}
            record=pl_type(ty);slot=pl_fields(w,record,stage,0);
        }else if stage==1 && !pl_type(ty) && !up_text(ty,"mat4f") && !up_text(ty,"mat3f") {
            pl_slot(w,"input ",name,ty," location(",slot);slot=slot+1;
        }else if stage==2 && !i {
            if !up_text(ty,"vec4f") {fail("fragment input must match vertex result or be vec4f");}
            pl_line(w,"input ",name,": vec4f builtin(position)");
        }else {pl_resource(w,p,stage);}
        i=i+1;
    }
    return record;
}
fn pl_dependencies(f) {
    let i=0;while i<pl_count {store64(pl_table+i*80+64,0);i=i+1;}
    store64(f+64,1);let more=1;
    while more {
        more=0;i=0;
        while i<pl_count {
            let item=pl_table+i*80;
            if load64(item+64)==1 {
                store64(item+64,2);more=1;
                let text=load64(item+56);pl_lexer(text,length(text),load64(item+8),0);
                while s_token {
                    let found=0;
                    if s_token==256 {found=pl_lookup(ir_source+s_start,s_size);}
                    s_next();
                    if found && !load64(found+64) && (load64(found+16) || s_token==40) {
                        store64(found+64,1);
                    }
                }
            }
            i=i+1;
        }
    }
    return 0;
}
// A public material record can contain a type from an imported module.
// The importer is scanned first, but the GPU needs its field types first.
fn pl_struct(w,f) {
    if load64(f+64)==4 {return 0;}
    if load64(f+64)==3 {fail("recursive pipeline struct");}
    store64(f+64,3);
    let j=0;while j<load64(f+32) {
        let nested=pl_type(load64(load64(f+24)+24*j+8));
        if nested {pl_struct(w,nested);}
        j=j+1;
    }
    pl_line(w,"struct ",load64(f)," {");
    j=0;while j<load64(f+32) {
        let p=load64(f+24)+24*j;pl_line(w,load64(p),": ",load64(p+8));j=j+1;
    }
    pl_add(w,"}\n");store64(f+64,4);return 1;
}
fn pl_structs(w) {
    let i=0;while i<pl_count {
        let f=pl_table+i*80;
        if load64(f+16)==1 && load64(f+64) {pl_struct(w,f);}
        i=i+1;
    }
    i=0;while i<pl_count {
        let binding=pl_table+i*80;
        if load64(binding+16)==2 && load64(binding+64) {pl_source(w,binding,load64(binding+56));}
        i=i+1;
    }
    return 0;
}
fn pl_source(w,f,text) {
    let n=length(text);let start=load64(w+8);
    let origin=load64(f+72);let span=sg_spans+sg_span_count*48;
    store64(span,start);store64(span+8,start+n);
    store64(span+16,load64(origin));store64(span+24,load64(origin+8));
    store64(span+32,load64(f+8));store64(span+40,load64(origin+16)+length(load64(f+56))-n);
    sg_span_count=sg_span_count+1;
    pl_append(w,text,n);return pl_add(w,"\n");
}
fn pl_entry(w,f,stage,vertex) {
    let result=load64(f+40);let out=pl_type(result);
    let record=pl_parameters(w,f,stage,vertex);
    if stage==1 {
        if out {pl_fields(w,out,stage,1);}
        else if up_text(result,"vec4f") {pl_add(w,"output plPosition: vec4f builtin(position)\n");}
        else {fail("invalid vertex result type");}
    }else if stage==2 {
        if out {
            let fields=load64(out+24);
            if load64(out+32)!=2 || !up_text(load64(fields),"color") || !up_text(load64(fields+8),"vec4f") ||
               !up_text(load64(fields+24),"depth") || !up_text(load64(fields+32),"f32") {
                fail("fragment result requires color: vec4f and depth: f32");
            }
            pl_add(w,"output plDepth: f32 builtin(frag_depth)\n");
        }else if !up_text(result,"vec4f") {fail("fragment function must return vec4f");}
        pl_add(w,"output plColor: vec4f location(0)\n");
    }else if !up_text(result,"void") {fail("compute function must return void");}
    let i=0;while i<pl_count {
        let helper=pl_table+i*80;
        if helper!=f && !load64(helper+16) && load64(helper+64) {pl_source(w,helper,load64(helper+56));}
        i=i+1;
    }
    pl_add(w,"fn plEntry(");
    if record {pl_add(w,load64(load64(f+24)));pl_add(w,": ");pl_add(w,load64(record));}
    pl_add(w,") -> ");pl_add(w,result);pl_add(w," ");pl_source(w,f,load64(f+48));
    pl_add(w,"\nfn main() -> void {\n");
    if stage==1 {if out {pl_add(w,"let plResult = ");}else {pl_add(w,"plPosition = ");}}
    if stage==2 {if out {pl_add(w,"let plResult = ");}else {pl_add(w,"plColor = ");}}
    pl_add(w,"plEntry(");
    if record {
        pl_add(w,load64(record));pl_add(w,"(");i=0;
        while i<load64(record+32) {
            if i {pl_add(w,", ");}pl_add(w,"plIn");pl_num(w,i);i=i+1;
        }
        pl_add(w,")");
    }
    pl_add(w,")\n");
    if stage==2 && out {pl_add(w,"plColor = plResult.color\nplDepth = plResult.depth\n");}
    if stage==1 && out {
        i=0;while i<load64(out+32) {
            let field=load64(load64(out+24)+i*24);
            pl_add(w,"plOut");pl_num(w,i);pl_line(w," = plResult.",field,"");
            if pl_backend==2 && up_text(field,"position") {
                pl_add(w,"plOut");pl_num(w,i);pl_add(w,".z = (plResult.position.z + plResult.position.w) * 0.5\n");
            }
            i=i+1;
        }
    }
    if stage==1 && !out && pl_backend==2 {pl_add(w,"plPosition.z = (plPosition.z + plPosition.w) * 0.5\n");}
    return pl_add(w,"}\n}\n");
}
// Shared vertex functions and repeated calls need only one specialization.
// The fragment ABI also depends on the preceding vertex bindings.
fn pl_stage(cpu,f,stage,vertex,x,y,z) {
    let key=stage+(pl_backend<<4)+(pl_retained<<6)+(x<<8)+(y<<17)+(z<<26)+(pl_binding<<35);
    let i=0;
    while i<pl_cached {
        let c=pl_cache+i*48;
        if load64(c)==f && load64(c+8)==vertex && load64(c+16)==key {
            pl_binding=load64(c+24);return pl_append(cpu,load64(c+32),load64(c+40));
        }
        i=i+1;
    }
    if pl_cached==512 {fail("too many GPU pipeline specializations");}
    let start=load64(cpu+8);
    pl_emit(cpu,f,stage,vertex,x,y,z);
    let c=pl_cache+pl_cached*48;pl_cached=pl_cached+1;
    store64(c,f);store64(c+8,vertex);store64(c+16,key);store64(c+24,pl_binding);
    let size=load64(cpu+8)-start;
    store64(c+32,pl_copy(load64(cpu)+start,size));store64(c+40,size);return 0;
}
fn pl_emit(cpu,f,stage,vertex,x,y,z) {
    let w=pl_writer(4194304);
    sg_pipeline=1+pl_retained;pl_dependencies(f);
    pl_add(w,"plugin flex.pipeline v1 {}\nshader ");
    if stage==1 {pl_add(w,"vertex");}
    if stage==2 {pl_add(w,"fragment");}
    if stage==3 {
        pl_add(w,"compute(");pl_num(w,x);pl_add(w,",");pl_num(w,y);pl_add(w,",");pl_num(w,z);pl_add(w,")");
    }
    pl_add(w," {\n");pl_structs(w);pl_entry(w,f,stage,vertex);
    shader_target=pl_backend;
    let glsl=seta_shader_frontend(load64(w),load64(w+8),load64(f+8));
    shader_target=0;sg_pipeline=0;sg_span_count=0;
    pl_add(cpu,",\"");let start=0;let i=0;
    while i<sg_output_size {
        let c=load8(glsl+i);
        if c==10 || c==34 || c==92 {
            pl_append(cpu,glsl+start,i-start);pl_add(cpu,"\\");
            if c==10 {pl_add(cpu,"n");}else {pl_append(cpu,glsl+i,1);}
            start=i+1;
        }
        i=i+1;
    }
    pl_append(cpu,glsl+start,i-start);pl_add(cpu,"\"");
    syscall(11,load64(w),4194305,0,0,0,0);
    syscall(11,sg_work,24,0,0,0,0);syscall(11,sg_decls,128*64,0,0,0,0);
    syscall(11,sg_functions,128*64,0,0,0,0);syscall(11,sg_locals,1024*48,0,0,0,0);
    syscall(11,sg_edges,128*128,0,0,0,0);syscall(11,sg_structs,32*64,0,0,0,0);
    syscall(11,sg_nodes,4194304,0,0,0,0);syscall(11,sg_output,4194304,0,0,0,0);
    return 0;
}
fn pl_reference() {
    if token!=256 {fail("pipeline requires a typed function name");}
    let f=pl_lookup(source+token_start,token_size);
    if !f || load64(f+16) {fail("unknown typed pipeline function");}
    next();return f;
}
fn pl_dimension() {
    if token!=257 || token_value<1 || token_value>256 {fail("workgroup dimension must be a literal from 1 to 256");}
    let n=token_value;next();return n;
}
fn pl_rewrite(index) {
    select_module(index);let m=modules+index*64;pos=load64(m+48);next();
    let w=0;let start=0;
    while token {
        if is("render_pipeline") || is("compute_pipeline") || is("engine_pipeline") {
            let retained=is("engine_pipeline");
            let compute=is("compute_pipeline");let site=token_start;let open=pos;next();
            if token!=40 {fail("expected pipeline call");}
            if !w {w=pl_writer(16777216);}
            pl_append(w,source+start,site-start);
            if retained {pl_add(w,"engine_program");}
            else if compute {pl_add(w,"render_compute");}else {pl_add(w,"render_material");}
            next();let depth=0;
            while token && (token!=44 || depth) {
                if token==40 {depth=depth+1;}
                if token==41 {if !depth {fail("missing pipeline function");}depth=depth-1;}
                next();
            }
            let args_start=token_start;pl_append(w,source+open,token_start-open);expect(44);
            let fn1=pl_reference();expect(44);pl_binding=0;pl_backend=1;pl_retained=retained;
            if compute {
                let x=pl_dimension();let y=1;let z=1;
                if token==44 {next();y=pl_dimension();}
                if token==44 {next();z=pl_dimension();}
                if x*y*z>256 {fail("workgroup exceeds 256 invocations");}
                pl_stage(w,fn1,3,0,x,y,z);
            }else {
                let fn2=pl_reference();
                if retained && wasm_target {pl_backend=3;}
                pl_stage(w,fn1,1,0,1,1,1);
                pl_stage(w,fn2,2,fn1,1,1,1);
                if retained {
                    if wasm_target {
                        pl_binding=0;pl_backend=2;
                        pl_stage(w,fn1,1,0,1,1,1);
                        pl_stage(w,fn2,2,fn1,1,1,1);
                    }else {pl_add(w,",0,0");}
                }
            }
            // The embedded literal has escaped newlines. Preserve source line
            // numbers for diagnostics in the rest of the CPU module.
            let k=args_start;while k<token_start {if load8(source+k)==10 {pl_add(w,"\n");}k=k+1;}
            start=token_start;expect(41);
        }else {next();}
    }
    if w {
        pl_append(w,source+start,source_size-start);
        let size=load64(w+8);arena_size=arena_size-source_size+size;
        if arena_size>=16777216 {fail("combined pipeline source exceeds 16 MiB");}
        store64(m+8,pl_copy(load64(w),size));store64(m+16,size);
        syscall(11,load64(w),16777217,0,0,0,0);
    }
    return 0;
}
fn pl_prepare() {
    pl_count=0;pl_table=0;let i=0;
    while i<module_count {
        select_module(i);pos=load64(modules+i*64+48);next();pl_scan();i=i+1;
    }
    if pl_count {
        sg_spans=pl_alloc(512*48);pl_cache=pl_alloc(512*48);pl_cached=0;
        i=0;while i<module_count {pl_rewrite(i);i=i+1;}
    }
    return 0;
}
