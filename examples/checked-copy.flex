// The launcher opens the source on fd 3. This program only needs
// --native-allow read:3 --native-allow write:1 in checked mode.
fn copy_input(buffer) {
    while 1 {
        let n=syscall(0,3,buffer,4096,0,0,0);
        if n==0 {return 0;}
        if n<0 && n!= -4 {return 2;}
        let sent=0;
        while sent<n {
            let count=syscall(1,1,buffer+sent,n-sent,0,0,0);
            if count>0 {sent=sent+count;}
            else if count!= -4 {return 3;}
        }
    }
}
fn main() {
    let buffer=alloc(4096);
    if buffer<=0 {return 1;}
    let status=copy_input(buffer);
    if syscall(11,buffer,4096,0,0,0,0) {return 4;}
    return status;
}
