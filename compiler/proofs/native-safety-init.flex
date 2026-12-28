// Startup only emits fixed near branches, before function branch relaxation.
// Model their four-byte fixups and check each resolved destination below.
import "native-safety-writer.flex";
import "../native-safety-init.flex";

fn jump(op) {
    emit(15);emit(op);
    let at=output_size;emit32(0);
    return at;
}
fn patch_jump(at) {return nx_store_disp(at,at,output_size);}
fn sf_advance(p,to) {
    return sf_4(p)==0x08c48349 && sf_3(p+4)==0xcdff49
        && load8(p+7)==15 && load8(p+8)==133 && sf_target(p+9)==to;
}

ensures !result || (address>=8 && address<used && used<=268435456);
ensures !result || (n>0 && n<=used-address && count>=0 && count<4194302);
ensures !result || ((result&0xffffffff)==address && result>>32==n);
ensures count<0 || count>=4194302 || address<8 || address>=used
    || used>268435456 || n<=0 || n>used-address || result>0;
fn sf_static_range(address,n,used,count) {
    return nm_static_range(address,n,used,count);
}

// The metadata reserve must precede every publication. A negative errno or
// zero mapping exits before storing the directory address in private data.
requires data>=12288 && data<=268435456-56;
requires writable_bytes(8192,51);
modifies output_size,nx_failure,nm_directory,nm_next,nm_depth,bytes(8192,51);
ensures output_size==8243;
ensures (result!=0)==(mapped>0);
ensures !result || result==mapped;
fn sf_start_directory(data,mapped) {
    let p=8192;sf_begin(data);nm_start_directory();
    let field=load8(p)==190 && sf_4(p+1)==69206016;assert field;
    field=sf_3(p+5)==0xbaff31 && sf_4(p+8)==3;assert field;
    field=load8(p+12)==65 && load8(p+13)==186 && sf_4(p+14)==34;assert field;
    field=sf_3(p+18)==0xc0c749 && sf_4(p+21)==0xffffffff;assert field;
    field=sf_4(p+25)==0xb8c93145 && sf_4(p+29)==9;assert field;
    field=load8(p+33)==15 && load8(p+34)==5 && sf_3(p+35)==0xc08548;assert field;
    field=sf_failure(p+38,142) && sf_3(p+44)==0x058948 && sf_target(p+47)==data+8;assert field;
    if mapped<=0 {return 0;}
    return mapped;
}

// The literal table and argv walk use the same eight-byte step.
requires count>=1 && count<4194304 && i>=0 && i<count;
ensures i*8>=0 && i*8+8<=count*8 && count-i>0;
ensures (count-i)-1==count-(i+1);
lemma fn sf_next_record(count,i) {}

// Every successful iteration advances by one descriptor, consumes exactly
// one ID and leaves the heap bit clear. Zero literals skip the loop.
requires data>=12288 && data<=268435456-56;
requires publish>=4096 && publish<8192 && writable_bytes(8192,63);
requires count>=0 && count<=4194302;
requires i>=0 && i<=count;
modifies output_size,bytes(8192,63);
ensures output_size==8255;
ensures (result!=0)==(i<count);
ensures !result || (result==((i+1)<<40) && result<0x4000000000000000);
fn sf_start_literals(data,publish,count,i) {
    let p=8192;output_size=p;
    nm_start_literals(data,data+32,data+40,publish);
    let field=sf_3(p)==0x1d8d48 && sf_target(p+3)==data;assert field;
    field=sf_3(p+7)==0x258b4c && sf_target(p+10)==data+32 && sf_3(p+14)==0xdc0149;assert field;
    field=sf_3(p+17)==0x2d8b4c && sf_target(p+20)==data+40;assert field;
    field=sf_3(p+24)==0xed854d && load8(p+27)==15 && load8(p+28)==132 && sf_target(p+29)==p+63;assert field;
    field=sf_4(p+33)==0x243c8b41 && sf_3(p+37)==0xdf0148;assert field;
    field=sf_4(p+40)==0x24748b41 && load8(p+44)==4;assert field;
    field=load8(p+45)==232 && sf_target(p+46)==publish && sf_advance(p+50,p+33);assert field;
    if i==count {return 0;}
    assert i<count;
    proof {sf_next_record(count,i);}
    return nm_handle(i+1);
}

// Linux supplies argc non-null pointers followed by a null word. Each
// argument replaces exactly one pointer. No iteration touches the sentinel.
// The returned length includes that sentinel and excludes the environment.
requires data>=12288 && data<=268435456-56;
requires publish>=4096 && publish<8192 && writable_bytes(8192,96);
modifies output_size,nx_failure,nm_directory,nm_next,nm_depth,bytes(8192,96);
ensures output_size==8288;
ensures (result>0)==(argc>=0 && argc<4194304);
ensures !result || (result==8*(argc+1) && result<=33554432);
fn sf_start_argv(data,publish,argc) {
    let p=8192;sf_begin(data);
    nm_start_argv(data+48,publish);
    let field=sf_4(p)==0x242c8b4c && sf_4(p+4)==0x24648d4c && load8(p+8)==8;assert field;
    field=sf_3(p+9)==0xfd8149 && sf_4(p+12)==4194304 && sf_failure(p+16,131);assert field;
    field=sf_3(p+22)==0xe7894c && sf_4(p+25)==0xed348d4a;assert field;
    field=load8(p+33)==232 && sf_target(p+34)==publish;assert field;
    field=sf_3(p+38)==0x058948 && sf_target(p+41)==data+48;assert field;
    field=sf_3(p+45)==0xed854d && load8(p+48)==15 && load8(p+49)==132 && sf_target(p+50)==p+96;assert field;
    field=sf_4(p+54)==0x243c8b49 && load8(p+58)==49 && load8(p+59)==246;assert field;
    field=sf_3(p+60)==0xc6ff48 && sf_4(p+63)==0xff377c80 && load8(p+67)==0;assert field;
    field=load8(p+68)==15 && load8(p+69)==133 && sf_target(p+70)==p+60;assert field;
    field=load8(p+74)==232 && sf_target(p+75)==publish && sf_4(p+79)==0x24048949;assert field;
    field=sf_advance(p+83,p+54);assert field;
    if argc<0 || argc>=sf_4(p+12) {return 0;}
    return (argc<<3)+sf_4(p+29);
}

// The vector takes one ID after the literals. In iteration i, the new ID
// follows that vector and all previous arguments. Publication fails closed
// when even one more entry would exhaust the directory.
requires count>=0 && count<=4194302 && argc>=1 && argc<4194304;
requires i>=0 && i<argc;
ensures (result!=0)==(count+i<=4194301);
ensures !result || (result>>40)==count+i+2;
ensures !result || (result>0 && result<0x4000000000000000);
fn sf_arg_id(count,argc,i) {
    let cursor=count+2+i;
    proof {sf_next_record(argc,i);}
    assert 8*argc+8==8*(argc+1);
    if cursor>=nm_limit() {return 0;}
    return nm_handle(cursor);
}

// Model one step of the scan, with the index of the first NUL supplied by
// the kernel string contract. All x86-64 Linux arguments include this byte.
requires nul>=0 && nul<131072 && i>=0 && i<=nul;
requires b>=0 && b<=255 && (b==0)==(i==nul);
ensures result==i+1 && result>0 && result<=nul+1 && !(result>>32);
ensures (result==nul+1)==(b==0);
ensures !b || (nul-result>=0 && nul-result<nul-i);
fn sf_arg_scan(nul,i,b) {return i+1;}
