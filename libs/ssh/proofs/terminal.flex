// Check the production helpers. No assumptions about syscalls, network
// progress or SSH peers are used in these contracts.
import "../terminal.flex";

// All three capture destinations are representable, nonoverlapping spans.
// In particular no payload can overwrite either count.
ensures !result || (a>=0 && n>=0 && a+n>=a && (a>0 || n==0));
ensures !result || (b>=0 && m>=0 && b+m>=b && (b>0 || m==0));
ensures !result || (p>0 && p+16>p);
ensures !result || (n==0 || m==0 || a+n<=b || b+m<=a);
ensures !result || (n==0 || a+n<=p || p+16<=a);
ensures !result || (m==0 || b+m<=p || p+16<=b);
fn sht_prove_layout(a,n,b,m,p) {return sht_layout(a,n,b,m,p);}

// The capture count can approach the largest signed word. Bounding the
// new chunk by the difference before addition rules out wrapped lengths.
ensures (result<0)==(at<0 || at>cap || n<0);
ensures at<0 || at>cap || n<0 || n>cap-at || result==n;
ensures at<0 || at>cap || n<0 || n<=cap-at || result==cap-at;
fn sht_prove_keep(at,cap,n) {return sht_keep(at,cap,n);}

// Arbitrary binary payload at the exact boundary and one byte over it.
// Only the selected counter and the free suffix may be written.
requires writable_bytes(4096,23) && writable_bytes(8192,16);
requires readable_bytes(12288,16);
reads bytes(4096,23),bytes(8192,16),bytes(12288,16);
modifies bytes(4103,16),bytes(8200,8);
ensures result && load64(8200)==23;
ensures forall i in 0..16: load8(4103+i)==old(load8(12288+i));
fn sht_prove_append() {
    store64(8200,7);
    return sht_append(4096,23,8200,12288,16);
}

requires writable_bytes(4096,23) && writable_bytes(8192,16);
requires readable_bytes(12288,17);
reads bytes(4096,23),bytes(8192,16),bytes(12288,16);
modifies bytes(4103,16),bytes(8200,8);
ensures !result && load64(8200)==23;
ensures forall i in 0..16: load8(4103+i)==old(load8(12288+i));
fn sht_prove_truncated() {
    store64(8200,7);
    return sht_append(4096,23,8200,12288,17);
}

// Confirm exactly the raw-mode changes, including the two Linux c_cc
// offsets. The rest of the line discipline and control bytes are framed out.
requires writable_bytes(t,36);
reads bytes(t,36);
modifies bytes(t,16),bytes(t+22,2);
ensures result==t;
ensures (load64(t)&0xffffffff)==(old(load64(t))&0xffffe000);
ensures (load64(t)>>32)==((old(load64(t))>>32)&(~1));
ensures (load64(t+8)&0xffffffff)==((old(load64(t+8))&0xfffffecf)|48);
ensures (load64(t+8)>>32)==((old(load64(t+8))>>32)&(~0x804b));
ensures load8(t+22)==0 && load8(t+23)==1;
fn sht_prove_raw(t) {return sht_raw(t);}

ensures (result>>16)>0 && (result>>16)<=65535 && (result&65535)>0;
ensures (v&65535)!=0 || (result&65535)==24;
ensures (v&65535)==0 || (result&65535)==(v&65535);
ensures (v&0xffff0000)!=0 || (result>>16)==80;
ensures (v&0xffff0000)==0 || (result>>16)==((v>>16)&65535);
fn sht_prove_dimensions(v) {return sht_dimensions(v);}

// For every caller mask, only newly blocked signals are eligible for
// consumption. Include the resize notification only for a shell.
ensures (result&blocked)==0;
ensures (result&(~0x8000000))==((1|2|4|(1<<12)|(1<<14)|(7<<19))&(~blocked));
ensures ((result>>27)&1)==(shell!=0 && !(blocked&(1<<27)));
fn sht_prove_mask(shell,blocked) {return sht_mask(shell,blocked);}

// Disable unused descriptors with fd=-1, including unsolicited hangups.
requires writable_bytes(p,8);
requires fd>=0 && fd<2147483648 && (event==1 || event==4 || event==5);
reads bytes(p,8);
modifies bytes(p,8);
ensures load64(p)==result && (result>>48)==0;
ensures !active || ((result&0xffffffff)==fd && (result>>32)==event);
ensures active || result==0xffffffff;
fn sht_prove_poll(p,fd,event,active) {return sht_poll(p,fd,event,active);}

requires readable_bytes(p,8);
reads bytes(p,8);
modifies nothing;
ensures result==load8(p+6)+256*load8(p+7);
fn sht_prove_ready(p) {return sht_ready(p);}

// Require both in-flight data and remote credit before asking the kernel
// for writability. Peer reads remain enabled until close even after EOF.
ensures (result&1)==(!closed);
ensures ((result&2)!=0)==(!closed && !sent && !left);
ensures ((result&4)!=0)==(!closed && !sent && left!=0 && credit>0);
ensures (result&7)==result && (result&6)!=6;
fn sht_prove_interest(sent,closed,left,credit) {return sht_interest(sent,closed,left,credit);}

// No overwriting an undrained suffix. Every accepted count fits exactly
// in the payload area of a slot, even for an arbitrary read result.
requires writable_bytes(q,24);
reads bytes(q,24);
modifies bytes(q,16);
ensures result==(old(load64(q+8))==0 && n>0 && n<=32768);
ensures !result || (load64(q)==0 && load64(q+8)==n);
ensures result || (load64(q)==old(load64(q)) && load64(q+8)==old(load64(q+8)));
fn sht_prove_fill(q,n) {
    let size=sht_slot();
    let ok=sht_fill(q,n);
    assert !ok || 24+load64(q+8)<=size;
    return ok;
}

requires left>=0 && left<=32768 && credit>=0;
ensures result>=0 && result<=left && result<=credit;
ensures result==left || result==credit;
ensures (result==0)==(left==0 || credit==0);
fn sht_prove_send(left,credit) {return sht_limit(left,credit);}

// Partial writes leave the first unsent byte at offset+n and preserve
// the endpoint. Completion resets both words. Errors change neither.
requires writable_bytes(q,24);
requires load64(q)>=0 && load64(q)<=32768;
requires load64(q+8)>=0 && load64(q+8)<=32768-load64(q);
reads bytes(q,24);
modifies bytes(q,16);
ensures result==(n>0 && n<=old(load64(q+8)));
ensures !result || load64(q+8)==old(load64(q+8))-n;
ensures !result || load64(q+8)==0 || load64(q)==old(load64(q))+n;
ensures !result || load64(q+8)!=0 || load64(q)==0;
ensures result || (load64(q)==old(load64(q)) && load64(q+8)==old(load64(q+8)));
ensures load64(q)>=0 && load64(q)<=32768 && load64(q+8)>=0 && load64(q+8)<=old(load64(q+8));
fn sht_prove_advance(q,n) {return sht_advance(q,n);}
