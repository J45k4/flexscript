// Compile this runner with a native Flexscript compiler, then pass it the
// compiler(s) to test. No external ELF reader, linker or test library is used.
// From the repository root, run build/tools/test-native-elf build/stage2.
import "lib/native-harness.flex";

fn elf_check(ok,message) {
    if !ok {h_print(2,h_cat(t_binary,"\n"));}
    return t_assert(ok,message);
}
fn elf_u16(p) {return load8(p)|(load8(p+1)<<8);}
fn elf_page(n) {return (n+4095)/4096*4096;}
fn elf_zero(p,n) {
    let i=0;
    while i<n {if load8(p+i) {return 0;}i=i+1;}
    return 1;
}

fn elf_ph(file,size,index,kind,flags) {
    let p=file+64+index*56;
    elf_check(load64(p)==(kind|(flags<<32)),h_cat("unexpected type or permissions at PHDR ",h_int(index)));
    let off=load64(p+8);
    let length=load64(p+32);
    elf_check(off>=0 && off<=size && load64(p+16)==off && load64(p+24)==off && length>=0 && length<=size-off &&
        load64(p+40)>=length,"invalid program header range or PIE virtual address");
    if kind==1 {
        elf_check(off%4096==0 && load64(p+48)==4096,"unaligned PT_LOAD");
    }
    return p;
}

fn elf_tag(table,size,tag) {
    let i=0;
    while i<size {
        if load64(table+i)==tag {return load64(table+i+8);}
        if !load64(table+i) {return -1;}
        i=i+16;
    }
    return -1;
}

fn elf_dynamic(file,size,rw) {
    let ph=elf_ph(file,size,0,6,4);
    elf_check(load64(ph+8)==64 && load64(ph+32)==8*56 && load64(ph+40)==8*56,"invalid PT_PHDR");
    let interp=elf_ph(file,size,1,3,4);
    elf_check(load64(interp+32)==28 && load64(interp+8)<=4096-28 &&
        h_bytes(file+load64(interp+8),"/lib64/ld-linux-x86-64.so.2",28),"invalid PT_INTERP");
    let dynamic=elf_ph(file,size,5,2,6);
    let relro=elf_ph(file,size,6,0x6474e552,4);
    elf_check(load64(relro+8)==rw && load64(relro+32)==4096 && load64(relro+40)==4096,"incomplete PT_GNU_RELRO");
    let table=file+rw;
    let n=load64(dynamic+32);
    elf_check(load64(dynamic+8)==rw && n>=16 && n<=256 && n%16==0 && load64(dynamic+40)==n &&
        elf_tag(table,n,0)==0,"PT_DYNAMIC must fit before the GOT in RELRO");
    let flags=elf_tag(table,n,30);
    let flags1=elf_tag(table,n,0x6ffffffb);
    elf_check(flags>=0 && (flags&8) && flags1>=0 && (flags1&0x08000001)==0x08000001,
        "missing DF_BIND_NOW, DF_1_NOW or DF_1_PIE");
    elf_check(elf_tag(table,n,22)==-1 && !(flags&4),"text relocations requested");
    elf_check(elf_tag(table,n,23)==-1 && elf_tag(table,n,2)==-1 && elf_tag(table,n,17)==-1,
        "unexpected PLT or REL relocations");
    let rela=elf_tag(table,n,7);
    elf_check(rela>=512 && rela<=4096-72 && elf_tag(table,n,8)==72 && elf_tag(table,n,9)==24,
        "missing DT_RELA records in the read-only header page");
    // R_X86_64_GLOB_DAT is resolved at load time. The fixture checks the
    // original addresses against dlsym and checks they survive a C call.
    let i=0;
    while i<3 {
        let r=file+rela+i*24;
        elf_check(load64(r)==rw+256+i*8 && (load64(r+8)&0xffffffff)==6 &&
            (load64(r+8)>>32)>0 && !load64(r+16),"expected eager GOT relocation inside RELRO");
        elf_check(!load64(table+256+i*8),"nonzero GOT slot before relocation");
        i=i+1;
    }
    return 0;
}

fn elf_layout(file,size,dynamic) {
    let count=4+4*dynamic;
    elf_check(size>=64+count*56 && load8(file)==127 && h_bytes(file+1,"ELF",3) &&
        load8(file+4)==2 && load8(file+5)==1 && load8(file+6)==1 && elf_u16(file+18)==62 &&
        (load64(file+20)&0xffffffff)==1,"expected ELF64 x86-64");
    elf_check(elf_u16(file+16)==3,"native executable must be ET_DYN (PIE)");
    elf_check(load64(file+32)==64 && elf_u16(file+52)==64 && elf_u16(file+54)==56 &&
        elf_u16(file+56)==count,"unexpected program header table");
    let ro=elf_ph(file,size,2*dynamic,1,4);
    let rx=elf_ph(file,size,2*dynamic+1,1,5);
    let data=elf_ph(file,size,2*dynamic+2,1,6);
    let stack=elf_ph(file,size,count-1,0x6474e551,6);
    elf_check(!load64(stack+32) && !load64(stack+40),"unexpected PT_GNU_STACK contents");
    elf_check(!load64(ro+8) && load64(ro+32)==4096 && load64(ro+40)==4096,"headers must occupy one R page");
    let code=load64(rx+32);
    let entry=load64(file+24);
    elf_check(load64(rx+8)==4096 && load64(rx+40)==code && entry>=4096 && entry<4096+code,
        "entry point outside the RX code segment");
    let rw=load64(data+8);
    let bytes=load64(data+32);
    elf_check(rw==elf_page(4096+code) && rw+bytes==size && bytes>4096*dynamic,"missing or overlapping mutable data");
    elf_check(load64(data+40)==elf_page(bytes)+4096,"missing zero-fill guard page");
    elf_check(elf_zero(file+4096+code,rw-4096-code),"nonzero padding after code replay");
    elf_check(elf_zero(file+rw+4096*dynamic,8),"invalid initial data word");
    if dynamic {elf_dynamic(file,size,rw);}
    return data;
}

fn elf_delimiter(p,separator) {
    while load8(p) && load8(p)!=separator {p=p+1;}
    h_assert(load8(p)==separator,"malformed /proc/self/maps");
    return p;
}
fn elf_address(p,end) {
    h_assert(end>p && end-p<=16,"invalid maps address width");
    let n=0;
    while p<end {
        let c=load8(p);
        if c>=48 && c<=57 {n=n*16+c-48;}
        else {h_assert(c>=97 && c<=102,"invalid maps address");n=n*16+c-87;}
        p=p+1;
    }
    return n;
}
fn elf_maps(p) {
    let rows=h_vec();
    let wx=0;
    while load8(p) {
        let dash=elf_delimiter(p,45);
        let flags=elf_delimiter(dash+1,32)+1;
        let end=elf_delimiter(flags,10);
        h_assert(end>=flags+5 && load8(flags+4)==32,"missing map permissions");
        if load8(flags+1)==119 && load8(flags+2)==120 {wx=1;}
        // libc can also create a brk heap, separate from Flexscript's alloc().
        if end-flags>=7 && h_bytes(end-7," [heap]",7) && !h_bytes(flags,"rw-p",4) {
            elf_check(0,"unexpected permissions on the brk heap");
        }
        let row=h_take(24);
        store64(row,elf_address(p,dash));
        store64(row+8,elf_address(dash+1,flags-1));
        store64(row+16,flags);
        h_add(rows,row);
        p=end+1;
    }
    elf_check(!wx,"simultaneous writable and executable mapping");
    return rows;
}

// Permit split or coalesced VMAs, but require coverage of the entire range.
fn elf_range(rows,start,size,perms,what) {
    let end=start+size;
    let i=0;
    while i<h_count(rows) && start<end {
        let row=h_at(rows,i);
        if load64(row)<=start && start<load64(row+8) {
            let actual=load64(row+16);
            if !h_bytes(actual,perms,4) {
                elf_check(0,h_cat3(what," has permissions ",h_slice(actual,4)));
            }
            start=load64(row+8);
        }
        i=i+1;
    }
    elf_check(start>=end,h_cat(what," is partially or entirely unmapped"));
    return 0;
}

fn elf_run(file,data,dynamic,maps) {
    let args=h_args(t_binary,0,0,0,0,0);
    if maps {h_add(args,"--maps");}
    let child=h_run(args);
    if h_status(child) {h_print(2,h_cat(t_binary,"\n"));}
    h_check(child,0,0);
    let n=h_size(load64(child+16));
    let report=h_out(child);
    elf_check(n>=72 && (n>72)==maps,"missing native probe report or maps snapshot");
    let base=load64(report)-64;
    elf_check(base>0 && base%4096==0 && load64(report+8)==56 && load64(report+16)==elf_u16(file+56) &&
        load64(report+32)==base+load64(file+24),"AT_PHDR and AT_ENTRY disagree with the file");
    elf_check((load64(report+24)!=0)==dynamic,"unexpected dynamic loader in AT_BASE");
    let rw=base+load64(data+8);
    let mutable=rw+dynamic*4096;
    let guard=rw+load64(data+40)-4096;
    let end=rw+load64(data+32);
    let a=load64(report+56);
    let b=load64(report+64);
    elf_check(a>=mutable && a<=end-6 && b>=mutable && b<=end-6 && a!=b,"literals outside the mutable PT_LOAD");
    if maps {
        let rows=elf_maps(report+72);
        elf_range(rows,base,4096,"r--p","ELF headers");
        elf_range(rows,base+4096,rw-base-4096,"r-xp","code");
        if dynamic {elf_range(rows,rw,4096,"r--p","relocated GOT and .dynamic");}
        elf_range(rows,mutable,guard-mutable,"rw-p","globals and strings");
        elf_range(rows,guard,4096,"r--p","stack protector guard");
        elf_range(rows,load64(report+40),8,"rw-p","initial stack");
        elf_range(rows,load64(report+48),4096,"rw-p","alloc heap");
    }
    return base;
}

fn elf_readable(path) {
    let fd=syscall(2,path,0x80000,0,0,0,0);
    if fd>=0 {h_close(fd);return 1;}
    h_assert(fd==-2 || fd==-13 || fd==-1,h_cat("cannot open ",path));
    return 0;
}

// Each addition reads and writes a global through RIP-relative operands.
// Measure the two instruction sequences so prologue and adapter sizes can
// change independently of the page boundary under test.
fn elf_code_case(mode,dynamic,adds,stores) {
    let mark=h_mark();
    let src=h_buffer();
    h_text(src,"global value=4294967297;global want=");
    h_text(src,h_int(4294967297+42*adds));
    h_text(src,";fn main(){");
    if dynamic {h_text(src,"if !ffi_open(0){return 1;}");}
    h_text(src,h_repeat("value=4294967297;",stores));
    h_text(src,h_repeat("value=value+42;",adds));
    h_text(src,"if value!=want {return 2;}return 42;}");
    t_program(h_data(src));
    h_ok(h_args(t_compiler,"--native-pipeline",mode,t_fixture,"-o",t_binary));
    let image=h_read(t_binary);
    let data=elf_layout(image,h_file_size,dynamic);
    let bytes=load64(data-56+32);
    h_check(h_run(h_args(t_binary,0,0,0,0,0)),42,"");
    h_reset(mark);
    return bytes;
}

// Cross an RX page boundary with more than 4,096 references. This also
// exercises relocation table growth, replay and the copy of earlier sites.
fn elf_code_boundaries(mode,dynamic) {
    let base=elf_code_case(mode,dynamic,0,0);
    let add=elf_code_case(mode,dynamic,1,0)-base;
    let store=elf_code_case(mode,dynamic,0,1)-base;
    elf_check(add>0 && store>0,"missing code boundary calibration");
    let delta= -1;
    while delta<=1 {
        let target=65536+delta;
        let remaining=target-base;
        let stores=0;
        while stores<add && remaining%add {
            remaining=remaining-store;
            stores=stores+1;
        }
        elf_check(remaining%add==0 && remaining/add>2048,"cannot construct RX boundary fixture");
        elf_check(elf_code_case(mode,dynamic,remaining/add,stores)==target,"unexpected RX extent");
        delta=delta+1;
    }
    return 0;
}

// End the mutable pool one byte before, at and one byte after a page
// boundary. The last byte is the literal terminator, writable even when
// it is the only file-backed byte on the page preceding the guard.
fn elf_boundaries(mode,dynamic) {
    let extra="";
    if dynamic {extra="if !ffi_open(0) {return 1;}";}
    let path=h_join(t_work,"boundary.flex");
    let delta= -1;
    while delta<=1 {
        let length=4096+delta-8-1;
        let src=h_buffer();
        h_text(src,"fn main(){");h_text(src,extra);
        h_text(src,"let p=\"");h_text(src,h_repeat("x",length));h_text(src,"\";");
        h_text(src,h_cat3("let end=p+",h_int(length),";"));
        h_text(src,"if load8(end) || load8(end-1)!=120 {return 2;}store8(end,42);return load8(end);}");
        h_save(path,h_data(src));
        h_ok(h_args(t_compiler,"--native-pipeline",mode,path,"-o",t_binary));
        let image=h_read(t_binary);
        let data=elf_layout(image,h_file_size,dynamic);
        elf_check(load64(data+32)==4096*dynamic+4096+delta,"unexpected mutable pool extent");
        h_check(h_run(h_args(t_binary,0,0,0,0,0)),42,"");
        delta=delta+1;
    }
    return 0;
}
fn suite(compiler) {
    tn_init(compiler);
    let maps=elf_readable("/proc/self/maps");
    if !maps {h_print(1,"SKIP mapping checks (/proc/self/maps unavailable)\n");}
    let policy="/proc/sys/kernel/randomize_va_space";
    let aslr=elf_readable(policy) && h_number(h_trim(h_read(policy)))>0;
    let persona=syscall(135,0xffffffff,0,0,0,0,0);
    if persona>=0 && (persona&0x40000) {aslr=0;} // ADDR_NO_RANDOMIZE
    if !aslr {h_print(1,"SKIP load-base variation (ASLR disabled or policy unavailable)\n");}
    let modes=h_args("default","ir","direct","legacy-ir","registers",0);
    let i=0;
    while i<h_count(modes)*2 {
        let mark=h_mark();
        let dynamic=i%2;
        let kind="static";
        if dynamic {kind="dynamic";}
        let mode=h_at(modes,i/2);
        t_binary=h_join(t_work,h_cat3(mode,"-",kind));
        let args=h_args(t_compiler,0,0,0,0,0);
        if i>=2 {h_add(args,"--native-pipeline");h_add(args,mode);}
        h_add(args,h_cat3("tests/native-elf/",kind,".flex"));
        h_add(args,"-o");h_add(args,t_binary);
        h_ok(args);
        let file=h_read(t_binary);
        let data=elf_layout(file,h_file_size,dynamic);
        // Check real write faults even when /proc/self/maps is unavailable.
        let writes=h_run(h_args(t_binary,"--writes",0,0,0,0));
        if h_status(writes) {h_print(2,h_cat(t_binary,"\n"));}
        h_check(writes,0,0);
        elf_check(h_equal(h_out(writes),"writes passed\n"),"missing write probe result");
        let first=elf_run(file,data,dynamic,maps);
        if aslr {
            let second=elf_run(file,data,dynamic,maps);
            let third=elf_run(file,data,dynamic,maps);
            elf_check(first!=second || first!=third,"PIE load base did not vary across execve calls");
        }
        if i>=2 {elf_boundaries(mode,dynamic);elf_code_boundaries(mode,dynamic);}
        h_reset(mark);
        i=i+1;
    }
    return tn_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
