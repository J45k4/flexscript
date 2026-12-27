// These obligations check the actual indexing and validation helpers.
// The outer matrix loops and the overall cryptographic construction are
// exercised by known-answer tests and are outside these contracts.
import "../argon2id.flex";

// Check the complete acceptance predicate on arbitrary machine words,
// including the size of the largest possible allocation before rounding.
reads nothing;
modifies nothing;
ensures result==(lanes>=1 && lanes<=64 && m>=lanes*8 && m<=262144 && passes>=1 && passes<=16 && m*passes<=1048576 && n>=4 && n<=65536);
ensures !result || (m*1024+4608>=12800 && m*1024+4608<=268440064);
fn argon2_proof_costs(m,passes,lanes,n) {
    return cr_argon2_costs(m,passes,lanes,n);
}

// Given the independently validated output, valid input is either empty
// or a bounded non-null interval wholly before or after the output.
requires out>0 && len>=4 && len<=65536 && out<=0x7fffffffffffffff-len;
reads nothing;
modifies nothing;
ensures result==((n==0 && p>=0) || (p>0 && n>0 && n<=1048576 && p+n>p && (p+n<=out || out+len<=p)));
fn argon2_proof_input(p,n,out,len) {
    return cr_argon2_input(p,n,out,len);
}

// All allowed calls to H' produce a native digest of 4..64 bytes.
// For long tags, writing 32 bytes always leaves a valid next digest.
requires n>=4 && n<=65536;
ensures result>=4 && result<=64 && result<=n;
ensures n<=64 || (result==64 && n-32>=33 && n-32<n);
ensures n>64 || result==n;
fn argon2_proof_digest(n) {
    return cr_argon2_digest_size(n);
}

requires length>=8 && length<=262144;
requires col>=0 && col<length;
ensures result>=0 && result<length && result!=col;
ensures result+1==col || (col==0 && result+1==length);
fn argon2_proof_previous(col,length) {
    return cr_argon2_previous(col,length);
}

// At most three prior slices, each at most 65536 blocks. The first
// segment may reference only its own lane, beginning at position two.
requires prior>=0 && prior<=196608 && (prior==0 || prior>=2);
requires pos>=0 && pos<65536;
requires prior!=0 || (same && pos>=2);
reads nothing;
modifies nothing;
ensures result>=1 && result<=262142;
ensures same || result+(pos==0)==prior;
ensures !same || result+1==prior+pos;
fn argon2_proof_area(prior,pos,same) {
    return cr_argon2_area(prior,pos,same);
}

// Prove cyclic reduction within a lane. The fourth slice starts its
// reference area just beyond the last block and must also wrap correctly.
requires length>=8 && length<=262144;
requires start>=0 && start<=length;
requires relative>=0 && relative<length;
ensures result>=0 && result<length;
ensures result==start+relative || result+length==start+relative;
fn argon2_proof_column(start,length,relative) {
    return cr_argon2_column(start,length,relative);
}

// J1 is the low unsigned 32-bit half, even when either sign bit is set.
requires area>=1 && area<=262144;
ensures result==area-1-((area*((((random&0xffffffff)*(random&0xffffffff))>>32)&0xffffffff))>>32);
fn argon2_proof_relative(random,area) {
    return cr_argon2_relative(random,area);
}
