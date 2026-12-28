// Executable configuration decisions and address bounds. The production
// decimal, line and field scans also carry checked loop contracts.
import "../config.flex";

// Require exactly yes or ask under ASCII case folding. In particular no,
// off, accept-new, a prefix or a longer word never select a trust policy.
requires n>=0 && n<=4095 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result>=-1 && result<=1;
ensures (result==0)==(n==3 && (load8(p)|32)==121 && (load8(p+1)|32)==101 && (load8(p+2)|32)==115);
ensures (result==1)==(n==3 && (load8(p)|32)==97 && (load8(p+1)|32)==115 && (load8(p+2)|32)==107);
fn scfg_prove_strict(p,n) {return scfg_flag(p,n,1);}

requires n>=0 && n<=4095 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result>=-1 && result<=1;
ensures (result==1)==(n==3 && (load8(p)|32)==121 && (load8(p+1)|32)==101 && (load8(p+2)|32)==115);
ensures (result==0)==(n==2 && (load8(p)|32)==110 && (load8(p+1)|32)==111);
fn scfg_prove_batch(p,n) {return scfg_flag(p,n,0);}

// Exercise the public permission to prompt over an arbitrary state, ask
// flag and batch flag. Only the exact resolved, interactive case can ask.
requires c>0 && c<=0x7fffffffffffffff-163840 && readable_bytes(c,32);
reads bytes(c,32);
modifies nothing;
ensures result==(load64(c)==1 && load64(c+16)==1 && load64(c+24)==0);
fn scfg_prove_ask(c) {return ssh_config_ask(c);}

// First applicable value wins across two sources, including when it is
// zero. The first call can model a CLI override or an inactive Host block.
requires writable_bytes(slot,8) && load64(slot)>=-1;
requires first>=0 && second>=0;
reads bytes(slot,8);
modifies bytes(slot,8);
ensures old(load64(slot))<0 || load64(slot)==old(load64(slot));
ensures old(load64(slot))>=0 || !active || load64(slot)==first;
ensures old(load64(slot))>=0 || active || load64(slot)==second;
ensures result==1;
fn scfg_prove_first(slot,first,second,active) {
    return scfg_scalar(slot,first,active) && scfg_scalar(slot,second,1);
}

requires writable_bytes(slot,8) && value<0;
reads bytes(slot,8);
modifies nothing;
ensures result==0;
fn scfg_prove_invalid(slot,value,active) {return scfg_scalar(slot,value,active);}

// A rejected edit seals the handle. Even with a partially populated
// header, getters must not read or publish the scalar fields.
requires c>0 && c<=0x7fffffffffffffff-163840 && writable_bytes(c,8);
reads bytes(c,8);
modifies bytes(c,8);
ensures !result && load64(c)==-1;
fn scfg_prove_rejection(c) {
    scfg_accept(c,0);
    let editable=scfg_editable(c);let ready=scfg_ready(c);
    assert !editable && !ready;
    return ssh_config_port(c);
}

// A negative pattern veto survives any later positive match, while a
// list consisting only of negative patterns cannot activate a block.
ensures result==((a || b) && !(na && a) && !(nb && b));
fn scfg_prove_host(a,na,b,nb) {
    return shost_merge(shost_merge(0,a,na),b,nb)==1;
}

requires limit>=0 && limit<=2147483647 && v>=0 && v<=limit && b>=0 && b<=255;
ensures result>=-1 && result<=limit;
ensures (result>=0)==(b>=48 && b<=57 && v*10+b-48<=limit);
ensures result<0 || result==v*10+b-48;
fn scfg_prove_digit(v,b,limit) {return scfg_digit(v,b,limit);}

// The parser uses the same checked decimal reader and first-value rule
// for ports and keepalive counts. Start with an unpopulated slot.
requires n>=0 && n<=4095 && readable_bytes(p,n) && writable_bytes(slot,8);
requires load64(slot)==-1 && (limit==65535 || limit==1000);
reads bytes(p,n),bytes(slot,8);
modifies bytes(slot,8);
ensures result || load64(slot)==-1;
ensures !result || (load64(slot)>=1 && load64(slot)<=limit);
fn scfg_prove_positive(slot,p,n,limit) {return scfg_positive(slot,p,n,limit,1);}

requires total>=0 && total<=2147483;
ensures result>=-1 && result<=2147483;
ensures (result>=0)==(part>=0 && part<=2147483-total);
ensures result<0 || (result==total+part && result>=total);
fn scfg_prove_time(total,part) {return scfg_seconds(total,part);}

requires seconds>=0 && seconds<=2147483;
ensures (result<0)==(!seconds && !allow_zero);
ensures result<0 || (result==seconds*1000 && result<=2147483647);
fn scfg_prove_millis(seconds,allow_zero) {return scfg_millis(seconds,allow_zero);}

// Use the Linux x86-64 stat bytes directly. Include both size boundaries
// and the one extra byte reserved for the EOF probe.
requires readable_bytes(st,56);
reads bytes(st,56);
modifies nothing;
ensures result==(uid>=0 && uid<=0xffffffff && load64(st+16)==1 &&
    load8(st+25)==129 && (load8(st+24)&18)==0 &&
    (((load64(st+24)>>32)&0xffffffff)==uid || (load64(st+24)>>32)==0) &&
    load64(st+48)>=0 && load64(st+48)<=1048576);
ensures !result || (load64(st+48)+1>0 && load64(st+48)+1<=1048577);
fn scfg_prove_file(st,uid) {return scfg_file_meta(st,uid);}

requires readable_bytes(st,32);
reads bytes(st,32);
modifies nothing;
ensures result==(uid>=0 && uid<=0xffffffff && (load8(st+25)&240)==64 && (load8(st+24)&18)==0
    && (((load64(st+24)>>32)&0xffffffff)==uid || (load64(st+24)>>32)==0));
fn scfg_prove_directory(st,uid) {return scfg_dir_meta(st,uid);}

// Identity discovery applies exactly the private-key loader's allowlist.
requires readable_bytes(st,56);
reads bytes(st,56);
modifies nothing;
ensures result==(load64(st+16)==1 && (load64(st+24)&0xffffff7f)==0x8100
    && ((load64(st+24)>>32)&0xffffffff)==uid && load64(st+48)>0 && load64(st+48)<=65536);
fn scfg_prove_default(st,uid) {return skey_file_meta(st,uid);}

// No negative or out-of-range index can trigger a read, even when the
// caller passes an invalid handle.
requires index<0 || index>=16;
reads nothing;
modifies nothing;
ensures result==0;
fn scfg_prove_bad_index(c,index) {return ssh_config_identity(c,index);}

// Symbolic state and count at a fixed model address. Check the slot
// geometry independently as byte offsets within the allocation.
requires readable_bytes(4096,64);
requires index>=0 && index<16;
reads bytes(4096,64);
modifies nothing;
ensures (result>0)==(load64(4096)==1 && index<load64(4152));
ensures !result || result==4096+20480+4096*index;
fn scfg_prove_identity(index) {return ssh_config_identity(4096,index);}

// Policy must survive resolution even when "none" emptied the list.
requires readable_bytes(4096,80);
reads bytes(4096,80);
modifies nothing;
ensures result==(load64(4096)==1 && load64(4168)==1);
fn scfg_prove_explicit() {return ssh_config_explicit_identities(4096);}

requires index>=0 && index<16;
ensures result>=20480 && result+4096<=86016 && result+4096>result;
fn scfg_prove_slot(index) {return scfg_id(0,index);}

// The socket name input includes local and remote hosts, decimal port,
// remote username and bare jump host. The padded blocks, schedule and
// digest all fit below the home directory in the same allocation.
requires n>=0 && n<=64+254+5+255+254;
ensures result>=n+9 && (result&63)==0 && result<=896;
ensures 2880+result+128+20<=4096;
fn scfg_prove_socket_name(n) {return shost_padded(n);}

// No new field is published through its public getter on a partial or
// rejected parse. Only the state word is readable in this model.
requires readable_bytes(4096,8) && load64(4096)!=1;
reads bytes(4096,8);
modifies nothing;
ensures result==0;
fn scfg_prove_hidden() {
    return ssh_config_jump(4096) || ssh_config_certificate(4096,0)
        || ssh_config_explicit_certificates(4096) || ssh_config_agent(4096)
        || ssh_config_master(4096) || ssh_config_persist(4096) || ssh_config_compression(4096)
        || ssh_config_identities_only(4096) || ssh_config_tty(4096)
        || ssh_config_kex(4096) || ssh_config_hostkeys(4096);
}

requires index<0 || index>=16;
reads nothing;
modifies nothing;
ensures result==0;
fn scfg_prove_bad_certificate(c,index) {return ssh_config_certificate(c,index);}

requires readable_bytes(4096,8) && readable_bytes(5504,8);
requires index>=0 && index<16;
reads bytes(4096,8),bytes(5504,8);
modifies nothing;
ensures (result>0)==(load64(4096)==1 && index<load64(5504));
ensures !result || result==4096+86016+4096*index;
ensures !result || (result>=4096+86016 && result+4096<=4096+151552);
fn scfg_prove_certificate(index) {return ssh_config_certificate(4096,index);}

// The explicit bit survives an empty list after CertificateFile none.
requires readable_bytes(4096,8) && readable_bytes(5904,8);
reads bytes(4096,8),bytes(5904,8);
modifies nothing;
ensures result==(load64(4096)==1 && load64(5904)==1);
fn scfg_prove_explicit_certificates() {return ssh_config_explicit_certificates(4096);}

// The permanent mode occupies a distinct slot value from an unset
// scalar (-1), disabled sharing (0) or any positive whole-second timeout.
requires readable_bytes(4096,8) && readable_bytes(5520,8);
requires load64(4096)==1 && load64(5520)>=0 && load64(5520)<=2147483000;
reads bytes(4096,8),bytes(5520,8);
modifies nothing;
ensures (result==0)==(load64(5520)==0);
ensures (result== -1)==(load64(5520)==1);
ensures load64(5520)<=1 || result==load64(5520);
fn scfg_prove_persist() {return ssh_config_persist(4096);}

// Negate an entire Match criterion only after checking its syntax.
// Invalid data remains an error even after an earlier false condition.
requires active==0 || active==1;
requires neg==0 || neg==1;
requires hit>= -1 && hit<=1;
ensures (result<0)==(hit<0);
ensures (result==1)==(hit>=0 && active && hit!=neg);
ensures result>= -1 && result<=1;
fn scfg_prove_condition(active,hit,neg) {return scfg_condition(active,hit,neg);}

// A native -W translation must retain both destination placeholders,
// with either no brackets or brackets around only the host.
requires n>=0 && n<=16384 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==((n==5 && load8(p)==37 && load8(p+1)==104 && load8(p+2)==58
        && load8(p+3)==37 && load8(p+4)==112)
    || (n==7 && load8(p)==91 && load8(p+1)==37 && load8(p+2)==104 && load8(p+3)==93
        && load8(p+4)==58 && load8(p+5)==37 && load8(p+6)==112));
fn scfg_prove_proxy_target(p,n) {return scfg_proxy_target(p,n);}

// Count, byte and scan budgets all use this update. Invalid inputs
// leave the counter untouched, including a signed-word wrap attempt.
requires writable_bytes(4096,8) && limit>=0;
reads bytes(4096,8);
modifies bytes(4096,8);
ensures result==(old(load64(4096))>=0 && amount>=0
    && old(load64(4096))+amount>=old(load64(4096)) && old(load64(4096))+amount<=limit);
ensures result || load64(4096)==old(load64(4096));
ensures !result || load64(4096)==old(load64(4096))+amount;
fn scfg_prove_budget(amount,limit) {return scfg_charge(4096,amount,limit);}

// At the depth bound no candidate stat or stack bytes are accessible.
requires readable_bytes(5552,8) && (load64(5552)<0 || load64(5552)>=17);
reads bytes(5552,8);
modifies nothing;
ensures result==0;
fn scfg_prove_depth(st) {return scfg_push(4096,st);}

// With one active file and available budgets, a candidate is accepted
// exactly when (device,inode) is distinct, even across a different path.
requires writable_bytes(5552,24) && writable_bytes(5632,32);
requires readable_bytes(8192,56) && load64(5552)==1;
requires load64(5560)>=1 && load64(5560)<256;
requires load64(5568)>=0 && load64(5568)<=3145728;
requires load64(8240)>=0 && load64(8240)<=1048576;
reads bytes(5552,24),bytes(5632,32),bytes(8192,56);
modifies bytes(5552,24),bytes(5648,16);
ensures result==(load64(5632)!=load64(8192) || load64(5640)!=load64(8200));
ensures !result || (load64(5552)==2 && load64(5560)==old(load64(5560))+1);
ensures result || (load64(5552)==1 && load64(5560)==old(load64(5560)));
ensures !result || (load64(5648)==load64(8192) && load64(5656)==load64(8200));
ensures !result || load64(5568)==old(load64(5568))+load64(8240);
ensures result || load64(5568)==old(load64(5568));
fn scfg_prove_cycle() {return scfg_push(4096,8192);}

// For any bytes returned by getdents64, the record includes at least
// one name byte and fits completely within the unread part of the batch.
requires n>=0 && n<=8192 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures !result || (result>=20 && result<=n && result-19>=1 && result-19<=8173);
ensures !result || result==load8(p+16)+256*load8(p+17);
ensures result || n<20 || load8(p+16)+256*load8(p+17)<20 || load8(p+16)+256*load8(p+17)>n;
fn scfg_prove_record(p,n) {return scfg_record(p,n);}

// One matcher step for an arbitrary remaining component. Only '*' can
// set a retry point, and only a file class can consume multiple bytes.
requires n>=0 && n<=1023 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result>= -1 && result<=n;
ensures n || !result;
ensures (result== -1)==(n && load8(p)==42);
ensures !n || load8(p)!=63 || result==1;
ensures result<=1 || (file && load8(p)==91 && result>=3);
fn scfg_prove_glob_step(p,n,ch,file) {return scfg_glob_step(p,n,ch,file);}

// Keep the trailing NUL even when expansion changes a component's size.
ensures (result>0)==(prefix>=0 && prefix<4096 && name>=1 && name<=255
    && suffix>=0 && suffix<4096 && prefix+name+suffix<4096);
ensures result>=0 && result+1<=4096;
ensures !result || result==prefix+name+suffix;
fn scfg_prove_join(prefix,name,suffix) {return scfg_join_size(prefix,name,suffix);}
