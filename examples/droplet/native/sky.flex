import "../../../libs/render/rdna_film/common.flex";
fn dune_noise(x,y) {
    let u=x&4095;let v=y&4095;
    let base=((x-u)/4096)+((y-v)/4096)*733;
    u=(u*u*(12288-2*u))>>24;v=(v*v*(12288-2*v))>>24;
    let a=film_hash(base)*(4096-u)+film_hash(base+1)*u;
    let b=film_hash(base+733)*(4096-u)+film_hash(base+734)*u;
    return (a*(4096-v)+b*v)>>24;
}
fn dune_layers(x,y) {
    let w=2048;let sum=0;
    while w>=64 {
        sum=sum+((dune_noise(x,y)*w)>>12);
        let tmp=(x*7-y*4)/4;
        y=(x*4+y*7)/4+8192;x=tmp+15117;w=w>>1;
    }
    return sum;
}
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);let t=gpu_launch_word(2);
    let p=gpu_launch_word(3);
    let x=((index%w)*2+1-w)*32768/h+load64(p);
    let y=(h-(index/w)*2-1)*32768/h;
    let a=(x*load64(p+8)-y*load64(p+16))/65536;
    let b=(x*load64(p+16)+y*load64(p+8))/65536-load64(p+24);
    let limb=a*a/373556+b;
    let sx=load64(p+32)-x;let sy=load64(p+40)-y;
    let d2=(sx*sx+sy*sy)>>16;
    let facing=268435456/(65536+d2);
    let glow=1800000/(180+d2)+256000/(32+film_abs(sy)+film_abs(sx)/12);
    if d2<13 {glow=65535;}
    let c=2;
    if limb<0 {
        let z=film_sqrt(-limb*65536);
        let warp=dune_layers(a/5,z);
        let eddy=dune_layers(a*3/5+warp*3,z*4+warp*3);
        let storm=dune_layers(a*3/2+eddy*4,z*10+eddy*3+warp*3);
        let density=(warp*3+storm*2)/5;
        let cloud=650+((density*density*density*3)>>24)+eddy/5;
        c=9+storm/54+cloud*(52+facing*7700/(11000-limb*2))/4096;
    }else if film_hash(x*17+y*239)==103 {c=176;}
    let rim=film_abs(limb);
    let air=facing*(210000/(128+rim)+1100000/(1024+rim)+480000/(5000+rim))/1024;
    let light=c+air+glow;
    store64(output+index*8,film_pack(light,2+(c*49+air*68+glow*75)/100,4+(c*21+air*37+glow*43)/100));
    return 0;
}
fn main(){return 78;}
