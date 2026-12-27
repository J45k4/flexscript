// FIPS 202 sections 3.2.1 to 3.2.5. Compute the reference state in
// destination coordinates. For B[x,y] the source column is (x+3*y)%5,
// the source row is x, and offsets follow the triangular-number walk.
// Each input lane is arbitrary. Keep specification temporaries out of
// the executable path and verify all 25 output lanes after one round.
import "../sha3.flex";

requires n>=1 && n<=63;
spec fn keccak_left(v,n) {
    return (v<<n)^((v>>(64-n))&((1<<n)-1));
}

requires writable_bytes(s,200);
modifies bytes(s,200);
reads bytes(s,200);
fn proof_sha3_round(s,rc) {
    ghost let c0=load64(s+0)^load64(s+40)^load64(s+80)^load64(s+120)^load64(s+160);
    ghost let c1=load64(s+8)^load64(s+48)^load64(s+88)^load64(s+128)^load64(s+168);
    ghost let c2=load64(s+16)^load64(s+56)^load64(s+96)^load64(s+136)^load64(s+176);
    ghost let c3=load64(s+24)^load64(s+64)^load64(s+104)^load64(s+144)^load64(s+184);
    ghost let c4=load64(s+32)^load64(s+72)^load64(s+112)^load64(s+152)^load64(s+192);
    ghost let d0=c4^keccak_left(c1,1);
    ghost let d1=c0^keccak_left(c2,1);
    ghost let d2=c1^keccak_left(c3,1);
    ghost let d3=c2^keccak_left(c4,1);
    ghost let d4=c3^keccak_left(c0,1);
    ghost let b00=load64(s+0)^d0;
    ghost let b10=keccak_left(load64(s+48)^d1,44);
    ghost let b20=keccak_left(load64(s+96)^d2,43);
    ghost let b30=keccak_left(load64(s+144)^d3,21);
    ghost let b40=keccak_left(load64(s+192)^d4,14);
    ghost let b01=keccak_left(load64(s+24)^d3,28);
    ghost let b11=keccak_left(load64(s+72)^d4,20);
    ghost let b21=keccak_left(load64(s+80)^d0,3);
    ghost let b31=keccak_left(load64(s+128)^d1,45);
    ghost let b41=keccak_left(load64(s+176)^d2,61);
    ghost let b02=keccak_left(load64(s+8)^d1,1);
    ghost let b12=keccak_left(load64(s+56)^d2,6);
    ghost let b22=keccak_left(load64(s+104)^d3,25);
    ghost let b32=keccak_left(load64(s+152)^d4,8);
    ghost let b42=keccak_left(load64(s+160)^d0,18);
    ghost let b03=keccak_left(load64(s+32)^d4,27);
    ghost let b13=keccak_left(load64(s+40)^d0,36);
    ghost let b23=keccak_left(load64(s+88)^d1,10);
    ghost let b33=keccak_left(load64(s+136)^d2,15);
    ghost let b43=keccak_left(load64(s+184)^d3,56);
    ghost let b04=keccak_left(load64(s+16)^d2,62);
    ghost let b14=keccak_left(load64(s+64)^d3,55);
    ghost let b24=keccak_left(load64(s+112)^d4,39);
    ghost let b34=keccak_left(load64(s+120)^d0,41);
    ghost let b44=keccak_left(load64(s+168)^d1,2);
    cr_sha3_round(s,rc);
    assert load64(s+0)==(b00^(b20&(~b10))^rc);
    assert load64(s+8)==(b10^(b30&(~b20)));
    assert load64(s+16)==(b20^(b40&(~b30)));
    assert load64(s+24)==(b30^(b00&(~b40)));
    assert load64(s+32)==(b40^(b10&(~b00)));
    assert load64(s+40)==(b01^(b21&(~b11)));
    assert load64(s+48)==(b11^(b31&(~b21)));
    assert load64(s+56)==(b21^(b41&(~b31)));
    assert load64(s+64)==(b31^(b01&(~b41)));
    assert load64(s+72)==(b41^(b11&(~b01)));
    assert load64(s+80)==(b02^(b22&(~b12)));
    assert load64(s+88)==(b12^(b32&(~b22)));
    assert load64(s+96)==(b22^(b42&(~b32)));
    assert load64(s+104)==(b32^(b02&(~b42)));
    assert load64(s+112)==(b42^(b12&(~b02)));
    assert load64(s+120)==(b03^(b23&(~b13)));
    assert load64(s+128)==(b13^(b33&(~b23)));
    assert load64(s+136)==(b23^(b43&(~b33)));
    assert load64(s+144)==(b33^(b03&(~b43)));
    assert load64(s+152)==(b43^(b13&(~b03)));
    assert load64(s+160)==(b04^(b24&(~b14)));
    assert load64(s+168)==(b14^(b34&(~b24)));
    assert load64(s+176)==(b24^(b44&(~b34)));
    assert load64(s+184)==(b34^(b04&(~b44)));
    assert load64(s+192)==(b44^(b14&(~b04)));
    return 0;
}
