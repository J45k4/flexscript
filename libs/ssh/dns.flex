// Address and resolver codecs for net.flex. No I/O or shared mutable state.
import "../crypto/common.flex";

fn snd_u16(p) {return (load8(p)<<8)|load8(p+1);}
fn snd_put16(p,v) {store8(p,v>>8);store8(p+1,v);return v;}
fn snd_digit(c) {return c>=48 && c<=57;}
fn snd_lower(c) {if c>=65 && c<=90 {return c+32;}return c;}
fn snd_len(s) {
    if !cr_span(s,255) {return -1;}
    let n=0;
    while n<255 && load8(s+n) {n=n+1;}
    if n==255 {return -1;}
    return n;
}

// Strict dotted decimal. Reject octal-looking components and short forms.
fn snd_octet(p,n) {
    if n<1 || n>3 || !snd_digit(load8(p)) {return -1;}
    let v=load8(p)-48;
    if n>1 {
        if !v || !snd_digit(load8(p+1)) {return -1;}
        v=v*10+load8(p+1)-48;
    }
    if n==3 {
        if !snd_digit(load8(p+2)) {return -1;}
        v=v*10+load8(p+2)-48;
    }
    if v>255 {return -1;}
    return v;
}
fn snd_ipv4(p,n,out) {
    if n<7 || n>15 {return 0;}
    let at=0;let k=0;
    while k<4 {
        let start=at;
        while at<n && load8(p+at)!=46 {at=at+1;}
        let v=snd_octet(p+start,at-start);
        if v<0 {return 0;}
        store8(out+k,v);
        if k==3 {return at==n;}
        if at==n {return 0;}
        at=at+1;k=k+1;
    }
    return 0;
}

// Write groups in order, then move the suffix backwards to expand "::".
// A dotted IPv4 tail consumes two groups.
fn snd_ipv6(p,n,out) {
    if n<2 || n>45 {return 0;}
    let at=0;let used=0;let gap=-1;
    if load8(p)==58 {
        if load8(p+1)!=58 {return 0;}
        gap=0;at=2;
    }
    while at<n {
        if used>=16 {return 0;}
        let start=at;let v=0;
        while at<n && load8(p+at)!=58 && load8(p+at)!=46 {
            let d=cr_hex_value(load8(p+at));
            if d<0 || at-start>=4 {return 0;}
            v=v*16+d;at=at+1;
        }
        if at==start {return 0;}
        if at<n && load8(p+at)==46 {
            if used>12 || !snd_ipv4(p+start,n-start,out+used) {return 0;}
            used=used+4;at=n;
        }else {
            snd_put16(out+used,v);used=used+2;
            if at<n {
                at=at+1;
                if at==n {return 0;}
                if load8(p+at)==58 {
                    if gap>=0 {return 0;}
                    gap=used;at=at+1;
                }
            }
        }
    }
    if gap<0 {return used==16;}
    if used>=16 {return 0;}
    let end=16;
    while used>gap {
        used=used-1;end=end-1;
        store8(out+end,load8(out+used));
    }
    cr_fill(out+gap,0,end-gap);
    return 1;
}

// Each 32-byte slot holds a zero-padded Linux sockaddr_in or sockaddr_in6.
fn snd_address(row,family,port) {
    store64(row,family);store64(row+8,0);store64(row+16,0);store64(row+24,0);
    snd_put16(row+2,port);
    if family==2 {return row+4;}
    return row+8;
}
fn snd_numeric(p,n,port,row) {
    if n<2 || n>45 {return 0;}
    let i=0;
    while i<n && load8(p+i)!=58 {i=i+1;}
    if i<n {return snd_ipv6(p,n,snd_address(row,10,port));}
    return snd_ipv4(p,n,snd_address(row,2,port));
}
fn snd_unique(rows,count) {
    let i=0;
    while i<count {
        if !cr_diff32(0,rows+32*i,rows+32*count) {return count;}
        i=i+1;
    }
    return count+1;
}

// The optional final dot is removed before encoding. Do not send malformed
// numeric addresses, empty labels, punctuation or non-ASCII bytes to DNS.
fn snd_hostname(p,n) {
    if n<1 || n>254 {return -1;}
    if load8(p+n-1)==46 {n=n-1;}
    if n<1 || n>253 {return -1;}
    let i=0;let len=0;let numeric=1;
    while i<n {
        let c=snd_lower(load8(p+i));
        if c==46 {
            if !len || load8(p+i-1)==45 {return -1;}
            len=0;
        }else {
            if !snd_digit(c) {
                if (c<97 || c>122) && (c!=45 || !len) {return -1;}
                numeric=0;
            }
            len=len+1;
            if len>63 {return -1;}
        }
        i=i+1;
    }
    if numeric || !len || load8(p+n-1)==45 {return -1;}
    return n;
}
fn snd_equal(p,n,s,m) {
    if n>0 && load8(p+n-1)==46 {n=n-1;}
    if n!=m {return 0;}
    let i=0;
    while i<n {
        if snd_lower(load8(p+i))!=snd_lower(load8(s+i)) {return 0;}
        i=i+1;
    }
    return 1;
}
fn snd_localhost(p,n) {
    return n>=9 && (n==9 || load8(p+n-10)==46) && snd_equal(p+n-9,9,"localhost",9);
}
fn snd_space(c) {return c==32 || c==9 || c==13;}
fn snd_skip(p,at,end) {
    while at<end && snd_space(load8(p+at)) {at=at+1;}
    return at;
}
fn snd_token(p,at,end) {
    while at<end && !snd_space(load8(p+at)) {at=at+1;}
    return at;
}

// A non-null host selects /etc/hosts. Otherwise collect nameserver lines.
// Ignore comments, malformed addresses and duplicate entries in both files.
fn snd_config(p,n,host,hn,port,rows) {
    let cap=16;if !host {cap=3;}
    let at=0;let count=0;
    while at<n && count<cap {
        let end=at;
        while end<n && load8(p+end)!=10 && load8(p+end)!=35 && load8(p+end)!=59 {end=end+1;}
        let first=snd_skip(p,at,end);
        let last=snd_token(p,first,end);
        let next=snd_skip(p,last,end);
        if host {
            let match=0;
            while next<end && !match {
                let stop=snd_token(p,next,end);
                match=snd_equal(p+next,stop-next,host,hn);
                next=snd_skip(p,stop,end);
            }
            if match && snd_numeric(p+first,last-first,port,rows+32*count) {
                count=snd_unique(rows,count);
            }
        }else if last-first==10 && crypto_equal(p+first,"nameserver",10) {
            let stop=snd_token(p,next,end);
            if snd_numeric(p+next,stop-next,port,rows+32*count) {
                count=snd_unique(rows,count);
            }
        }
        at=end;
        while at<n && load8(p+at)!=10 {at=at+1;}
        at=at+1;
    }
    return count;
}

// One recursive IN query, no search suffix or EDNS. host[0..n) is validated
// by snd_hostname. The maximum query occupies 12 + 255 + 4 = 271 bytes.
fn snd_query(q,host,n,kind,id) {
    if n<1 || n>253 || (kind!=1 && kind!=28) {return -1;}
    snd_put16(q,id);snd_put16(q+2,256);snd_put16(q+4,1);
    cr_fill(q+6,0,6);
    let label=12;let i=0;
    while i<n {
        let c=snd_lower(load8(host+i));
        if c==46 {store8(q+label,12+i-label);label=13+i;}
        else {store8(q+13+i,c);}
        i=i+1;
    }
    store8(q+label,12+n-label);store8(q+13+n,0);
    snd_put16(q+14+n,kind);snd_put16(q+16+n,1);
    return n+18;
}

// Read one label length or the full two-byte compression pointer. Check
// both the packet extent and remaining expanded-name space before copying.
fn snd_label(p,at,limit,used) {
    let size=load8(p+at);
    if size>=192 {
        if at+2>limit {return -1;}
        return snd_u16(p+at);
    }
    if size>63 || at+1+size>limit || used+1+size>255 {return -1;}
    return size;
}
fn snd_pointer(marks,at,target,hops) {
    return hops<16 && target>=12 && target<at && load8(marks+target)!=0;
}

// A decoded name is one length byte and up to 255 bytes of lower-case
// wire labels, including the root. Label boundaries remain significant.
// Pointers must refer to an earlier label in a name already encountered.
fn snd_name(p,n,at,out,marks) {
    let limit=n;let resume=0;let used=0;let hops=0;
    while at<limit {
        let size=snd_label(p,at,limit,used);
        if size<0 {return -1;}
        if !resume {store8(marks+at,1);}
        if size>=192 {
            let target=size&16383;
            if !snd_pointer(marks,at,target,hops) {return -1;}
            if !resume {resume=at+2;}
            hops=hops+1;limit=at;at=target;
        }else {
            store8(out+1+used,size);used=used+1;at=at+1;
            if !size {
                store8(out,used);
                if resume {return resume;}
                return at;
            }
            let i=0;
            while i<size {
                store8(out+1+used+i,snd_lower(load8(p+at+i)));i=i+1;
            }
            at=at+size;used=used+size;
        }
    }
    return -1;
}
fn snd_same_name(a,b) {
    return load8(a)==load8(b) && crypto_equal(a+1,b+1,load8(a));
}

// Check the transaction, QR, standard opcode, reserved Z bit and exactly
// one question. The caller handles TC and NXDOMAIN after matching the echo.
fn snd_header(p,n,id) {
    if n<12 || n>4096 || snd_u16(p)!=id || snd_u16(p+4)!=1 {return 0;}
    let flags=snd_u16(p+2);let code=flags&15;
    return (flags&0xf840)==0x8000 && (code==0 || code==3);
}
fn snd_rr_end(p,n,at) {
    if at<0 || n<10 || at>n-10 {return -1;}
    let end=at+10+snd_u16(p+at+8);
    if end>n {return -1;}
    return end;
}

// Each record occupies 528 bytes: type, RDATA address, owner, CNAME target.
// Validate the full envelope before selecting any addresses. Decode common
// name-bearing RDATA so later glue records can legally refer back to it.
fn snd_records(p,n,at,count,table,marks) {
    let i=0;
    while i<count {
        let record=table+i*528;
        let head=snd_name(p,n,at,record+16,marks);
        let end=snd_rr_end(p,n,head);
        if end<0 {return 0;}
        let kind=snd_u16(p+head);let cls=snd_u16(p+head+2);
        let data=head+10;let len=end-data;
        store64(record,0);store64(record+8,p+data);
        if cls==1 {
            store64(record,kind);
            if (kind==1 && len!=4) || (kind==28 && len!=16) {return 0;}
            if kind==2 || kind==5 || kind==12 || kind==39 {
                if snd_name(p,end,data,record+272,marks)!=end {return 0;}
            }else if kind==6 {
                let next=snd_name(p,end,data,record+272,marks);
                if next<0 || snd_name(p,end,next,record+272,marks)!=end-20 {return 0;}
            }else if kind==15 {
                if len<3 || snd_name(p,end,data+2,record+272,marks)!=end {return 0;}
            }
        }
        if kind==41 && load8(p+head+4)!=0 {return 0;}
        at=end;i=i+1;
    }
    return at==n;
}

// Classification after decoding the class and comparing the owner name.
// Only an exact match to the requested address family may supply data.
fn snd_answer_kind(same,rr,kind) {
    if !same {return 0;}
    if rr==5 {return 5;}
    if rr!=1 && rr!=28 {return 0;}
    if rr!=kind {return -1;}
    return rr;
}

// Only IN answers owned by the question or its unique CNAME chain count.
// Answer order is immaterial. Authority and additional records cannot supply
// addresses. Conflicting aliases, mixed alias/address data and cycles fail.
fn snd_select(table,count,wanted,kind,port,rows) {
    let depth=0;
    while depth<=8 {
        let alias=0;let addresses=0;let found=0;let i=0;
        while i<count {
            let record=table+i*528;
            let rr=snd_answer_kind(snd_same_name(record+16,wanted),load64(record),kind);
            if rr==5 {
                if alias && !snd_same_name(alias,record+272) {return -1;}
                alias=record+272;
            }else if rr {
                addresses=1;
                if rr>0 && found<16 {
                    let row=rows+32*found;
                    if rr==1 {cr_copy(snd_address(row,2,port),load64(record+8),4);}
                    else {cr_copy16(snd_address(row,10,port),load64(record+8));}
                    found=snd_unique(rows,found);
                }
            }
            i=i+1;
        }
        if !alias {return found;}
        if addresses {return -1;}
        wanted=alias;depth=depth+1;
    }
    return -1;
}

// scratch needs 4096 + 256 + 64*528 bytes. q is the original query.
// Return -1 for a bad response, -2 for a matching truncated datagram,
// otherwise the number of validated addresses in rows (at most sixteen).
fn snd_reply(p,n,q,qn,port,rows,scratch) {
    if qn<19 || qn>271 || !snd_header(p,n,snd_u16(q)) {return -1;}
    let marks=scratch;let question=marks+4096;let table=question+256;
    cr_fill(marks,0,n);
    let next=snd_name(p,n,12,question,marks);
    if next!=qn-4 || next+4>n || load8(question)!=qn-16
        || !crypto_equal(question+1,q+12,qn-16) || !crypto_equal(p+next,q+qn-4,4) {return -1;}
    let flags=snd_u16(p+2);
    if flags&512 {return -2;}
    let answers=snd_u16(p+6);let total=answers+snd_u16(p+8)+snd_u16(p+10);
    if total>64 || !snd_records(p,n,next+4,total,table,marks) {return -1;}
    if (flags&15)==3 {return 0;}
    return snd_select(table,answers,question,snd_u16(q+qn-4),port,rows);
}
