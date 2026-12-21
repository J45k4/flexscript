import "../../../libs/render/rdna_film/common.flex";
fn mirror_globe(a,b,depth,co,si,frame,w,h) {
    let x=(a*co-depth*si)/65536;
    let z=(a*si+depth*co)/65536;
    let u=(x+108134)*65536/205783;
    let nx= -69464*u*u/65536*(196608-4*u)/4294967296;
    let ny=b;
    let nz=z;
    let n=film_sqrt(nx*nx+ny*ny+nz*nz)+1;
    let side=(nx*co+nz*si)/n;let up=ny*65536/n;let front=(nz*co-nx*si)/n;
    let rx=side*front/32768;let ry=up*front/32768;let rz=front*front/32768-65536;
    let limb=ry+13762+rx*17/100+rz/4;
    let light=1770000/(140+film_abs(limb));
    if limb<0 {
        let q=(rx+rz/2)/240;
        let grain=film_hash(q/4+(ry/260)*707);
        light=light+(3500+grain)*1200/(21000-limb);
        light=light*(80000+rz)/152000;
    }
    let blue=0;if ry>0 {blue=ry*ry/5940000;}
    let color=film_pack(light+7+blue/2,light*59/100+13+blue*3/4,light*31/100+27+blue);
    let tx=w/2+rx*w/139000;let ty=h/2-ry*h/97000;
    if rz>0 && tx>=0 && tx<w && ty>=0 && ty<h {
        let weight=rz/9;if weight>4096 {weight=4096;}
        let edge=(48500-film_abs(ry))/3;if weight>edge {weight=edge;}
        if weight>0 {
            let reflected=load64(frame+(ty*w+tx)*8);
            color=film_sum(film_scale(color,4096-weight*9/10),film_scale(reflected,weight*3/2));
        }
    }
    let dx=rx+40790;let dy=ry-38800;let dz=rz-33556;
    let glint=(dx*dx+dy*dy+dz*dz)>>17;
    if glint<0 {glint=0;}
    let shine=2640000/(32+glint)+film_abs(ry)*40/(500+film_abs(front));
    if front<12000 && up>0 {shine=shine+(12000-film_abs(front))*up/131072;}
    return film_sum(color,film_pack(shine,shine*82/100,shine*57/100));
}
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);let p=gpu_launch_word(3);
    let x=((index%w)*2+1-w)*load64(p)/(2*h);let y=(h-(index/w)*2-1)*load64(p)/(2*h);
    let a=(x*load64(p+8)-y*load64(p+16))/65536-load64(p+40);
    let b=(x*load64(p+16)+y*load64(p+8))/65536;
    let co=load64(p+24);let si=load64(p+32);
    let hit=load64(input+index*8);
    let c=load64(output+index*8);
    if hit {c=mirror_globe(a,b,262144-(hit&4294967295),co,si,gpu_launch_word(4),w,h);}
    let wake=load64(p+48);
    if wake>0 {
        let dx=a+112066*co/65536;
        let s=dx*65536/(7864+film_abs(si));
        if film_abs(s)<60000 && film_abs(b)<60000 {
            let ring=film_abs(film_sqrt(s*s+b*b)-2600-wake*5);
            let j=wake*860/(200+ring*ring/220)+wake*450/(620+ring*ring/6200);
            c=film_sum(c,film_pack(j*3/5,j/2,j));
        }
    }
    let flash=load64(p+56);
    if flash>0 {
        let f=flash+flash*13000/(400+film_abs(b));
        c=film_sum(c,film_pack(f,f,f*13/10));
    }
    store64(output+index*8,c);return 0;
}
fn main(){return 78;}
