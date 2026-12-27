// Native, offline SFTP v3 tests. Script independent reply bytes, capture
// every outbound request and fragment reads across packet boundaries.
// The only local file used here is an anonymous Linux memfd.
import "../sftp-files.flex";

fn sft_rx(s) {return s+4096;}
fn sft_tx(s) {return s+131072;}
fn ssh_channel_subsystem(s,name) {return sw_eq(name,4,"sftp");}
fn ssh_channel_close(s) {store64(s+40,load64(s+40)+1);return 1;}
fn ssh_channel_write(s,p,n) {
    let at=load64(s);
    if n<9 || n>131072-at || cr_load32be(p)!=n-4 {return 0;}
    cr_copy(sft_tx(s)+at,p,n);store64(s,at+n);
    return 1;
}
fn ssh_channel_read(s,out,n,stream) {
    if n>load64(s+24) {n=load64(s+24);}
    let noise=load64(s+32);
    if noise {
        if n>noise {n=noise;}
        cr_fill(out,255,n);store64(stream,1);store64(s+32,noise-n);return n;
    }
    let at=load64(s+16);
    if n>load64(s+8)-at {n=load64(s+8)-at;}
    cr_copy(out,sft_rx(s)+at,n);store64(s+16,at+n);store64(stream,0);
    return n;
}
fn sft_reply(s,kind,id,n) {
    let at=load64(s+8);
    let p=sft_rx(s)+at;
    cr_store32be(p,n+5);store8(p+4,kind);cr_store32be(p+5,id);
    store64(s+8,at+n+9);cr_fill(p+9,0,n);
    return p+9;
}
fn sft_bytes(p,b,n) {cr_store32be(p,n);cr_copy(p+4,b,n);return p+4+n;}
fn sft_status(s,id,code) {return cr_store32be(sft_reply(s,101,id,12),code);}
fn sft_handle(s,id) {
    let p=sft_reply(s,102,id,7);
    cr_store32be(p,3);store8(p+4,0xff);store8(p+6,17);
    return p;
}
fn sft_begin(s) {
    cr_fill(s,0,64);store64(s+24,3);store64(s+32,7);
    let p=sft_reply(s,2,3,10);
    sft_bytes(sft_bytes(p,"x",1),"1",1);
    return s;
}
fn sft_start(s) {
    let f=ssh_sftp_open(s);
    let p=sft_tx(s);
    if !f || load64(s)!=9 || cr_load32be(p)!=5 || load8(p+4)!=1 || cr_load32be(p+5)!=3 {return 0;}
    return f;
}
fn sft_done(s,f) {
    return load64(s+8)==load64(s+16) && ssh_sftp_close(f) && load64(s+40)==1;
}

fn sft_versions(s) {
    let i=0;
    while i<7 {
        sft_begin(s);
        let p=sft_rx(s);
        if !i {cr_store32be(p+5,4);}
        if i==1 {store8(p+4,101);}
        if i==2 {cr_store32be(p,262145);}
        if i==3 {cr_store32be(p,4);}
        if i==4 {store64(s+8,18);} // short body
        if i==5 {cr_store32be(p+14,0xffffffff);} // truncated extension value
        if i==6 {store64(s+32,65537);}
        if ssh_sftp_open(s) || load64(s+40)!=1 {return 0;}
        i=i+1;
    }
    return 1;
}
fn sft_metadata(s,a) {
    sft_begin(s);
    sft_status(s,1,2);
    let p=sft_reply(s,105,2,46);
    cr_store32be(p,0x8000000f);cr_store64be(p+4,0x100000005);
    cr_store32be(p+12,23);cr_store32be(p+16,42);cr_store32be(p+20,0xa1ff);
    cr_store32be(p+24,99);cr_store32be(p+28,0xffffffff);cr_store32be(p+32,1);
    sft_bytes(sft_bytes(p+36,"u",1),"v",1);
    p=sft_reply(s,104,3,21);cr_store32be(p,1);sft_bytes(p+4,"../xy",5);
    sft_status(s,4,0);
    let f=sft_start(s);if !f {return 1;}
    cr_fill(a,0x55,64);
    if ssh_sftp_stat(f,"missing",a) || ssh_sftp_status(f)!=2 || ssh_sftp_failed(f)
        || load64(a)!=0x5555555555555555 {return 2;}
    if !ssh_sftp_lstat(f,"link",a) || load64(a)!=0x8000000f || load64(a+8)!=0x100000005
        || load64(a+16)!=23 || load64(a+24)!=42 || load64(a+32)!=0xa1ff
        || load64(a+40)!=99 || load64(a+48)!=0xffffffff || load8(a+56)!=0x55 {return 3;}
    if ssh_sftp_readlink(f,"link",a,6)!=5 || !sw_eq(a,5,"../xy") || load8(a+5) {return 4;}
    if ssh_sftp_mkdir(f,"a",512) || ssh_sftp_chmod(f,"a",-1) || ssh_sftp_remove(f,"")
        || ssh_sftp_status(f)!= -1 || !ssh_sftp_remove(f,"link") {return 5;}
    if !sft_done(s,f) {return 6;}
    return 0;
}
fn sft_directory(s,a) {
    sft_begin(s);
    sft_handle(s,1);
    let p=sft_reply(s,104,2,40);
    cr_store32be(p,2);
    let q=sft_bytes(sft_bytes(p+4,"one",3),"text",4);
    cr_store32be(q,4);cr_store32be(q+4,0x81a4);
    sft_bytes(q+8,".",1);
    p=sft_reply(s,104,3,19);cr_store32be(p,1);sft_bytes(p+4,"two",3);
    sft_status(s,4,1);sft_status(s,5,0);
    let f=sft_start(s);if !f {return 1;}
    let out=a+64;
    if !ssh_sftp_opendir(f,".") || ssh_sftp_stat(f,"one",a) {return 2;}
    cr_fill(a,0x55,80);
    if ssh_sftp_readdir(f,out,3,a)!= -1 || ssh_sftp_status(f)!= -1
        || load8(out)!=0x55 || load8(a)!=0x55 {return 3;}
    let sent=load64(s);
    if ssh_sftp_readdir(f,out,4,a)!=3 || !sw_eq(out,3,"one") || load8(out+3) || load8(out+4)!=0x55
        || load64(a)!=4 || load64(a+32)!=0x81a4 || load64(a+8) || ssh_sftp_status(f) {return 4;}
    if ssh_sftp_readdir(f,out,4,0)!=1 || !sw_eq(out,1,".") || load64(s)!=sent {return 5;}
    if ssh_sftp_readdir(f,out,4,a)!=3 || !sw_eq(out,3,"two") || load64(a) || load64(a+32) {return 6;}
    if ssh_sftp_readdir(f,out,4,0) || ssh_sftp_readdir(f,out,4,0)
        || !ssh_sftp_closedir(f) || !sft_done(s,f) {return 7;}
    // Verify binary handle preservation, request sequence and operation.
    p=sft_tx(s)+9+14;
    let i=2;
    while i<=5 {
        if cr_load32be(p)!=12 || cr_load32be(p+5)!=i || cr_load32be(p+9)!=3
            || load8(p+13)!=255 || load8(p+14) || load8(p+15)!=17 {return 8;}
        if (i<5 && load8(p+4)!=12) || (i==5 && load8(p+4)!=4) {return 9;}
        p=p+16;i=i+1;
    }
    if p!=sft_tx(s)+load64(s) {return 10;}
    return 0;
}
fn sft_reject(s,a) {
    let i=0;
    while i<10 {
        sft_begin(s);
        if !i {sft_reply(s,105,2,4);} // wrong ID
        if i==1 {sft_reply(s,104,1,4);} // wrong type
        if i==2 {sft_status(s,1,0);} // OK cannot stand in for ATTRS
        if i==3 {sft_reply(s,101,1,11);} // missing language length
        if i==4 {sft_reply(s,101,1,13);} // trailing byte
        if i==5 {sft_reply(s,105,1,5);}
        if i==6 {cr_store32be(sft_reply(s,105,1,4),16);}
        if i==7 {cr_store32be(sft_reply(s,105,1,11),1);}
        if i==8 {
            let p=sft_reply(s,105,1,8);
            cr_store32be(p,0x80000000);cr_store32be(p+4,0xffffffff);
        }
        // Case 9 is a transport EOF with no STATUS.
        let f=sft_start(s);if !f {return 0;}
        cr_fill(a,0x55,56);
        if ssh_sftp_stat(f,"x",a) || !ssh_sftp_failed(f) || ssh_sftp_status(f)!= -2
            || load64(a)!=0x5555555555555555 {return 0;}
        let n=load64(s);
        if ssh_sftp_remove(f,"x") || load64(s)!=n || ssh_sftp_close(f) || load64(s+40)!=1 {return 0;}
        i=i+1;
    }
    return 1;
}
fn sft_bad_directory(s,a) {
    let i=0;
    while i<5 {
        sft_begin(s);sft_handle(s,1);
        let p=sft_reply(s,104,2,31);
        cr_store32be(p,2);sft_bytes(p+4,"x",1);sft_bytes(p+17,"yz",2);
        if !i {store8(p+21,0);}
        if i==1 {store8(p+22,47);}
        if i==2 {cr_store32be(p,0xffffffff);}
        if i==3 {cr_store32be(p,1);} // trailing entry
        if i==4 {cr_store32be(p+27,1);} // truncated second ATTRS
        let f=sft_start(s);if !f || !ssh_sftp_opendir(f,".") {return 0;}
        store8(a,0x55);
        if ssh_sftp_readdir(f,a,64,0)!= -1 || load8(a)!=0x55 || !ssh_sftp_failed(f)
            || ssh_sftp_close(f) || load64(s+40)!=1 {return 0;}
        i=i+1;
    }
    return 1;
}

fn sft_stream(s,data,fd) {
    let i=0;
    while i<32773 {store8(data+i,i*37+(i>>8));i=i+1;}
    sft_begin(s);store64(s+24,113);sft_handle(s,1);
    let p=sft_reply(s,105,2,12);cr_store32be(p,1);cr_store64be(p+4,32773);
    // Advance by the actual short DATA count and require a distinct EOF.
    sft_bytes(sft_reply(s,103,3,9),data,5);
    sft_bytes(sft_reply(s,103,4,32772),data+5,32768);
    sft_status(s,5,1);sft_status(s,6,0);
    let f=sft_start(s);if !f || !sf_acquire(f,3,"x",1) {return 1;}
    if !sf_release(f,sf_download(f,fd,32773)) || !sft_done(s,f) {return 2;}
    if syscall(8,fd,0,0,0,0,0)!=0 || syscall(17,fd,data+40000,32774,0,0,0)!=32773
        || !crypto_equal(data,data+40000,32773) {return 3;}
    p=sft_tx(s)+9+22+16;
    if load8(p+4)!=5 || cr_load64be(p+16)!=0 || cr_load32be(p+24)!=32768
        || cr_load64be(p+44)!=5 || cr_load32be(p+52)!=32768
        || cr_load64be(p+72)!=32773 || cr_load32be(p+80)!=1 {return 4;}
    sft_begin(s);sft_handle(s,1);sft_status(s,2,0);sft_status(s,3,0);sft_status(s,4,0);
    f=sft_start(s);if !f || !sf_acquire(f,3,"x",42) {return 5;}
    if !sf_release(f,sf_upload(f,fd,32773)) || !sft_done(s,f) {return 6;}
    p=sft_tx(s)+9;
    if load8(p+4)!=3 || cr_load32be(p+14)!=42 || cr_load32be(p+18)!=4
        || cr_load32be(p+22)!=384 {return 7;}
    p=p+26;
    if load8(p+4)!=6 || cr_load64be(p+16)!=0 || cr_load32be(p+24)!=32768
        || !crypto_equal(p+28,data,32768) {return 8;}
    p=p+28+32768;
    if load8(p+4)!=6 || cr_load64be(p+16)!=32768 || cr_load32be(p+24)!=5
        || !crypto_equal(p+28,data+32768,5) {return 9;}
    return 0;
}
fn sft_limits(s,fd) {
    let i=0;
    while i<8 {
        sft_begin(s);sft_handle(s,1);
        let p=sft_reply(s,105,2,12);cr_store32be(p,1);cr_store64be(p+4,3);
        if !i {cr_store64be(p+4,4);sft_status(s,3,0);} // over the caller's limit
        if i==1 {sft_status(s,3,1);sft_status(s,4,0);} // early EOF
        if i==2 {sft_status(s,3,3);sft_status(s,4,0);} // retain permission denied
        if i==3 {sft_bytes(sft_reply(s,103,3,4),0,0);} // no progress
        if i==4 {sft_bytes(sft_reply(s,103,3,8),"long",4);}
        if i==5 {sft_bytes(sft_reply(s,103,3,8),"abc",3);} // trailing byte
        if i==6 || i==7 {
            sft_bytes(sft_reply(s,103,3,7),"abc",3);
            if i==6 {sft_bytes(sft_reply(s,103,4,5),"x",1);sft_status(s,5,0);}
            else {sft_status(s,4,1);sft_status(s,5,4);} // closing failed
        }
        let f=sft_start(s);if !f || !sf_acquire(f,3,"x",1) {return 0;}
        if sf_release(f,sf_download(f,fd,3)) || load64(s+8)!=load64(s+16) {return 0;}
        let expected= -1;
        if i==2 {expected=3;}
        if i>=3 && i<=5 {expected= -2;}
        if i==7 {expected=4;}
        if ssh_sftp_status(f)!=expected || ssh_sftp_close(f)!=(expected!= -2) {return 0;}
        i=i+1;
    }
    return 1;
}
fn sft_abandon(s,a) {
    // Closing an unfinished directory still sends CLOSE for its handle.
    sft_begin(s);sft_handle(s,1);
    let p=sft_reply(s,104,2,30);
    cr_store32be(p,2);sft_bytes(p+4,"x",1);sft_bytes(p+17,"y",1);
    sft_status(s,3,0);
    let f=sft_start(s);
    if !f || !ssh_sftp_opendir(f,".") || ssh_sftp_readdir(f,a,2,0)!=1 || load8(a)!=120 {return 0;}
    let at=load64(s);
    return ssh_sftp_close(f) && load64(s+40)==1 && load64(s)==at+16
        && load8(sft_tx(s)+at+4)==4 && load64(s+8)==load64(s+16);
}
fn sft_bounds(p) {
    let end=p+4096;
    if syscall(10,end,4096,0,0,0,0) {return 0;}
    let c=p+8192;let a=c+64;
    // Place every prefix of every standard attribute shape against the
    // inaccessible page, including empty attrs and unaligned fields.
    let mask=0;
    while mask<16 {
        let size=4+(mask&1)*8+(mask&2)*4+(mask&4)+(mask&8);
        let n=0;
        while n<=size {
            let q=end-n;
            cr_fill(q,0x33,n);
            if n>=4 {cr_store32be(q,mask);}
            if sf_attrs(sw_begin(c,q,n),a)!=(n==size) {return 0;}
            if n>=4 {cr_store32be(q,0xffffffff);}
            if sf_read_data(sw_begin(c,q,n),32768) || sf_handle_data(sw_begin(c,q,n)) {return 0;}
            n=n+1;
        }
        if load64(a)!=mask || (load64(a+8)!=0)!=((mask&1)!=0) || (load64(a+16)!=0)!=((mask&2)!=0)
            || (load64(a+32)!=0)!=((mask&4)!=0) || (load64(a+48)!=0)!=((mask&8)!=0) {return 0;}
        mask=mask+1;
    }
    cr_fill(p,65,4096);
    if sf_path_size(p) {return 0;}
    store8(end-1,0);
    if sf_path_size(p)!=4095 || syscall(10,end,4096,3,0,0,0) {return 0;}
    cr_store32be(p,256);
    if !sf_handle_data(sw_begin(c,p,260)) || sf_handle_data(sw_begin(c,p,261)) {return 0;}
    cr_store32be(p,257);
    if sf_handle_data(sw_begin(c,p,261)) {return 0;}
    let data=p+16384;
    let length=1;
    while length<=32768 {
        cr_store32be(data,length);
        if sf_read_data(sw_begin(c,data,length+4),length)!=data+4
            || sf_read_data(sw_begin(c,data,length+4),length-1)
            || sf_read_data(sw_begin(c,data,length+3),32768)
            || sf_read_data(sw_begin(c,data,length+5),32768) {return 0;}
        length=length+1;
    }
    return sf_next_id(0xffffffff)==1 && sf_advance(0x7fffffffffffffff,1,0x7fffffffffffffff)== -1
        && sf_advance(0x7ffffffffffffffe,1,0x7fffffffffffffff)==0x7fffffffffffffff;
}
fn main() {
    let s=cr_alloc(262144);let p=cr_alloc(81920);
    if !s || !p || ssh_sftp_open(0) || ssh_sftp_close(0) {return 1;}
    if !sft_versions(s) {return 2;}
    let err=sft_metadata(s,p);if err {return 10+err;}
    err=sft_directory(s,p);if err {return 20+err;}
    if !sft_reject(s,p) {return 31;}
    if !sft_bad_directory(s,p) {return 32;}
    if !sft_abandon(s,p) {return 34;}
    let fd=syscall(319,"sftp-test",1,0,0,0,0);
    if fd<0 {return 33;}
    err=sft_stream(s,p,fd);if err {return 40+err;}
    if !sft_limits(s,fd) || syscall(3,fd,0,0,0,0,0) {return 50;}
    if !sft_bounds(p) {return 51;}
    cr_free(s,262144);
    return cr_free(p,81920);
}
