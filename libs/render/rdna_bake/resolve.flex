import "../../../lib/gpu.flex";
// Map a Cartesian cell to its flight-order tile. Filter in linear light,
// wrap in longitude and reflect across each pole with a half-turn.
fn kernel(index,input,output,count) {
    let cell=index>>12;let x=index&63;let y=(index>>6)&63;
    let deck=cell/200;let row=(cell/20)%10;let col=cell%20;
    if deck&1 {row=9-row;}
    if row&1 {col=19-col;}
    let id=deck*200+row*20+col;
    let dst=(id>>6)*262144+(id&63)*64+y*4096+x;
    let ao=0;let bounce=0;let planet=0;
    let j= -2;
    while j<=2 {
        let v=y+j;let u=x;let wy=6;
        if j==1 || j== -1 {wy=4;}
        if j==2 || j== -2 {wy=1;}
        if v<0 {v= -1-v;u=u+32;}
        if v>63 {v=127-v;u=u+32;}
        let i= -2;
        while i<=2 {
            let w=wy*6;
            if i==1 || i== -1 {w=wy*4;}
            if i==2 || i== -2 {w=wy;}
            let light=load64(input+8*(cell*4096+v*64+((u+i)&63)));
            ao=ao+w*((light>>8)&255);
            planet=planet+w*((light>>16)&255);
            bounce=bounce+w*(light>>40);
            i=i+1;
        }
        j=j+1;
    }
    let r=((load64(input+8*index)&255)*255+32)>>6;
    let g=(ao*255+8192)>>14;let a=(planet*255+8192)>>14;
    let b=0;let bit=128;
    while bit>0 {
        let n=b+bit;
        if n*n*1048576<=bounce*65025 {b=n;}
        bit=bit>>1;
    }
    gpu_store_u32(output+dst*4,r|(g<<8)|(b<<16)|(a<<24));
    return 0;
}
fn main(){return 78;}
