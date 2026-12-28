// Cross-build ordinary SSH programs on a Linux x86-64 Flexscript host.
// A private flat import tree keeps contracts and module boundaries intact.
// Only import strings and standalone syscall identifiers change.
import "lib/host.flex";
import "../libs/ssh/linux-arm64.flex";

global sat_lib=0;
global sat_modules=0;
global sat_bytes=0;
global sat_destination=0;

fn sat_regular(path) {
    let st=h_take(144);
    if syscall(4,path,st,0,0,0,0) || (load64(st+24)&0xf000)!=0x8000 {return 0;}
    return st;
}
fn sat_same(a,b) {return load64(a)==load64(b) && load64(a+8)==load64(b+8);}

// Match the compiler's local-first lookup, library suffix rule and explicit
// relative paths. No URLs or compile-time extension programs in this profile.
fn sat_resolve(path,name) {
    let n=h_len(name);let i=0;
    while i<n && load8(name+i)!=47 && load8(name+i)!=63 {
        h_assert(load8(name+i)!=58,"expected a local SSH import");
        i=i+1;
    }
    h_assert(n>0 && n<=4095 && load8(name+n-1)!=47,"expected a local SSH import");
    let file=h_join(h_dir(path),name);
    if sat_regular(file) || load8(name)==46 || load8(name)==47 || h_has(name,"/.") {return file;}
    file=h_join(sat_lib,name);
    if sat_regular(file) || (n>=5 && h_equal(name+n-5,".flex")) {return file;}
    return h_cat(file,".flex");
}
fn sat_word(c) {
    return (c>=65 && c<=90) || (c>=97 && c<=122) || c==95 || (c>=48 && c<=57);
}
fn sat_skip(text,i,n) {
    while i<n {
        let c=load8(text+i);
        if c==32 || c==9 || c==10 || c==13 {i=i+1;}
        else if c==47 && i+1<n && load8(text+i+1)==47 {
            while i<n && load8(text+i)!=10 {i=i+1;}
        }else {return i;}
    }
    return n;
}
fn sat_quote(text,i,n) {
    h_assert(i<n && load8(text+i)==34,"expected a quoted import");
    i=i+1;
    while i<n && load8(text+i)!=34 {
        if load8(text+i)==92 {i=i+1;}
        i=i+1;
    }
    h_assert(i<n,"unterminated string in SSH source");
    return i+1;
}

// Reject unsupported literal IDs during the build. Computed numbers use
// exactly the same table at runtime and return -ENOSYS for an unknown call.
fn sat_literal(path,text,i,n) {
    i=sat_skip(text,i,n);
    h_assert(i<n && load8(text+i)==40,h_cat("invalid syscall in ",path));
    i=sat_skip(text,i+1,n);
    let base=10;let value=0;
    if i+1<n && load8(text+i)==48 && load8(text+i+1)==120 {base=16;i=i+2;}
    let start=i;
    while i<n {
        let c=load8(text+i);let x=c-48;
        if base==16 && (c|32)>=97 && (c|32)<=102 {x=(c|32)-87;}
        if x<0 || x>=base {
            if i>start && load8(text+sat_skip(text,i,n))==44 && sa64_nr(value)<0 {
                h_die(h_cat3(path,": unsupported Linux syscall ",h_int(value)));
            }
            return 0;
        }
        value=value*base+x;i=i+1;
    }
    return 0;
}

fn sat_translate(path,text,n,depth) {
    let i=0;let start=0;let b=h_buffer();
    while i<n {
        i=sat_skip(text,i,n);
        if i<n {
            let c=load8(text+i);
            if c==34 {i=sat_quote(text,i,n);}
            else if sat_word(c) {
                let at=i;i=i+1;
                while i<n && sat_word(load8(text+i)) {i=i+1;}
                if i-at==7 && h_bytes(text+at,"syscall",7) {
                    sat_literal(path,text,i,n);
                    h_copy(text+at,"ssh_a64",7);
                }else if i-at==6 && h_bytes(text+at,"import",6) && load8(text+sat_skip(text,i,n))==34 {
                    let quote=sat_skip(text,i,n);
                    i=sat_quote(text,quote,n);
                    let name=h_slice(text+quote+1,i-quote-2);
                    h_assert(!h_has(name,"\\"),"escaped import paths are unsupported");
                    let file=sat_load(sat_resolve(path,name),depth+1);
                    h_append(b,text+start,quote+1-start);
                    h_text(b,file);start=i-1;
                }else if i-at==6 && h_bytes(text+at,"extend",6) && load8(text+sat_skip(text,i,n))==34 {
                    h_die(h_cat("unsupported extension in ",path));
                }
            }else {i=i+1;}
        }
    }
    h_append(b,text+start,n-start);
    return h_data(b);
}

// Record dev, ino, original path, generated name and translated text. Use
// inode identity so aliases, relative imports and hard links deduplicate.
fn sat_load(path,depth) {
    let st=sat_regular(path);
    h_assert(st,h_cat("expected a regular file at ",path));
    h_assert(!sat_destination || !sat_same(st,sat_destination),h_cat("output aliases source ",path));
    let i=0;
    while i<h_count(sat_modules) {
        let known=h_at(sat_modules,i);
        if sat_same(st,known) {
            h_assert(load64(known+32),h_cat("circular import at ",path));
            return load64(known+24);
        }
        i=i+1;
    }
    h_assert(depth<64 && i<512,"SSH import limit exceeded");
    let file=h_cat3("m",h_int(i),".flex");
    let row=h_zero(h_take(40),40);h_copy(row,st,16);
    store64(row+16,path);store64(row+24,file);h_add(sat_modules,row);
    let n=load64(st+48);
    h_assert(n>=0 && n<16777216-sat_bytes,"SSH application exceeds compiler source limit");
    let text=h_read(path);
    h_assert(h_file_size==n && h_len(text)==n,h_cat("changed or invalid source ",path));
    sat_bytes=sat_bytes+n;
    // The adapter itself already uses AArch64 syscall numbers. Place it in
    // slot zero and import it once without adding an extra import depth.
    if !i {store64(row+32,text);}
    else {
        let result=sat_translate(path,text,n,depth);
        if i==1 {result=h_cat("import \"m0.flex\";",result);}
        store64(row+32,result);
    }
    return file;
}

fn sat_build(args,source,destination) {
    sat_lib=h_getenv("FLEXSCRIPT_LIB");if !h_len(sat_lib) {sat_lib="libs";}
    sat_destination=sat_regular(destination);
    sat_modules=h_vec();
    sat_load(h_join(sat_lib,"ssh/linux-arm64.flex"),0);
    let entry=sat_load(source,0);
    let root=h_temp();let i=0;
    while i<h_count(sat_modules) {
        let row=h_at(sat_modules,i);
        h_save(h_join(root,load64(row+24)),load64(row+32));i=i+1;
    }
    h_add(args,h_join(root,entry));h_add(args,"-o");h_add(args,destination);
    let child=h_run(args);let error=h_err(child);
    i=0;
    while i<h_count(sat_modules) {
        let row=h_at(sat_modules,i);let file=h_join(root,load64(row+24));
        if h_has(error,file) {error=h_replace(error,file,load64(row+16));}
        h_assert(!syscall(87,file,0,0,0,0,0),"cannot remove build module");i=i+1;
    }
    h_assert(!syscall(84,root,0,0,0,0,0),"cannot remove build directory");
    h_print(1,h_out(child));h_print(2,error);
    let status=h_status(child);if status<0 {return 128-status;}
    return status;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    if argc<5 || argc%2!=1 || !h_equal(load64(argv+(argc-2)*8),"-o") {
        h_print(2,"Usage: build-ssh-arm64 COMPILER [--native-safety MODE] [--native-allow GRANT]... [--ir-opt LEVEL] SOURCE -o OUTPUT\n");
        return 2;
    }
    let args=h_args(load64(argv+8),"--target","linux-arm64",0,0,0);
    let i=2;
    while i<argc-3 {
        let key=load64(argv+8*i);
        if !h_equal(key,"--native-safety") && !h_equal(key,"--native-allow") && !h_equal(key,"--ir-opt") {
            h_print(2,h_cat3("Unsupported ARM64 build option ",key,"\n"));return 2;
        }
        h_add(args,key);h_add(args,load64(argv+8*i+8));i=i+2;
    }
    return sat_build(args,load64(argv+8*i),load64(argv+8*i+16));
}
