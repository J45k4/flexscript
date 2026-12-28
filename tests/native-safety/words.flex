// Appended to a six-argument load or store leaf by test-proof-native-memory.
// Check both neighboring bytes and return 256 pairs of result and memory.
fn main() {
    let callback=native_callback(subject);
    let output=alloc(4096);
    let p=alloc(10);
    if p<=0 || output<=0 {return 1;}
    let i=0;
    while i<256 {
        let word=(i*0x0101010101010101)^0x8070605040302010;
        let value=(i*6364136223846793005)+1442695040888963407;
        store8(p,i);store64(p+1,word);store8(p+9,255-i);
        let result=ffi_call(callback,p+1,value,word,i,255-i,~value);
        if load8(p)!=i || load8(p+9)!=255-i {return 2;}
        store64(output+i*16,result);
        store64(output+i*16+8,load64(p+1));
        i=i+1;
    }
    return syscall(1,1,output,4096,0,0,0)!=4096;
}
