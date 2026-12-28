// Appended after the leaf so the native callback's CALL and the startup
// CALL delimit the actual function. A second run calls subject directly
// in the unoptimized interpreter. The output is a vector of full words.
fn main() {
    let callback=native_callback(subject);
    let output=alloc(4096);
    if output<=0 {return 1;}
    let i=0;
    while i<512 {
        let x=ns_vector(i&15);
        let y=ns_vector((i>>4)&15);
        let z=ns_vector((i*3+5)&15);
        let a=ns_vector((i*7+2)&15);
        let b=ns_vector((i*9+1)&15);
        let c=ns_vector((i*13+3)&15);
        if i>=256 {
            x=ns_mix(i);y=ns_mix(x);z=ns_mix(y);
            a=ns_mix(z);b=ns_mix(a);c=ns_mix(b);
        }
        let word=ffi_call(callback,x,y,z,a,b,c);
        store64(output+i*8,word);
        i=i+1;
    }
    return syscall(1,1,output,4096,0,0,0)!=4096;
}

fn ns_vector(i) {
    if !i {return 0;}
    if i==1 {return 1;}
    if i==2 {return -1;}
    if i==3 {return 0x7fffffffffffffff;}
    if i==4 {return 0x8000000000000000;}
    if i==5 {return 63;}
    if i==6 {return 64;}
    if i==7 {return 65;}
    if i==8 {return -128;}
    if i==9 {return 127;}
    if i==10 {return 2147483647;}
    if i==11 {return -2147483648;}
    if i==12 {return 4294967295;}
    if i==13 {return 4294967296;}
    if i==14 {return 0xaaaaaaaaaaaaaaaa;}
    return 0x5555555555555555;
}

fn ns_mix(x) {
    x=x*6364136223846793005+1442695040888963407;
    return x^(x>>23)^(x<<11);
}
