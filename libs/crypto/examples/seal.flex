// One message with a fresh, one-use key. A receiver must also know
// the key and receive the nonce, associated data, ciphertext and tag.
import "crypto";

fn main() {
    let buf=alloc(80);
    if buf<=0 {return 1;}
    let key=buf;
    let nonce=buf+32;
    let ciphertext=buf+44;
    let tag=buf+49;
    let plain=buf+65;
    let ok=crypto_random(key,32) && crypto_random(nonce,12)
        && crypto_chacha20poly1305_seal(key,nonce,"v1",2,"hello",5,ciphertext,tag)
        && crypto_chacha20poly1305_open(key,nonce,"v1",2,ciphertext,5,tag,plain)
        && crypto_equal(plain,"hello",5);
    // Always clean up, including on an entropy or authentication failure.
    crypto_wipe(buf,80);
    return !ok;
}
