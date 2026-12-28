// Source obligations for the server role, including shared client code
// where the server uses the same executable state and memory operations.
import "../server12.flex";
import "server12-flight.flex";

ensures (result==0)==(mutual!=0 && resumed!=0);
ensures (result==1)==(mutual!=0 && !resumed);
ensures (result==2)==(!mutual && !resumed);
ensures (result==6)==(!mutual && resumed!=0);
fn nts12_prove_initial(mutual,resumed) {return nts12_initial(mutual,resumed);}

// Exact dispatch rules. A client cannot skip either authentication
// message in mTLS, insert a message at CCS or renegotiate after Finished.
ensures !result || (n>=9 && n<=262144 && result>phase && result<=8);
ensures (result==2)==(phase==1 && mutual && type==11 && n>=11 && n<=262144);
ensures (result==3)==(phase==2 && mutual && type==16 &&
    ((group==29 && n==37) || (group==23 && n==70)));
ensures (result==6)==((phase==2 && !mutual && type==16 &&
    ((group==29 && n==37) || (group==23 && n==70))) ||
    (phase==3 && mutual && type==15 && n>=9 && n<=1032));
ensures (result==8)==(phase==7 && type==20 && n==16);
ensures !result || result==2 || result==3 || result==6 || result==8;
fn nts12_prove_next(phase,mutual,group,type,n) {
    return nts12_next(phase,mutual,group,type,n);
}

ensures result==(next==2 || next==3 || ((next==6 || next==8) && last!=0));
fn nts12_prove_boundary(next,last) {return nts12_boundary(next,last);}

requires n>=0 && n<=262144 && readable_bytes(m,n);
reads bytes(m,n);
modifies nothing;
ensures result==((group==29 && n==37 && load8(m+4)==32) ||
    (group==23 && n==70 && load8(m+4)==65 && load8(m+5)==4));
fn nts12_prove_ecpoint(group,m,n) {return nts12_point(group,m,n);}

// An incomplete handshake header or body cannot be overtaken by CCS.
requires writable_bytes(s,64);
reads bytes(s,64);
modifies bytes(s,8);
ensures result==(old(load64(s))==6 && !load64(s+56) && value==1);
ensures !result || load64(s)==7;
ensures result || load64(s)==old(load64(s));
fn nts12_prove_ccs(s,value) {return nt12_change_cipher(s,value);}

// At the only transition to established, test the actual phase, pending
// client proof, exact record boundary, header and every verify_data byte.
// Both operands are erased on success, neither is changed on rejection.
requires writable_bytes(s,55312);
reads bytes(s,376),bytes(s+55296,16);
modifies bytes(s,8),bytes(s+360,16),bytes(s+55296,16);
ensures result==(old(load64(s))==7 && last!=0 && n==16 && !load64(s+112) &&
    ((mutual && load64(s+120) && !load64(s+104)) || (!mutual && !load64(s+120))) &&
    old(load8(s+55296))==20 && !old(load8(s+55297)) && !old(load8(s+55298)) &&
    old(load8(s+55299))==12 &&
    (forall i in 0..12: old(load8(s+55300+i))==old(load8(s+360+i))));
ensures !result || (load64(s)==8 && (forall i in 0..16: !load8(s+55296+i) && !load8(s+360+i)));
ensures result || load64(s)==old(load64(s));
ensures result || (forall i in 0..16: load8(s+55296+i)==old(load8(s+55296+i)) &&
    load8(s+360+i)==old(load8(s+360+i)));
fn nts12_prove_finished(s,n,last,mutual) {
    return nts12_accept(s,nt12_msg(s),n,last,mutual);
}

requires readable_bytes(s,352);
reads bytes(s,128);
modifies nothing;
ensures (result!=0)==(load64(s)==8 && load64(s+120)!=0);
ensures !result || result==s+320;
fn nts12_prove_fingerprint(s) {return nts12_fingerprint(s);}

requires readable_bytes(s,112);
reads bytes(s,112);
modifies nothing;
ensures result==(load64(s)==8 && load64(s+104)!=0);
fn nts12_prove_resumed(s) {return nts12_resumed(s);}

// Record admission is exclusive to the corresponding cipher epoch.
ensures !result || (version==0x0303 && n>=1 && n<=16408);
ensures !result || (phase>=1 && phase<=3 && type==22 && n<=16384)
    || (phase==6 && type==20 && n==1) || (phase==7 && type==22 && n>=17 && n<=40)
    || (phase==8 && ((type==21 && (n==18 || n==26)) || type==23));
ensures (phase<1 || phase>3) || result==(version==0x0303 && type==22 && n>=1 && n<=16384);
ensures phase!=6 || result==(version==0x0303 && type==20 && n==1);
fn nts12_prove_header(phase,suite,type,version,n) {
    return nts12_header_ok(phase,suite,type,version,n);
}

requires phase==7 || phase==8;
ensures result<0 || suite==0xc02b || suite==0xc02c || suite==0xc02f ||
    suite==0xc030 || suite==0xcca8 || suite==0xcca9;
ensures result== -1 || (result>=0 && result<=16384 && n+5<=17408);
ensures result<0 || (phase==7 && type==22 && result>=1 && result<=16) ||
    (phase==8 && ((type==21 && result==2) || type==23));
ensures result<0 || ((suite==0xcca8 || suite==0xcca9) && n-result==16) ||
    ((suite!=0xcca8 && suite!=0xcca9) && n-result==24);
fn nts12_prove_protected(phase,suite,type,n) {
    if !nts12_header_ok(phase,suite,type,0x0303,n) {return -1;}
    return n-nt12_overhead(suite);
}

// Both reassembly loops use this step for partial headers and bodies.
requires have>=0 && have<=need && need<=262144 && available>=0;
ensures result>=0 && result<=available && have+result<=need;
ensures have+result==need || result==available;
ensures (result==0)==(available==0 || have==need);
fn nts12_prove_take(have,need,available) {return nt12_take(need-have,available);}

// The first server flight may exceed the single-record queue limit.
requires writable_bytes(s,48);
requires load64(s+32)>=0 && load64(s+32)<=270421;
requires load64(s+40)>=0 && load64(s+40)<=270421-load64(s+32);
reads bytes(s,48);
modifies bytes(s+32,16);
ensures result==(load64(s)>=0 && n>=0 && n<=old(load64(s+40)));
ensures !result || load64(s+40)==old(load64(s+40))-n;
ensures !result || load64(s+32)>=0;
ensures !result || !load64(s+40) || load64(s+32)==old(load64(s+32))+n;
ensures !result || load64(s+40) || !load64(s+32);
ensures result || (load64(s+32)==old(load64(s+32)) && load64(s+40)==old(load64(s+40)));
fn nts12_prove_drain(s,n) {return nts12_drain(s,n);}

// Only authenticated application plaintext reaches this transition.
requires writable_bytes(s,88);
reads bytes(s,88);
modifies bytes(s+64,16);
ensures result==(type==23 && load64(s)==8 && !load64(s+56) && !old(load64(s+72))
    && !load64(s+80) && n>=0 && n<=16384);
ensures !result || (load64(s+64)==0 && load64(s+72)==n);
ensures result || (load64(s+64)==old(load64(s+64)) && load64(s+72)==old(load64(s+72)));
fn nts12_prove_publish(s,type,n) {return nt12_publish(s,type,n);}

requires s>0 && s<=0x7fffffffffffffff-21506;
requires writable_bytes(s,21506);
reads bytes(s,256),bytes(s+21504,2);
modifies bytes(s+80,8),bytes(s+192,64);
ensures result==(load64(s)==8 && !load64(s+56) && !old(load64(s+80))
    && n==2 && load8(s+21504)==1 && !load8(s+21505));
ensures !result || (load64(s+80)==1 && (forall i in 0..64: !load8(s+192+i)));
ensures result || load64(s+80)==old(load64(s+80));
fn nts12_prove_close(s,n) {return nt12_accept_close(s,nt12_clear(s),n);}
