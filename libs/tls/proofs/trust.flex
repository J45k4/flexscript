// Source contracts for the trust loader. tt_line, tt_compact and tt_name
// also carry loop invariants in the implementation. No filesystem axioms.
import "../trust.flex";

// Exact input limit, complete slot array, and one writable EOF probe.
ensures (result!=0)==(n>=1 && n<=8388608);
ensures !result || (result==32784+n+1 && result>n && result<=8421393);
fn tt_prove_allocation(n) {return tt_bytes(n);}

// The memory constructors check the complete span before making a copy.
reads nothing;
modifies nothing;
ensures result==(n>=1 && n<=1048576 && p>0 && p+n>p);
fn tt_prove_der_input(p,n) {return tt_input(p,n,0);}

reads nothing;
modifies nothing;
ensures result==(n>=1 && n<=8388608 && p>0 && p+n>p);
fn tt_prove_pem_input(p,n) {return tt_input(p,n,1);}

// Compose all three nested DER reads over a model buffer at full capacity.
// The executable tt_field contract separately checks arbitrary addresses
// and the exact readable size of each field, including truncated headers.
requires n>=0 && n<=1048576 && readable_bytes(4096,1048576);
modifies nothing;
ensures result==0 || result==1;
ensures !result || (n>=12 && load8(4096)==48);
fn tt_prove_frame(n) {return tt_frame(4096,n);}

// The count protects both ends of the table, even for extreme indices.
requires readable_bytes(4096,8) && load64(4096)>=0 && load64(4096)<=2048;
reads bytes(4096,8);
modifies nothing;
ensures (result!=0)==(i>=0 && i<load64(4096));
ensures !result || (result==4112+16*i && result>=4112 && result+16<=36880);
fn tt_prove_slot(i) {return tt_slot(4096,i);}

requires readable_bytes(4096,32784) && load64(4096)>=0 && load64(4096)<=2048;
reads bytes(4096,32784);
modifies nothing;
ensures (i>=0 && i<load64(4096)) || result==0;
ensures i<0 || i>=load64(4096) || result==load64(4112+16*i);
fn tt_prove_data(i) {return tls_trust_data(4096,i);}

requires readable_bytes(4096,32784) && load64(4096)>=0 && load64(4096)<=2048;
reads bytes(4096,32784);
modifies nothing;
ensures (i>=0 && i<load64(4096)) || result==0;
ensures i<0 || i>=load64(4096) || result==load64(4120+16*i);
fn tt_prove_size(i) {return tls_trust_size(4096,i);}

// Arbitrary DER pointer and length. Only the next record and the count
// may change. In particular, a full table cannot overwrite the payload.
requires writable_bytes(4096,32784) && count>=0 && count<2048 && load64(4096)==count;
reads bytes(4096,8),bytes(4112+16*count,16);
modifies bytes(4096,8),bytes(4112+16*count,16);
ensures result==1 && load64(4096)==count+1;
ensures load64(4112+16*count)==p && load64(4120+16*count)==n;
fn tt_prove_insert(count,p,n) {return tt_insert(4096,p,n);}

requires readable_bytes(t,8) && load64(t)>=2048;
reads bytes(t,8);
modifies nothing;
ensures !result;
fn tt_prove_full(t,p,n) {return tt_insert(t,p,n);}

// Independently spell out the exact CERTIFICATE delimiters. Also covers
// all short lines, overlong labels, and unsupported TRUSTED CERTIFICATE.
requires n>=0 && n<=8388608 && readable_bytes(4096,n);
reads bytes(4096,n);
modifies nothing;
ensures result==(n==27 && load64(4096)==0x4745422d2d2d2d2d && load64(4104)==0x4954524543204e49
    && load64(4112)==0x2d2d455441434946 && load64(4115)==0x2d2d2d2d2d455441);
fn tt_prove_begin(n) {return tt_begin(4096,n);}

requires n>=0 && n<=8388608 && readable_bytes(4096,n);
reads bytes(4096,n);
modifies nothing;
ensures result==(n==25 && load64(4096)==0x444e452d2d2d2d2d && load64(4104)==0x4946495452454320
    && load64(4112)==0x2d2d2d2d45544143 && load64(4113)==0x2d2d2d2d2d455441);
fn tt_prove_end(n) {return tt_end(4096,n);}

// Consumption of one scanned line always advances and never passes EOF,
// including a final line without a newline.
requires n>=1 && n<=8388608 && at>=0 && at<n;
requires readable_bytes(p,n-at);
reads bytes(p,n-at);
modifies nothing;
ensures result== -1 || (result>at && result<=n);
fn tt_prove_line_step(p,n,at) {
    let size=tt_line(p,n-at);
    if size<0 {return -1;}
    return at+size+(size<n-at);
}

// Linux regular-file mode and budget. The maximum legal read request
// also includes the one-byte EOF probe.
requires readable_bytes(st,56) && left>=0 && left<=8388608;
reads bytes(st,56);
modifies nothing;
ensures (result>0)==((load8(st+25)&240)==128 && load64(st+48)>=1 && load64(st+48)<=left);
ensures result>=0 && result<=left && result+1<=8388609;
ensures !result || result==load64(st+48);
fn tt_prove_regular(st,left) {return tt_regular(st,left);}

requires readable_bytes(4096,288);
reads bytes(4096,288);
modifies nothing;
ensures result==(load64(4144)==load64(4288) && load64(4184)==load64(4328)
    && load64(4192)==load64(4336) && load64(4200)==load64(4344) && load64(4208)==load64(4352));
fn tt_prove_stable() {return tt_stable(4096);}

requires left>=0 && left<=8388608 && interrupts>=0 && interrupts<=8;
ensures result>= -1 && result<=left;
ensures (result==left)==(got== -4 && interrupts<8);
ensures (result>=0 && result<left)==(got>0 && got<=left);
ensures result<0 || got== -4 || result+got==left;
fn tt_prove_read(left,got,interrupts) {return tt_read_left(left,got,interrupts);}

// Each accepted getdents64 record advances by a positive distance with
// at least one byte available for the name and no access to the next record.
requires n>=0 && n<=8192 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures !result || (result>=20 && result<=n && result-19>=1 && result-19<=8173);
ensures !result || result==load8(p+16)+256*load8(p+17);
ensures result || n<20 || load8(p+16)+256*load8(p+17)<20 || load8(p+16)+256*load8(p+17)>n;
fn tt_prove_record(p,n) {return tt_record(p,n);}

// Exact extension policy on arbitrary bytes, including names shorter
// than a suffix, hidden files, and every upper/lowercase combination.
requires n>=0 && n<=255 && readable_bytes(4096,n);
reads bytes(4096,n);
modifies nothing;
ensures result==0 || result==1;
fn tt_prove_named(n) {
    let ok=tt_named(4096,n);
    if n<=4 || load8(4096)==46 || load8(4096+n-4)!=46 {
        assert !ok;
        return ok;
    }
    let a=load8(4096+n-3)|32;
    let b=load8(4096+n-2)|32;
    let c=load8(4096+n-1)|32;
    assert ok==((a==112 && b==101 && c==109) || (a==99 && b==114 && c==116)
        || (a==99 && b==101 && c==114) || (a==100 && b==101 && c==114));
    return ok;
}
