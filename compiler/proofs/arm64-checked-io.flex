import "arm64-checked-words.flex";
import "../backends/arm64-checked-io.flex";

fn ac_sysret(p) {return load64(p)==0xd65f03c0d4000001;}
fn ac_buffer_words(p,h,w) {
    return ac_u32(p)==(0xeb1f001f|(w<<5)) && ac_cond(p+4,0,p+76)
        && ac_range(p+8,h,w) && ac_sysret(p+68)
        && ac_u32(p+76)==(0xd2800000|h) && ac_sysret(p+80);
}

// File and socket I/O use X1/X2. Random input uses X0/X1. The empty
// path overwrites the guest pointer with NULL before executing SVC.
requires writable_bytes(69632,88);
requires handle==0 || handle==1;
modifies output_size,am_failure,bytes(69632,88);
ensures output_size==69720 && result;
fn ac_buffer(handle) {
    let p=ac_begin();am_buffer(handle,handle+1);
    return ac_buffer_words(p,handle,handle+1);
}

requires writable_bytes(69632,80);
modifies output_size,am_failure,am_deny,bytes(69632,80);
ensures output_size==69712 && result==(id==0 || id==1);
fn ac_clock(id) {
    let p=ac_begin();am_deny=65600;am_clock_code();
    let valid=ac_u32(p)==0xf100041f && ac_cond(p+4,8,65600);assert valid;
    valid=ac_u32(p+8)==0xd2800206 && ac_range(p+12,1,6) && ac_sysret(p+72);assert valid;
    return id>=0 && id<=1;
}

requires writable_bytes(69632,96);
modifies output_size,am_failure,am_deny,bytes(69632,96);
ensures output_size==69728 && result==(flags==0 || flags==1);
fn ac_random(flags) {
    let p=ac_begin();am_deny=65600;am_random_code();
    let valid=ac_u32(p)==0xf100045f && ac_cond(p+4,8,65600);assert valid;
    valid=ac_buffer_words(p+8,0,1);assert valid;
    return flags>=0 && flags<=1;
}

requires writable_bytes(69632,24);
requires (cmd==3 && !arg) || (cmd==4 && arg==2050) || (cmd==2 && arg==1);
modifies output_size,am_failure,am_deny,bytes(69632,24);
ensures output_size==69656 && result;
fn ac_fcntl(cmd,arg) {
    let p=ac_begin();am_deny=65600;am_control(cmd,arg);
    return ac_u32(p)==(0xf100003f|(cmd<<10)) && ac_cond(p+4,1,p+24)
        && ac_u32(p+8)==(0xf100005f|(arg<<10)) && ac_cond(p+12,1,65600) && ac_sysret(p+16);
}

// The descriptor proof covers every position of the 1..128 entry list.
// Use one entry here to check the composition with the two buffer paths.
requires writable_bytes(69632,120);
requires grant>=0 && grant<=2147483647;
modifies output_size,am_failure,am_deny,bytes(69632,120);
ensures output_size==69752;
ensures result==(count==1 && timeout!=0 && !mask && size==8 && (record&0xffffffff)==grant);
fn ac_ppoll_begin(grant,count,timeout,mask,size,record) {
    let p=ac_begin();am_deny=65600;
    am_ppoll_begin();am_fd_case(9,grant,1);am_fd_miss();
    let valid=ac_u32(p)==0xf100043f && ac_cond(p+4,1,65600);assert valid;
    valid=ac_u32(p+8)==0xeb1f005f && ac_cond(p+12,0,65600);assert valid;
    valid=ac_u32(p+16)==0xeb1f007f && ac_cond(p+20,1,65600);assert valid;
    valid=ac_u32(p+24)==0xf100209f && ac_cond(p+28,1,65600);assert valid;
    valid=ac_u32(p+32)==0xd2800106 && ac_range(p+36,0,6);assert valid;
    valid=ac_u32(p+96)==0xb9400009 && ac_wide(p+100,15)==grant;assert valid;
    valid=ac_u32(p+108)==0xeb0f013f && ac_cond(p+112,0,p+120) && ac_b(p+116,0,65600);assert valid;
    if count!=1 || !timeout || mask || size!=8 {return 0;}
    return (record&0xffffffff)==grant;
}

requires writable_bytes(69632,128);
modifies output_size,am_failure,am_deny,bytes(69632,128);
ensures output_size==69760;
ensures result==(!((record>>32)&0xfffa) && sec>=0 && sec<=2147483647 && nsec>=0 && nsec<1000000000);
fn ac_ppoll_end(record,sec,nsec) {
    let p=ac_begin();am_deny=65600;am_ppoll_end();
    let valid=load64(p)==0xd29fff4a79400809 && ac_u32(p+8)==0xea0a013f && ac_cond(p+12,1,65600);assert valid;
    valid=ac_u32(p+16)==0xd2800206 && ac_range(p+20,2,6);assert valid;
    valid=ac_u32(p+80)==0xf9400049 && ac_wide(p+84,10)==2147483647;assert valid;
    valid=ac_u32(p+92)==0xeb0a013f && ac_cond(p+96,8,65600);assert valid;
    valid=ac_u32(p+100)==0xf9400449 && ac_wide(p+104,10)==1000000000;assert valid;
    valid=ac_u32(p+112)==0xeb0a013f && ac_cond(p+116,2,65600) && ac_sysret(p+120);assert valid;
    if (record>>32)&0xfffa {return 0;}
    return sec>=0 && sec<=2147483647 && nsec>=0 && nsec<1000000000;
}
