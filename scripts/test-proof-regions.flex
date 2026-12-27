import "lib/proof-harness.flex";

// Match the largest native ELF header. A byte store follows two overlapping
// words, then a later unaligned load must see the newest value at each byte.
// The false postcondition forces independent concrete replay of all stores.
fn ps_record_replay() {
    let src=h_buffer();
    h_text(src,"requires writable_bytes(4096,512);reads bytes(4096,512);modifies bytes(4096,512);");
    h_text(src,"ensures result!=0xfe33221198ff5432;fn replay_record(){");
    h_text(src,"store64(4096,0xfedcba9876543210);store64(4101,0x88776655fe332211);store8(4099,0x1ff);");
    let at=4112;
    while at<4608 {h_text(src,h_cat3("store64(",h_int(at),",42);"));at=at+8;}
    h_text(src,"return load64(4097);}");
    let check=ps_verify_option(h_data(src),1,"COUNTEREXAMPLE: postcondition in replay_record","--defer-memory-aliases");
    t_assert(h_has(h_out(check),"concrete replay:"),"record write counterexample did not replay");
    return 0;
}
fn suite(compiler) {
    t_init(compiler);
    ps_record_replay();
    ps_verify("requires writable_bytes(p,1);ensures result==(old(v)&255);fn byte(p,v){store8(p,v);return load8(p);}",0,"Verified roots: 1/1");
    ps_verify("requires writable_bytes(p,8);reads bytes(p,8);modifies bytes(p,8);ensures load64(p)==old(v);fn word(p,v){store64(p,v);return load64(p);}",0,"Verified roots: 1/1");
    ps_verify("requires writable_bytes(p,8);ensures result==old(v);fn wrong(p,v){store64(p,v+1);return load64(p);}",1,"COUNTEREXAMPLE: postcondition");
    ps_verify("requires readable_bytes(p,8);ensures result==old(load64(p));fn snapshot(p){return load64(p);}",0,"Verified roots: 1/1");
    let shifted="requires size>=16 && size<=268435456;requires length>=16 && length<=131072 && length<=size;requires offset>=0 && offset<=size-length;requires readable_bytes(base,size);ensures readable_bytes(base+offset,length);lemma fn dynamic_shifted_range(base,size,offset,length) {}";
    ps_verify_option(shifted,0,"Verified roots: 1/1","--no-trusted");
    ps_verify("global base=0;global cursor=0;requires cursor>=8 && cursor<=524288;requires readable_bytes(base+(cursor-8),8);reads base,cursor,bytes(base+(cursor-8),8);modifies cursor;ensures result==old(load64(base+(cursor-8)));fn root(){return intermediate();}fn intermediate(){if cursor<=0{return 0;}return helper();}requires cursor>=8 && cursor<=524288;requires readable_bytes(base+(cursor-8),8);reads base,cursor,bytes(base+(cursor-8),8);modifies cursor;ensures cursor==old(cursor)-8;ensures result==old(load64(base+(cursor-8)));fn helper(){cursor=cursor-8;return load64(base+cursor);}",0,"Verified roots: 2/2");
    ps_verify("requires writable_bytes(p,8);ensures result==old(load64(p));fn snapshot(p){let v=load64(p);store64(p,99);return v;}",0,"Verified roots: 1/1");
    ps_verify("verify;fn null(){return load8(0);}",1,"COUNTEREXAMPLE: memory read safety");
    ps_verify("verify;fn null(){return store64(0,7);}",1,"COUNTEREXAMPLE: memory write safety");
    ps_verify("requires readable_bytes(p,1);fn too_wide(p){return load64(p);}",1,"COUNTEREXAMPLE: memory read safety");
    ps_verify("requires readable_bytes(p,1);fn readonly(p){return store8(p,1);}",1,"COUNTEREXAMPLE: memory write safety");
    ps_verify("requires writable_bytes(p,8);ensures load8(p+3)==0x76;fn endian(p){store64(p,0xfedcba9876543210);return 0;}",0,"Verified roots: 1/1");
    ps_verify("requires writable_bytes(p,8);ensures load64(p)==0xfedcba98ff543210;fn overlap(p){store64(p,0xfedcba9876543210);store8(p+3,255);return 0;}",0,"Verified roots: 1/1");
    ps_verify("requires writable_bytes(p,1);requires p==q;ensures load8(q)==42;fn alias(p,q){store8(p,42);return 0;}",0,"Verified roots: 1/1");
    ps_verify("requires writable_bytes(p,1);requires readable_bytes(q,1);ensures load8(q)==old(load8(q));fn alias(p,q){store8(p,42);return 0;}",1,"COUNTEREXAMPLE: postcondition");
    ps_verify("requires writable_bytes(p,1);requires readable_bytes(q,1);requires disjoint_bytes(p,1,q,1);ensures load8(q)==old(load8(q));fn separate(p,q){store8(p,42);return 0;}",0,"Verified roots: 1/1");
    ps_verify("requires writable_bytes(p,24);requires readable_bytes(q,24);requires disjoint_bytes(p,24,q,24);modifies bytes(p,24);ensures result==old(load64(q+8));fn separate_words(p,q,v){store64(p+8,v);return load64(q+8);}",0,"Verified roots: 1/1");
    ps_verify("requires writable_bytes(p,8);requires readable_bytes(q,8);requires p==0x7ffffffffffffff8;requires disjoint_bytes(p,8,q,8);modifies bytes(p,8);ensures result==old(load64(q));fn last_word(p,q,v){store64(p,v);return load64(q);}",0,"Verified roots: 1/1");
    let branch="requires choose==0 || choose==1;requires writable_bytes(p,8);requires readable_bytes(q,8);requires choose==0 || disjoint_bytes(p,8,q,8);requires choose!=0 || p==q;modifies bytes(p,8);ensures choose==0 || result==old(load64(q));ensures choose!=0 || result==v;fn path_specific_span(p,q,v,choose){if choose{proof{assert disjoint_bytes(p,8,q,8);}store64(p,v);return load64(q);}store64(p,v);return load64(q);}";
    ps_verify(branch,0,"Verified roots: 1/1");
    let overlap=ps_verify(h_replace(branch,"ensures choose!=0 || result==v;","ensures choose!=0 || result==old(load64(q));"),1,"COUNTEREXAMPLE: postcondition");
    t_assert(h_has(h_out(overlap),"concrete replay:"),"overlapping branch write did not replay");
    let conditional="requires choose==0 || choose==1;requires writable_bytes(p,8);requires readable_bytes(q,8);requires choose==0 || disjoint_bytes(p,8,q,8);requires choose!=0 || p==q;requires load64(q)==1 && v==2;modifies bytes(p,8);ensures choose==0 || result==old(load64(q));ensures choose!=0 || result==v;fn conditional_snapshot(p,q,v,choose){write_word(p,v);return load64(q);}";
    let write_word="requires writable_bytes(p,8);modifies bytes(p,8);ensures load64(p)==v;fn write_word(p,v){store64(p,v);return 0;}";
    ps_verify(h_cat(conditional,write_word),0,"Verified roots: 2/2");
    let guarded_overlap=ps_verify(h_cat(h_replace(conditional,"ensures choose!=0 || result==v;",
        "ensures choose!=0 || result==old(load64(q));"),write_word),1,"COUNTEREXAMPLE: postcondition in conditional_snapshot");
    t_assert(h_has(h_out(guarded_overlap),"concrete replay:"),"conditionally separated read skipped an overlapping write");
    ps_verify("requires writable_bytes(p,1);modifies nothing;fn restore(p){let v=load8(p);store8(p,1);store8(p,v);return 0;}",1,"COUNTEREXAMPLE: write frame");
    ps_verify("requires writable_bytes(p,1);reads nothing;modifies bytes(p,1);fn write(p){return store8(p,42);}",0,"Verified roots: 1/1");
    ps_verify("requires readable_bytes(p,1);reads nothing;fn read(p){return load8(p);}",1,"COUNTEREXAMPLE: read frame");
    ps_verify("requires readable_bytes(p,1);reads nothing;ensures load8(p)==old(load8(p));fn specification(p){return 0;}",1,"COUNTEREXAMPLE: read frame");
    ps_verify("requires writable_bytes(p,8);reads bytes(p,4),bytes(p+4,4);modifies bytes(p,4);modifies bytes(p+4,4);ensures result==old(v);fn union(p,v){store64(p,v);return load64(p);}",0,"Verified roots: 1/1");
    ps_verify("requires writable_bytes(p,8);modifies bytes(p,7);fn outside(p){return store64(p,1);}",1,"COUNTEREXAMPLE: write frame");
    let tail_write="requires writable_bytes(q,16);modifies bytes(q,16);ensures result==0;fn write_tail(q){store64(q,1);store64(q+8,2);return 0;}\n";
    let tail_bounds="requires size>=16 && size<=268435456;requires offset>=0 && offset<=size-16;requires writable_bytes(p,size);requires writable_bytes(p+offset,16);";
    let tail_body="ensures result==0;fn tail_in_frame(p,size,offset){return write_tail(p+offset);}\n";
    ps_verify(h_cat(tail_write,h_cat3(tail_bounds,"modifies bytes(p,size);",tail_body)),0,"Verified roots: 2/2");
    let short_tail=h_cat(tail_write,"requires p==4096 && size==32 && offset==16;");
    short_tail=h_cat(short_tail,h_cat3(tail_bounds,"modifies bytes(p,size-1);",tail_body));
    let missed=ps_verify(short_tail,1,"COUNTEREXAMPLE: write frame in tail_in_frame");
    t_assert(h_has(h_out(missed),"concrete replay:"),"an off-by-one write frame did not replay");
    let multi_bounds=h_cat3(tail_bounds,"requires writable_bytes(other,1);",
        "requires disjoint_bytes(p,size,other,1);");
    let multi_body=h_replace(tail_body,"p,size,offset)","p,size,offset,other)");
    let union_case="requires writable_bytes(p,16);modifies bytes(p,8),bytes(p+8,8);ensures result==0;fn tail_in_union(p){return write_tail(p);}";
    let multi=h_cat3(tail_write,h_cat3(multi_bounds,"modifies bytes(p,size),bytes(other,1);",multi_body),union_case);
    ps_verify_option(multi,0,"Verified roots: 3/3","--no-trusted");
    let multi_short=h_cat(tail_write,"requires p==4096 && size==32 && offset==16 && other==8192;");
    multi_short=h_cat(multi_short,h_cat3(multi_bounds,"modifies bytes(p,size-1),bytes(other,1);",multi_body));
    missed=ps_verify_option(multi_short,1,"COUNTEREXAMPLE: write frame in tail_in_frame","--no-trusted");
    t_assert(h_has(h_out(missed),"concrete replay:"),"a shortened frame in a multi-region summary did not replay");
    let prefix_bounds="requires capacity>=32 && capacity<=268435456;requires size>=32 && size<=capacity;requires writable_bytes(code,capacity);requires disjoint_bytes(code,capacity,source,source_size);";
    let prefix_grant="ensures writable_bytes(code,size);";
    let prefix_separation="ensures disjoint_bytes(code,size,source,source_size);";
    let prefix=h_cat3(prefix_bounds,h_cat(prefix_grant,prefix_separation),"lemma fn output_prefix(code,capacity,size,source,source_size) {}");
    ps_verify_option(prefix,0,"Verified roots: 1/1","--no-trusted");
    ps_verify_option(h_replace(prefix,prefix_separation,"ensures disjoint_bytes(source,source_size,code,size);"),
        0,"Verified roots: 1/1","--no-trusted");
    let prefix_case=h_cat("requires code==4096 && capacity==64 && size==64 && source==4160 && source_size==1;",prefix);
    let wide_grant=ps_verify_option(h_replace(prefix_case,prefix_grant,"ensures writable_bytes(code,size+1);"),
        1,"COUNTEREXAMPLE: postcondition in output_prefix","--no-trusted");
    t_assert(h_has(h_out(wide_grant),"concrete replay:"),"write permission beyond the prefix did not replay");
    let wide_span=ps_verify_option(h_replace(prefix_case,prefix_separation,"ensures disjoint_bytes(code,size+1,source,source_size);"),
        1,"COUNTEREXAMPLE: postcondition in output_prefix","--no-trusted");
    t_assert(h_has(h_out(wide_span),"concrete replay:"),"overlap after a prefix extension did not replay");
    ps_verify("requires writable_bytes(p,2);modifies bytes(p,1);fn entry_bounds(p){p=p+1;return store8(p,1);}",1,"COUNTEREXAMPLE: write frame");
    ps_verify("requires writable_bytes(p,1);modifies nothing;requires flag==0;fn dead(p,flag){if flag{store8(p,1);}return 0;}",0,"Verified roots: 1/1");
    ps_verify("requires writable_bytes(p,1);ensures load8(p)==(old(flag)!=0);fn branch(p,flag){if flag{store8(p,1);}else{store8(p,0);}return 0;}",0,"Verified roots: 1/1");
    ps_verify("requires writable_bytes(p,1);ensures load8(p)==1;fn early(p,flag){if flag{store8(p,1);return 0;}store8(p,1);return 0;}",0,"Verified roots: 1/1");
    ps_verify("requires writable_bytes(p,1);requires load8(p)==0;ensures load8(p)==(old(flag)!=0);fn short_and(p,flag){return flag && store8(p,1);}",0,"Verified roots: 1/1");
    ps_verify("requires writable_bytes(p,1);requires load8(p)==0;ensures load8(p)==(old(flag)==0);fn short_or(p,flag){return flag || store8(p,1);}",0,"Verified roots: 1/1");
    ps_verify("requires writable_bytes(p,1);requires load8(p)==0;ensures load8(p)==1;fn short_bad(p,flag){return flag && store8(p,1);}",1,"COUNTEREXAMPLE: postcondition");
    // A call's returned heap is relevant on its return path; logical/branch
    // merges must still preserve the heap on paths that bypass that call.
    ps_verify("requires writable_bytes(p,1);requires load8(p)==0;ensures load8(p)==(old(flag)!=0);fn call_and(p,flag){return flag && write(p);}fn write(p){store8(p,1);return 1;}",0,"Verified roots: 1/1");
    ps_verify("requires writable_bytes(p,1);requires load8(p)==0;ensures load8(p)==(old(flag)==0);fn call_or(p,flag){return flag || write(p);}fn write(p){store8(p,1);return 1;}",0,"Verified roots: 1/1");
    ps_verify("requires writable_bytes(p,1);requires load8(p)==0;ensures load8(p)==(old(flag)!=0);fn summary_and(p,flag){return flag && write(p);}requires writable_bytes(p,1);modifies bytes(p,1);ensures load8(p)==1;ensures result==1;fn write(p){store8(p,1);return 1;}",0,"Verified roots: 2/2");
    ps_verify("requires writable_bytes(p,1);requires load8(p)==0;ensures load8(p)==(old(flag)==0);fn summary_or(p,flag){return flag || write(p);}requires writable_bytes(p,1);modifies bytes(p,1);ensures load8(p)==1;ensures result==1;fn write(p){store8(p,1);return 1;}",0,"Verified roots: 2/2");
    let bypass=ps_verify("requires writable_bytes(p,1);requires load8(p)==0;ensures load8(p)==1;fn bad_call_and(p,flag){return flag && write(p);}fn write(p){store8(p,1);return 1;}",1,"COUNTEREXAMPLE: postcondition");
    t_assert(h_has(h_out(bypass),"concrete replay:"),"skipped heap call counterexample was not replayed");
    ps_verify("requires writable_bytes(p,1);ensures load8(p)==1;fn inline(p){return set(p);}fn set(p){return store8(p,1);}",0,"Verified roots: 1/1");
    ps_verify("requires writable_bytes(p,1);modifies nothing;fn inline(p){return set(p);}fn set(p){return store8(p,1);}",1,"COUNTEREXAMPLE: write frame in inline");
    ps_verify("requires writable_bytes(p,1);ensures load8(p)==42;fn caller(p){return set(p);}requires writable_bytes(p,1);modifies bytes(p,1);ensures load8(p)==42;fn set(p){return store8(p,42);}",0,"Verified roots: 2/2");
    ps_verify("requires writable_bytes(p,1);modifies nothing;fn caller(p){return set(p);}requires writable_bytes(p,1);modifies bytes(p,1);ensures load8(p)==42;fn set(p){return store8(p,42);}",1,"COUNTEREXAMPLE: write frame in caller");
    ps_verify("requires writable_bytes(p,1);requires readable_bytes(q,1);requires disjoint_bytes(p,1,q,1);ensures load8(q)==old(load8(q));fn caller(p,q){return set(p);}requires writable_bytes(p,1);modifies bytes(p,1);ensures load8(p)==42;fn set(p){return store8(p,42);}",0,"Verified roots: 2/2");
    ps_verify("requires writable_bytes(p,1);ensures load8(p)==0;fn caller(p){return set(p);}requires writable_bytes(p,1);modifies bytes(p,1);ensures load8(p)==42;fn set(p){return store8(p,42);}",1,"COUNTEREXAMPLE: postcondition");
    ps_verify("requires writable_bytes(p,1);ensures load8(p)==42;fn caller(p){return boundary(p);}trusted;terminates;requires writable_bytes(p,1);reads bytes(p,1);modifies bytes(p,1);ensures load8(old(p))==42;fn boundary(p){return store8(p,42);}",0,"CONDITIONAL:");
    ps_verify("requires readable_bytes(p,1);reads nothing;fn caller(p){return boundary(p);}trusted;terminates;requires readable_bytes(p,1);reads nothing;modifies nothing;ensures result==load8(old(p));fn boundary(p){return 0;}",1,"UNPROVED: read frame");
    ps_verify("requires readable_bytes(p,1);ensures result==old(load8(p));spec fn byte_at(p){return load8(p);}requires readable_bytes(p,1);ensures result==byte_at(p);fn read(p){return load8(p);}",0,"Verified roots: 2/2");
    ps_verify("requires readable_bytes(p,1);fn check(p){ghost let saved=load8(p);assert saved==load8(p);return 0;}",0,"Verified roots: 1/1");
    ps_verify("requires readable_bytes(p,2);requires load8(p)==1;reads bytes(p,1);fn ordered(p){return 0;}",0,"Verified roots: 1/1");
    ps_verify("requires readable_bytes(p,2);requires load8(p+1)==1;reads bytes(p,1);fn ordered(p){return 0;}",1,"COUNTEREXAMPLE: read frame");
    ps_verify("requires writable_bytes(p,4);modifies bytes(p,4);ensures forall k in 0..4: load8(p+k)==0;fn clear(p){let i=0;invariant i>=0 && i<=4;invariant forall k in 0..4: k>=i || load8(p+k)==0;decreases 4-i;while i<4{store8(p+i,0);i=i+1;}return 0;}",0,"termination by checked loop measures");
    ps_verify("requires writable_bytes(p,4);modifies bytes(p,4);ensures forall k in 0..4: load8(p+k)==0;fn wrong(p){let i=0;invariant i>=0 && i<=4;invariant forall k in 0..4: k>=i || load8(p+k)==0;decreases 4-i;while i<4{store8(p+i,1);i=i+1;}return 0;}",1,"COUNTEREXAMPLE: invariant preservation");
    ps_verify("requires writable_bytes(p,1);modifies bytes(p,1);ensures load8(p)==3;fn loop(p){let i=0;store8(p,0);invariant i>=0 && i<=3;invariant load8(p)==i;decreases 3-i;while i<3{step(p);i=i+1;}return 0;}requires writable_bytes(p,1);requires load8(p)<3;modifies bytes(p,1);ensures load8(p)==old(load8(p))+1;fn step(p){return store8(p,load8(p)+1);}",0,"Verified roots: 2/2");
    ps_verify("global g=0;requires writable_bytes(g,2);reads g;modifies g,bytes(g,1);fn move(){g=g+1;return store8(g,1);}",1,"COUNTEREXAMPLE: write frame");
    ps_verify("global g=0;requires writable_bytes(g,2);reads g,bytes(g,1);modifies g,bytes(g,1);ensures load8(old(g))==42;fn move(){store8(g,42);g=g+1;return 0;}",0,"Verified roots: 1/1");
    ps_verify("ensures readable_bytes(0,0) && writable_bytes(-1,0) && disjoint_bytes(0,0,0,0);fn empty(){return 0;}",0,"Verified roots: 1/1");
    ps_verify("ensures !readable_bytes(0,1) && !readable_bytes(0x7fffffffffffffff,2);fn invalid(){return 0;}",0,"Verified roots: 1/1");
    ps_verify("modifies bytes(0,1);fn invalid(){return 0;}",1,"COUNTEREXAMPLE: memory frame validity");
    ps_bad("modifies bytes(p);fn main(p){return 0;}","expected token");
    ps_bad("reads bytes(p,1);reads nothing;fn main(p){return 0;}","nothing cannot be mixed");
    ps_bad("requires readable_bytes(p);fn main(p){return 0;}","wrong memory operation argument count");
    ps_bad("ensures store8(p,1);fn main(p){return 0;}","proof expressions cannot modify or allocate memory");
    let program="requires writable_bytes(p,8);modifies bytes(p,8);ensures result==old(v);fn roundtrip(p,v){store64(p,v);return load64(p);}fn main(){let p=alloc(8);if p<0{return 1;}return roundtrip(p,42)!=42;}";
    t_native(program,0,"");h_check(h_run(h_args(t_compiler,t_fixture,0,0,0,0)),0,"");t_checks=t_checks+1;
    let annotated=h_sha(t_binary);t_program("fn roundtrip(p,v){store64(p,v);return load64(p);}fn main(){let p=alloc(8);if p<0{return 1;}return roundtrip(p,42)!=42;}");t_compile();
    t_assert(h_equal(annotated,h_sha(t_binary)),"memory annotation erasure changed executable bytes");
    t_program("requires writable_bytes(p,1);ensures load8(p)==0;fn wrong(p){return store8(p,1);}");
    let limited=h_run(h_args(t_compiler,"verify",t_fixture,"--budget=1",0,0));h_check(limited,1,0);t_checks=t_checks+1;
    t_assert(h_has(h_out(limited),"UNPROVED:") && !h_has(h_out(limited),"COUNTEREXAMPLE:"),"memory exhaustion became an executable counterexample");
    // Static read-only string literals.
    ps_verify("requires v>=0 && v<16;reads nothing;modifies nothing;ensures (result>=48 && result<=57)||(result>=97 && result<=102);fn hex_lit(v){return load8(\"0123456789abcdef\"+v);}",0,"Verified roots: 1/1");
    ps_verify("requires v>=0 && v<64;reads nothing;modifies nothing;ensures (result>=65 && result<=90)||(result>=97 && result<=122)||(result>=48 && result<=57)||result==45||result==95;fn b64_lit(v){return load8(\"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_\"+v);}",0,"Verified roots: 1/1");
    ps_verify("reads nothing;modifies nothing;ensures result==0;fn nul_lit(){return load8(\"abc\"+3);}",0,"Verified roots: 1/1");
    let lit_oob=ps_verify("reads nothing;modifies nothing;fn oob_lit(){return load8(\"abc\"+4);}",1,"COUNTEREXAMPLE: memory read safety");
    t_assert(h_has(h_out(lit_oob),"concrete replay:"),"string literal OOB read did not replay");
    let lit_wr=ps_verify("verify;fn wr_lit(){store8(\"abc\",65);return 0;}",1,"COUNTEREXAMPLE: memory write safety");
    t_assert(h_has(h_out(lit_wr),"concrete replay:"),"string literal write did not replay");
    ps_verify("reads nothing;modifies nothing;ensures load8(\"\\n\\r\\t\\0\\\\\\\"\")==10 && load8(\"\\n\\r\\t\\0\\\\\\\"\"+1)==13 && load8(\"\\n\\r\\t\\0\\\\\\\"\"+2)==9 && load8(\"\\n\\r\\t\\0\\\\\\\"\"+3)==0 && load8(\"\\n\\r\\t\\0\\\\\\\"\"+4)==92 && load8(\"\\n\\r\\t\\0\\\\\\\"\"+5)==34 && load8(\"\\n\\r\\t\\0\\\\\\\"\"+6)==0;fn esc_lit(){return 0;}",0,"Verified roots: 1/1");
    ps_verify("reads nothing;modifies nothing;ensures result==0x6867666564636261;fn qword_lit(){return load64(\"abcdefgh\");}",0,"Verified roots: 1/1");
    ps_verify("requires len>=0 && len<=4096;requires readable_bytes(src,len);requires writable_bytes(dst,len*2+1);requires disjoint_bytes(src,len,dst,len*2+1);reads bytes(src,len);reads bytes(dst,len*2+1);modifies bytes(dst,len*2+1);ensures result==old(len)*2;ensures load8(dst+old(len)*2)==0;fn hex_enc(src,len,dst){let i=0;invariant i>=0 && i<=len;decreases len-i;while i<len{let b=load8(src+i);store8(dst+i*2,load8(\"0123456789abcdef\"+((b>>4)&15)));store8(dst+i*2+1,load8(\"0123456789abcdef\"+(b&15)));i=i+1;}store8(dst+len*2,0);return len*2;}",0,"Verified roots: 1/1");
    ps_verify("requires readable_bytes(s,n) && n>=1;reads bytes(s,n);modifies nothing;ensures result==load8(s);fn first_byte(s,n){return load8(s);}reads nothing;modifies nothing;ensures result==97;fn pass_lit(){return first_byte(\"abc\",3);}",0,"Verified roots: 2/2");
    ps_verify("requires load8(\"abc\")==98;verify;fn bad_lit(){return 0;}",1,"VACUOUS: requirements are unsatisfiable");
    let lit_src="requires v>=0 && v<3;reads nothing;modifies nothing;ensures result>0;fn ch(v){return load8(\"abc\"+v);}fn main(){return ch(1);}";
    t_native(lit_src,98,"");h_check(h_run(h_args(t_compiler,t_fixture,0,0,0,0)),98,"");t_checks=t_checks+1;
    let lit_sha=h_sha(t_binary);t_program("fn ch(v){return load8(\"abc\"+v);}fn main(){return ch(1);}");t_compile();
    t_assert(h_equal(lit_sha,h_sha(t_binary)),"string literal annotation erasure changed executable bytes");
    return t_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
