// Directly check the pure data conversions used by the AArch64 gateway.
// The Linux implementation and syscall effects are outside these contracts.
import "../../libs/ssh/linux-arm64.flex";

ensures (result&0x4000)==((x&0x10000)>>2);
ensures (result&0x8000)==((x&0x20000)>>2);
ensures (result&0x10000)==((x&0x4000)<<2);
ensures (result&0x20000)==((x&0x8000)<<2);
ensures ((result^x)&~0x3c000)==0;
fn sa64_prove_flags(x) {return sa64_flags(x);}

ensures result==x;
fn sa64_prove_flags_roundtrip(x) {return sa64_flags(sa64_flags(x));}

// All starting addresses and contents are symbolic. Extract adjacent
// 32-bit fields from the same words the kernel filled, including padding.
requires writable_bytes(p,144);
reads bytes(p,144);
modifies bytes(p+16,32), bytes(p+56,8), bytes(p+120,24);
ensures result==0;
ensures load64(p)==old(load64(p)) && load64(p+8)==old(load64(p+8));
ensures load64(p+48)==old(load64(p+48));
ensures forall k in 8..15: load64(p+8*k)==old(load64(p+8*k));
ensures load64(p+16)==((old(load64(p+16))>>32)&0xffffffff);
ensures (load64(p+24)&0xffffffff)==(old(load64(p+16))&0xffffffff);
ensures ((load64(p+24)>>32)&0xffffffff)==(old(load64(p+24))&0xffffffff);
ensures load64(p+32)==((old(load64(p+24))>>32)&0xffffffff);
ensures load64(p+40)==old(load64(p+32));
ensures load64(p+56)==((old(load64(p+56))<<32)>>32);
ensures load64(p+120)==0 && load64(p+128)==0 && load64(p+136)==0;
fn sa64_prove_stat(p) {return sa64_stat(p);}

requires writable_bytes(p,16);
reads bytes(p,16);
modifies bytes(p,16);
ensures result==(ms>=0 && ms<=2147483647);
ensures result || (load64(p)==old(load64(p)) && load64(p+8)==old(load64(p+8)));
ensures !result || (load64(p)==ms/1000 && load64(p+8)==(ms%1000)*1000000);
fn sa64_prove_timeout(p,ms) {return sa64_timespec(p,ms);}

// Check the syscall identities on the transport path under the checked ABI.
ensures result;
fn sa64_prove_checked() {
    return sa64_nr(0)==63 && sa64_nr(1)==64 && sa64_nr(3)==57
        && sa64_nr(7)==73 && sa64_nr(11)==215 && sa64_nr(44)==206
        && sa64_nr(45)==207 && sa64_nr(48)==210 && sa64_nr(60)==93
        && sa64_nr(72)==25 && sa64_nr(228)==113 && sa64_nr(318)==278;
}

ensures result;
fn sa64_prove_network() {
    return sa64_nr(41)==198 && sa64_nr(42)==203 && sa64_nr(43)==202
        && sa64_nr(46)==211 && sa64_nr(47)==212 && sa64_nr(49)==200
        && sa64_nr(50)==201 && sa64_nr(51)==204 && sa64_nr(52)==205
        && sa64_nr(53)==199 && sa64_nr(54)==208 && sa64_nr(55)==209
        && sa64_nr(288)==242;
}

ensures result;
fn sa64_prove_files() {
    return sa64_nr(2)==56 && sa64_nr(4)==79 && sa64_nr(5)==80 && sa64_nr(6)==79
        && sa64_nr(8)==62 && sa64_nr(17)==67 && sa64_nr(18)==68 && sa64_nr(33)==24
        && sa64_nr(73)==32 && sa64_nr(74)==82 && sa64_nr(77)==46 && sa64_nr(91)==52
        && sa64_nr(217)==61 && sa64_nr(257)==56 && sa64_nr(258)==34 && sa64_nr(262)==79
        && sa64_nr(263)==35 && sa64_nr(265)==37 && sa64_nr(266)==36 && sa64_nr(267)==78
        && sa64_nr(280)==88 && sa64_nr(292)==24 && sa64_nr(293)==59 && sa64_nr(316)==276
        && sa64_nr(319)==279 && sa64_nr(332)==291 && sa64_nr(436)==436 && sa64_nr(437)==437;
}

ensures result;
fn sa64_prove_process() {
    return sa64_nr(10)==226 && sa64_nr(13)==134 && sa64_nr(14)==135 && sa64_nr(16)==29
        && sa64_nr(35)==101 && sa64_nr(39)==172 && sa64_nr(56)==220 && sa64_nr(57)==220
        && sa64_nr(59)==221 && sa64_nr(61)==260 && sa64_nr(62)==129 && sa64_nr(63)==160
        && sa64_nr(102)==174 && sa64_nr(104)==176 && sa64_nr(107)==175 && sa64_nr(108)==177
        && sa64_nr(110)==173 && sa64_nr(111)==155 && sa64_nr(112)==157
        && sa64_nr(135)==92 && sa64_nr(138)==44 && sa64_nr(157)==167
        && sa64_nr(231)==94 && sa64_nr(289)==74 && sa64_nr(302)==261 && sa64_nr(322)==281;
}

// In particular no high-word alias of a supported number is accepted.
requires n<0 || n>437;
ensures result== -1;
fn sa64_prove_outside(n) {return sa64_nr(n);}
