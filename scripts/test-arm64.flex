// Native Linux host tests for the static ARM64 PIE and the Android object.
// The ELF reader and instruction checks are independent of compiler modules.
import "lib/arm64-image.flex";

global ta_qemu=0;
fn ta_compile(source) {
    h_ok(h_args(t_compiler,"--target","linux-arm64",source,"-o",t_binary));
    let file=h_read(t_binary);
    ta_layout(file,h_file_size);
    return file;
}
fn ta_run(mode,status,expected) {
    let p=h_run(h_args(ta_qemu,t_binary,mode,0,0,0));
    if h_status(p)!=status && mode {h_print(2,h_cat3("ARM64 probe ",mode,"\n"));}
    h_check(p,status,expected);t_checks=t_checks+1;
    return p;
}

// The runner consumes the probe's raw report without logging any guard word.
fn ta_report(file,size) {
    let child=ta_run("r",0,0);
    let report=h_out(child);
    t_assert(h_size(load64(child+16))==56,"missing ARM64 runtime report");
    let bias=load64(report)-64;let data=bias+load64(file+176+8);
    t_assert(bias>0 && !(bias&4095) && !load64(report+8) && load64(report+16)==bias+load64(file+24),
        "AT_PHDR, AT_BASE and AT_ENTRY disagree with the static PIE");
    let first=load64(report+24);let second=load64(report+32);
    t_assert(first!=second && first>=data && first<=bias+size-4 && second>=data && second<=bias+size-4,
        "literal addresses outside writable data");
    t_assert(load64(report+40)==bias+ta_round(size) && load64(report+48)!=0,"invalid runtime guard");
    return report;
}

fn ta_hex(p,end) {
    h_assert(p<end && end-p<=16,"invalid maps address");
    let value=0;
    while p<end {
        let c=load8(p);p=p+1;
        if c>=48 && c<=57 {value=value*16+c-48;}
        else {h_assert(c>=97 && c<=102,"invalid maps digit");value=value*16+c-87;}
    }
    return value;
}
fn ta_mapping(text,address,permissions) {
    let p=text;
    while load8(p) {
        let first=p;
        while load8(p) && load8(p)!=45 {p=p+1;}
        h_assert(load8(p)==45,"missing maps range");
        let lo=ta_hex(first,p);p=p+1;first=p;
        while load8(p) && load8(p)!=32 {p=p+1;}
        h_assert(load8(p)==32,"missing maps permissions");
        let hi=ta_hex(first,p);p=p+1;
        if address>=lo && address<hi {
            return t_assert(h_bytes(p,permissions,4),h_cat("expected mapping ",permissions));
        }
        while load8(p) && load8(p)!=10 {p=p+1;}
        if load8(p) {p=p+1;}
    }
    return t_assert(0,h_cat("missing mapping ",permissions));
}
fn ta_maps() {
    let p=h_run(h_args(ta_qemu,t_binary,"m",0,0,0));
    if h_status(p)==75 {h_print(1,"SKIP guest /proc/self/maps unavailable\n");return 0;}
    h_check(p,0,0);
    t_assert(h_size(load64(p+16))>72,"empty guest maps");
    let report=h_out(p);let text=report+72;
    ta_mapping(text,load64(report),"r--p"); // headers
    ta_mapping(text,load64(report+16),"r-xp"); // entry
    ta_mapping(text,load64(report+24),"rw-p"); // literal
    ta_mapping(text,load64(report+40),"r--p");
    ta_mapping(text,load64(report+40)+65535,"r--p");
    ta_mapping(text,load64(report+56),"rw-p"); // initial stack
    ta_mapping(text,load64(report+64),"rw-p"); // anonymous heap
    return 0;
}

// Single instruction fault injection in a disposable copy. The unmodified
// ELF is restored in memory after each run.
fn ta_fault(file,size,offset,before,after,status) {
    let p=file+65536+offset;
    t_assert(ta_u32(p)==before,"startup instruction moved");
    ta_put(p,after);h_save_bytes(t_binary,file,size,493);
    ta_run("r",status,"");ta_put(p,before);
    return 0;
}
fn ta_startup(file,size) {
    // Unknown syscall, short read, an apparent full read into untouched
    // zero-fill, unaligned mprotect, and an unexpected positive seal result.
    ta_fault(file,size,36,0xd28022c8,0xd29fffe8,127);
    ta_fault(file,size,28,0xd2800101,0xd28000e1,127);
    ta_fault(file,size,40,0xd4000001,0xd2800100,127);
    ta_fault(file,size,72,0xaa0903e0,0xd2800020,127);
    ta_fault(file,size,88,0xd4000001,0xd2800020,127);
    // Were exit_group to return, the next instruction must still trap.
    ta_put(file+65536+40,0xd2800100);
    ta_fault(file,size,8,0xd4000001,0xd503201f,-5);
    ta_put(file+65536+40,0xd4000001);

    // Replace the first SVC with BL to a stub in RX padding. The first
    // invocation marks the zero-fill word and returns -EINTR. A retry must
    // reach the real getrandom, followed by sealing and a normal main call.
    let rx=file+120;let n=load64(rx+32);let stub=file+65536+n;
    t_assert(65536+n+32<=load64(file+176+8),"no RX padding for one-shot EINTR probe");
    ta_put(stub,0xf940012a);ta_put(stub+4,0xb500008a); // LDR x10,[x9]; CBNZ x10,+16
    ta_put(stub+8,0xf9000121);ta_put(stub+12,0x92800060); // STR x1,[x9]; MOV x0,#-4
    ta_put(stub+16,0xd65f03c0);ta_put(stub+20,0xd4000001);ta_put(stub+24,0xd65f03c0);
    ta_put(file+65536+40,0x94000000|((n-40)/4));
    store64(rx+32,n+28);store64(rx+40,n+28);
    h_save_bytes(t_binary,file,size,493);
    let report=ta_report(file,size);
    t_assert(load64(report+48)!=8,"interrupted getrandom did not replace the marker");
    return 0;
}
fn ta_probe() {
    let file=ta_compile("tests/arm64/pie.flex");let size=h_file_size;
    h_ok(h_args(t_compiler,"--target","aarch64","tests/arm64/pie.flex","-o",t_binary));
    let alias=h_read(t_binary);
    t_assert(size==h_file_size && h_bytes(file,alias,size),"non-deterministic aarch64 alias");
    if !ta_qemu {return 0;}
    let first=ta_report(file,size);let second=ta_report(file,size);let third=ta_report(file,size);
    t_assert(load64(first+48)!=load64(second+48) || load64(first+48)!=load64(third+48),
        "process guard repeated across executions");
    if load64(first)!=load64(second) || load64(first)!=load64(third) {
        h_print(1,"Observed varying ARM64 PIE load addresses under QEMU\n");
    }else {h_print(1,"QEMU used a fixed guest base. Runtime ASLR variation was not observed.\n");}
    ta_maps();
    ta_run("h",-11,"");ta_run("t",-11,""); // header and text
    ta_run("g",-11,"");ta_run("z",-11,""); // first and last guard byte
    ta_run("c",127,""); // main's saved canary actually overwritten
    return ta_startup(file,size);
}

// Calibrate lengths from generated code, then make RX end immediately
// before, at and after a 64 KiB boundary. A wider MOV costs one more word.
fn ta_code_case(small,wide) {
    let mark=h_mark();
    let src=h_buffer();h_text(src,"global g=0;fn main(){");
    h_text(src,h_repeat("g=65537;",wide));h_text(src,h_repeat("g=1;",small));
    h_text(src,"g=42;return g;}");t_program(h_data(src));
    let file=ta_compile(t_fixture);
    let n=load64(file+120+32);
    if ta_qemu {ta_run(0,42,"");}
    h_reset(mark);return n;
}
fn ta_boundaries() {
    let empty=ta_code_case(0,0);
    let narrow=ta_code_case(1,0)-empty;
    let wide=ta_code_case(0,1)-empty;
    t_assert(narrow>0 && wide==narrow+4,"ARM64 code boundary calibration");
    ta_crossings=0;
    let delta= -4;
    // Four successive word positions cover every alignment of the
    // repeated ADRP relative to the 16-byte store sequence.
    while delta<=8 {
        let remaining=65536+delta-empty;let count=0;
        while count<narrow && remaining%narrow {remaining=remaining-wide;count=count+1;}
        t_assert(remaining>0 && !(remaining%narrow),"cannot form exact RX boundary");
        t_assert(ta_code_case(remaining/narrow,count)==65536+delta,"unexpected RX length");
        delta=delta+4;
    }
    t_assert(ta_crossings>0,"did not exercise ADRP at the last word of a 4 KiB page");

    // The string terminator occupies the last file-backed data byte.
    // The compiler reserves sixteen bytes before the first literal.
    delta= -8;
    while delta<=8 {
        let mark=h_mark();let n=65536+delta-17;
        let src=h_buffer();h_text(src,"fn main(){let s=\"");h_text(src,h_repeat("x",n));
        h_text(src,"\";let p=s+");h_text(src,h_int(n));
        h_text(src,";if load8(p) || load8(p-1)!=120 {return 1;}store8(p,42);return load8(p);}");
        t_program(h_data(src));
        let file=ta_compile(t_fixture);
        t_assert(load64(file+176+32)==65536+delta,"unexpected RW length");
        if ta_qemu {ta_run(0,42,"");}
        h_reset(mark);delta=delta+8;
    }
    // A second literal beyond 64 KiB exercises both halves of the ADRP
    // page field and the low ADD immediate with nonzero page displacement.
    t_program(h_cat3("fn main(){let a=\"",h_repeat("x",77856),
        "\";let b=\"*\";return load8(b)+(b-a!=77864);}"));
    ta_compile(t_fixture);
    if ta_qemu {ta_run(0,42,"");}
    return 0;
}

fn ta_fir() {
    ta_compile("tests/arm64/state.seta");
    if ta_qemu {
        let args=h_args(ta_qemu,t_binary,0,0,0,0);
        let p=h_wait(h_spawn(args,"ABCDEFGH",0));h_check(p,1,0);
        let word=0x4847464544434241;
        t_assert(h_size(load64(p+16))==16 && load64(h_out(p))==word+15 &&
            load64(h_out(p)+8)==word,"Seta state, array relocation or word I/O failure");
    }
    return 0;
}

// 4,096 locals and 4,096 live arguments force the high half of the frame
// adjustment and local offsets to be materialized. Keep the final argument
// live across the 16-byte-aligned outgoing area.
fn ta_large_frame() {
    let mark=h_mark();
    let args=h_buffer();let declarations=h_buffer();
    let i=0;
    while i<4096 {
        let name=h_cat("v",h_int(i));
        if i {h_text(args,",");}
        h_text(args,name);
        h_text(declarations,h_cat3("let ",name,"="));
        h_text(declarations,h_int(i+1));h_text(declarations,";");
        i=i+1;
    }
    let src=h_buffer();h_text(src,"fn take(");h_text(src,h_data(args));
    h_text(src,"){return (v0==1 && v7==8 && v8==9 && v4095==4096)*42;}fn main(){");
    h_text(src,h_data(declarations));h_text(src,"return take(");h_text(src,h_data(args));
    h_text(src,");}");t_program(h_data(src));
    ta_compile(t_fixture);
    if ta_qemu {ta_run(0,42,"");}
    h_reset(mark);return 0;
}

fn ta_android() {
    let obj=h_join(t_work,"android.o");
    h_ok(h_args(t_compiler,"--target","android-arm64","examples/android/app.flex","-o",obj));
    let file=h_read(obj);let size=h_file_size;
    t_assert(size>576 && load64(file+16)==0x100b70001 && !load64(file+24) && !load64(file+32),
        "Android output must remain ET_REL");
    let sh=load64(file+40);
    t_assert(sh>=64 && sh<=size-512 && load64(file+56)==0x0006000800400000,
        "Android section table");
    let text=file+sh+64;let data=text+64;let rela=data+64;
    let symbols=rela+64;let strings=symbols+64;let note=strings+128;
    let n=load64(text+32);let data_size=load64(data+32);
    t_assert(load64(text+24)==64 && n>0 && !(n&3) && n<=size-64 && data_size>=16,
        "Android text and data extents");
    let i=0;
    while i<n {
        let ins=ta_u32(file+64+i);
        h_assert(ins!=0xf81f83a9 && ins!=0xf85f83aa,"Linux guard leaked into Android frame");
        i=i+4;
    }
    let start=load64(rela+24);let bytes=load64(rela+32);
    t_assert(start>=64+n && bytes>0 && !(bytes%48) && start<=size-bytes &&
        load64(rela+56)==24 && load64(rela+40)==0x100000004,"Android .rela.text");
    i=0;while i<bytes {
        let r=file+start+i;let at=load64(r);let off=load64(r+16);
        h_assert(at>=0 && at<=n-8 && !(at&3) && load64(r+24)==at+4 &&
            load64(r+8)==0x100000113 && load64(r+32)==0x100000115 &&
            off>=0 && off<data_size && load64(r+40)==off,"Android ADRP/ADD relocations");
        i=i+48;
    }
    let sym=load64(symbols+24);let length=load64(symbols+32);
    let names=load64(strings+24);let count=load64(strings+32);
    t_assert(sym>=0 && length>=72 && !(length%24) && sym<=size-length &&
        names>=0 && count>0 && names<=size-count,"Android symbol table");
    let main_count=0;i=48;
    while i<length {
        let s=file+sym+i;let index=ta_u32(s);
        h_assert(index<count && ta_u32(s+4)==0x10212,"expected hidden Android definition");
        if index<=count-16 && h_bytes(file+names+index,"flexscript_main",16) {main_count=main_count+1;}
        i=i+24;
    }
    t_assert(main_count==1 && !load64(note+8) && !load64(note+32),"Android entry point or GNU stack note");
    return 0;
}
fn suite(compiler) {
    tn_init(compiler);
    ta_qemu=ta_user_emulator();
    ta_probe();ta_fir();ta_boundaries();ta_large_frame();ta_android();
    return tn_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
