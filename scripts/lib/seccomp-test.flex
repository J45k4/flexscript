// Evaluate the small classic BPF subset on synthetic seccomp_data. This
// can exercise foreign audit architectures without running a foreign ABI.
fn ps_eval(p,n,d) {
    let pc=0;let a=0;
    while pc<n {
        let insn=load64(p+pc*8);
        let code=insn&65535;let k=(insn>>32)&0xffffffff;
        pc=pc+1;
        if code==0x20 {
            if k>60 || (k&3) {return -1;}
            a=(load64(d+(k&-8))>>((k&4)*8))&0xffffffff;
        }else if code==0x15 || code==0x25 || code==0x45 {
            if (code==0x15 && a==k) || (code==0x25 && a>k) || (code==0x45 && (a&k)) {
                pc=pc+((insn>>16)&255);
            }else {pc=pc+((insn>>24)&255);}
        }else if code==6 {return k;}
        else {return -1;}
    }
    return -1;
}
