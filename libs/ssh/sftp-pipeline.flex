// One SSH channel, one SFTP handle, at most 16 outstanding requests.
// Keep only offsets and lengths in flight. All I/O uses explicit offsets.
import "sftp-files.flex";
import "sftp-policy.flex";

fn sf_pread(fd,p,n,at) {
    while n>0 {
        let k=syscall(17,fd,p,n,at,0,0);
        if k>0 && k<=n {p=p+k;n=n-k;at=at+k;}
        else if k!= -4 {return 0;}
    }
    return 1;
}
fn sf_pwrite(fd,p,n,at) {
    while n>0 {
        let k=syscall(18,fd,p,n,at,0,0);
        if k>0 && k<=n {p=p+k;n=n-k;at=at+k;}
        else if k!= -4 {return 0;}
    }
    return 1;
}
// This scratch span is disjoint from both a maximum WRITE and an
// already validated DATA field. Never use it against an unparsed frame.
fn sf_scratch(f) {return sf_frame(f)+4+262144-32768;}
fn sf_submit(f,q,fd,writing,at,n,retries) {
    let c=sf_by_handle(f,5+writing);
    sw_quad(c,at);
    if writing {
        let data=sf_scratch(f);
        if !sf_pread(fd,data,n,at) {return sf_local(f);}
        sw_string(c,data,n);
    }else {sw_word(c,n);}
    if !sf_send(f) {return 0;}
    store64(q,load64(f+8));store64(q+8,at);store64(q+16,n);store64(q+24,retries);
    return 1;
}
// READ uses pwrite into a private staging file. VERIFY reads the local
// bytes at the same offset and compares them without changing either file.
fn sf_consume(f,fd,verify,at,p,n) {
    if !verify {return sf_pwrite(fd,p,n,at);}
    let local=sf_scratch(f);
    return sf_pread(fd,local,n,at) && crypto_equal(local,p,n);
}

// action: 0 READ, 1 WRITE, 2 VERIFY. On a local error or well-formed
// rejection stop filling the window, validate and drain every outstanding
// reply, then report the first error. A broken stream is never reused.
fn sf_pipeline(f,fd,at,end,depth,action) {
    if !sf_options(0,0,depth) || at<0 || at>end || action<0 || action>2 {return sf_local(f);}
    let slots=sf_slots(f);
    cr_fill(slots,0,512);
    let writing=action==1;
    let pending=0;let error=0;
    while pending || (!error && at<end) {
        while !error && pending<depth && at<end {
            let q=sf_slot(slots,depth,-1);
            let want=sf_request_size(at,end);
            if !q {return sf_fail(f);}
            if !sf_submit(f,q,fd,writing,at,want,64) {
                if ssh_sftp_failed(f) {return 0;}
                error= -1;
            }else {pending=pending+1;at=at+want;}
        }
        if pending {
            let c=sf_receive(f);if !c {return 0;}
            let q=sf_slot(slots,depth,sf_pipe_id(c,writing));
            if !q {return sf_fail(f);}
            let pos=load64(q+8);let want=load64(q+16);
            store64(q,0);pending=pending-1;
            if load8(sf_frame(f)+4)==101 {
                let code=sf_status_code(c);
                if code<0 || (!writing && !code) {return sf_fail(f);}
                if code && !error {
                    error=code;
                    if !writing && code==1 {error= -1;} // premature EOF
                }
            }else {
                let p=sf_read_data(c,want);if !p {return sf_fail(f);}
                let n=sw_length(c);
                if !error && !sf_consume(f,fd,action==2,pos,p,n) {error= -1;}
                if !error && n<want {
                    let next=sf_retry(pos,want,n);let left=load64(q+24);
                    if next<0 || !left || !sf_submit(f,q,fd,0,next,want-n,left-1) {
                        if ssh_sftp_failed(f) {return 0;}
                        error= -1;
                    }else {pending=pending+1;}
                }
            }
        }
    }
    store64(f+16,error);
    return !error;
}

// The one-byte EOF probe is sent after the window drains. A DATA reply
// must still have correct framing even when it represents file growth.
fn sf_remote_eof(f,size) {
    let c=sf_by_handle(f,5);
    sw_quad(c,size);sw_word(c,1);
    if sf_exchange(f,103) {
        if !sf_read_data(c,1) {return sf_fail(f);}
        return sf_local(f);
    }
    if ssh_sftp_status(f)!=1 {return 0;}
    store64(f+16,0);return 1;
}
