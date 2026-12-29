import "../approval.flex";

// Absolute bounds prevent signed overflow even at the timestamp limit.
ensures (result!=0)==(now>=0 && now<253402300800000 && ttl>0 && ttl<=300000
    && now+ttl<253402300800000);
ensures !result || (result==now+ttl && result<=253402300799999);
fn fa_prove_expiry(now,ttl) {return fa_deadline(now,ttl);}

ensures result==(start>=0 && start<=now && now<end && end<=253402300799999 && end-start<=300000);
ensures !result || (end>start && end>now && now>=start);
fn fa_prove_live(start,end,now) {return fa_live(start,end,now);}

// Both a successful and a failed authentication consume the pending
// marker before any cryptographic or caller-controlled input is parsed.
requires writable_bytes(4096,8);
reads bytes(4096,8);
modifies bytes(4096,8);
ensures result==(old(load64(4096))==1);
ensures load64(4096)!=1;
fn fa_prove_consume() {return fa_consume(4096);}

requires writable_bytes(4096,8);
reads bytes(4096,8);
modifies bytes(4096,8);
ensures result== -1 && load64(4096)==0;
fn fa_prove_replay(c,kind,subject,digest,now,previous,raw,n) {
    store64(4096,1);
    fa_consume(4096);
    return fido_finish(4096,c,kind,subject,digest,now,previous,raw,n);
}

requires n!=72;
requires writable_bytes(4096,8);
reads bytes(4096,8);
modifies bytes(4096,8);
ensures result==0 && load64(4096)==0;
fn fa_prove_wrong_width(n) {
    store64(4096,1);
    return fa_take(4096,n);
}

requires n!=48;
reads nothing;
modifies nothing;
ensures result==0;
fn fa_prove_short_challenge(d,c,kind,subject,digest,challenge,n,pin,pn,out) {
    return fido_respond(d,c,kind,subject,digest,challenge,n,pin,pn,out);
}

// Flags are UP and UV plus the two legal backup flags. They are
// authenticated as part of the signed message.
ensures result==(!padding && (flags==5 || flags==13 || flags==29) && (flags&8)==(registered&8));
fn fa_prove_flags(flags,registered,padding) {return fa_flags(flags,registered,padding);}

ensures result==(kind==2 || kind==4);
fn fa_prove_digest(kind) {return fa_digest_kind(kind);}

reads nothing;
modifies nothing;
ensures result==((kind==1 && n>11) || (kind==2 && n>13) || ((kind==3 || kind==4) && n==12));
fn fa_prove_rp_size(kind,n) {return fa_scope_size(kind,n);}
