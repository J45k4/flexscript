import "../../../lib/gpu.flex";
// World units are 10,000 ticks. Luminance and interpolation weights use Q12.
fn ca(x){if x<0{return -x;}return x;}
fn cap(x,m){if x<0{return 0;}if x>m{return m;}return x;}
fn cm(x,y){return (x*y)>>12;}
fn mixq(x,y,w){return x+cm(y-x,w);}
fn smoothq(x){let a=cap(x,4096);return cm(cm(a,a),12288-2*a);}
fn tri(x){return ca((x&4095)-2048);}
fn hash(x,y){
 let a=(x*193939+y*119993+12379)&4294967295;
 a=((a^(a>>15))*2246822519)&4294967295;
 return (a^(a>>16))&4095;
}
fn mist(x,y){
 let u=smoothq(x&4095);let v=smoothq(y&4095);
 let i=x>>12;let j=y>>12;
 return mixq(mixq(hash(i,j),hash(i+1,j),u),mixq(hash(i,j+1),hash(i+1,j+1),u),v);
}
fn smoke(x,y){
 let s=0;let w=2048;let i=0;
 while i<5 {
  s=s+cm(w,mist(x,y));
  let a=(x*7+y*5)>>2;
  y=(y*7-x*5)>>2;x=a+3651;w=w>>1;i=i+1;
 }
 return s;
}
// Bias conversion keeps the integer mantissa exact for the SFU inputs.
fn floating(x){return gpu_f32_sub(0x4b000000+x,0x4b000000);}
fn integerq(x){return gpu_f32_add(x,0x4b000000)-0x4b000000;}
fn rootq(x){
 if x<=0{return 0;}
 let f=floating(x>>6);
 return integerq(gpu_f32_mul(gpu_f32_mul(f,gpu_f32_rsqrt_approx(f)),0x41000000));
}
fn line(x,k){
 let v=cap(ca(x)*k,65536);
 return integerq(gpu_f32_mul(gpu_f32_exp2_approx(gpu_f32_mul(floating(v),0xb9800000)),0x45800000));
}
// Accumulate RGB in three 21-bit lanes until the final HDR clamp.
fn rgb(r,g,b){return r+(g<<21)+(b<<42);}
fn warm(v){return rgb(v,(v*9)>>4,(v*4)>>4);}
fn steel(v){return rgb((v*10)>>4,(v*13)>>4,v);}
fn outputq(c){
 return cap(c&2097151,65535)|(cap((c>>21)&2097151,65535)<<16)|(cap((c>>42)&2097151,65535)<<32);
}
