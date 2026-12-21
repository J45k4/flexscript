import "../../../libs/render/rdna_film/common.flex";
// Oriented, clipped hull plates with a hot torn edge and a cooling face.
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let x=index%w;let y=index/w;
    let tile=gpu_launch_word(5)+520*((y>>5)*((w+31)>>5)+(x>>5));
    let best=load64(gpu_launch_word(4)+index*8);
    let color=load64(input+index*8);let i=0;
    while i<load64(tile) {
        let p=gpu_launch_word(3)+64*load64(tile+8+i*8);
        let depth=load64(p+48);
        let dx=x*256+128-load64(p);let dy=y*256+128-load64(p+8);let r=load64(p+16);
        if depth<best && film_abs(dx)<r && film_abs(dy)<r {
            let c=load64(p+24);let s=load64(p+32);let tilt=load64(p+40);
            let u=(dx*c+dy*s)/(r*256);let v=(dy*c-dx*s)/(r*256);
            let data=load64(p+56);let seed=data&4095;let age=data>>12;
            let width=14+film_abs(tilt)*(42+(seed&95))/65536;
            width=width-((u*((seed&63)-32))>>8);
            let edge=width-film_abs(v)-((film_hash((u>>4)+seed)&31)>>1);
            if edge>0 && film_abs(u)+film_abs(v)/2<223 && u+v<148+(seed&63) {
                let light=12+film_abs(tilt)/72;
                if tilt<0 {light=light/9;}
                if film_abs(tilt-54320)<1800 {light=12500;}
                if (u&63)<6 || edge<9 || (v&63)<5 {light=light/4;}
                if (u&63)<12 && (v&63)<12 {light=light*3;}
                let heat=(180+seed)*100000/(100000+age*age);
                if edge<19 || film_abs(u)>174 || r<430 {heat=heat*6;}
                color=film_pack(light+heat,light*4/5+heat/3,light*3/5+heat/12);
                best=depth;
            }
        }
        i=i+1;
    }
    store64(output+index*8,color);return 0;
}
fn main(){return 78;}
