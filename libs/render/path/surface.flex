import "../materials/shade.flex";
import "barycentric.flex";
fn pt_barycentric(o,p,idx) {
    let scale=load64(o+136);
    return pt_weights(load64(o+32)+idx*64,pt_div16(pt_local(o,p,0),scale),
        pt_div16(pt_local(o,p,8),scale),pt_div16(pt_local(o,p,16),scale));
}
fn pt_mesh_frame(o,p) {
    let idx=(load64(p+72)>>48)&65535;
    let attr=load64(o+232)+idx*128;
    let bary=pt_barycentric(o,p,idx);let u=bary&4294967295;let v=bary>>32;
    let x=pt_interp(attr,u,v);let y=pt_interp(attr+8,u,v);let z=pt_interp(attr+16,u,v);
    pt_normalize(p+80,pt_axis(o+64,x,y,z),pt_axis(o+72,x,y,z),pt_axis(o+80,x,y,z));
    store64(p+128,pt_uv(attr+72,u,v));store64(p+136,pt_uv(attr+80,u,v));
    store64(p+104,bary);
    if load64(o+8) {return load64(o+8);}return (load64(attr+120)&65535)+load64(o+248);
}
fn pt_solid_frame(o,p) {
    let x=pt_local(o,p,0);let y=pt_local(o,p,8);let z=pt_local(o,p,16);
    let a=film_abs(film_abs(x)-load64(o+136));
    let b=film_abs(film_abs(y)-load64(o+144));
    let c=film_abs(film_abs(z)-load64(o+152));
    store64(p+128,x);store64(p+136,y);
    if load64(o)==2 {
        if a<b && a<c {store64(p+128,z);y=0;z=0;}
        else if b<c {store64(p+136,z);x=0;z=0;}
        else {x=0;y=0;}
    }else if load64(o)==4 {
        if b<film_abs(pt_len(x,0,z)-load64(o+136)) {x=0;z=0;}
        else {y=0;}
    }
    pt_normalize(p+80,pt_axis(o+64,x,y,z),pt_axis(o+72,x,y,z),pt_axis(o+80,x,y,z));
    return load64(o+8);
}
// Local material coordinates remain attached when an object moves.
fn pt_pattern(m,p,o) {
    let u=pt_mul(load64(p+128),load64(m+56));
    let v=pt_mul(load64(p+136),load64(m+56));
    let base=mt_texture(m,u,v);
    let kind=load64(m+48);
    if kind==5 {
        let fleck=film_hash((u>>12)+(v>>12)*1571);
        let vein=film_hash((u>>15)+(v>>15)*31);
        return film_scale(base,1570+(vein>>1)+(fleck>>2));
    }
    if kind==4 {
        // Staggered service bays, recessed seams, access ports and racing stripe.
        let row=(v*2)>>16;let tx=u+film_hash(row)*37;
        let a=tx&65535;let b=(v*2)&65535;let key=film_hash((tx>>16)+row*101);
        let shade=3500+key/6;
        if key<480 {shade=2900;}
        if a<1400 || b<1720 {shade=shade/5;}
        else if b<2300 || a<2050 {shade=4700;}
        if key>3400 && a>36000 && a<60200 && b>11000 && b<54000 {
            shade=2300;
            if ((b*9)&65535)<24000 {shade=460;}
        }
        let strip=film_abs(v);
        if (strip>481000 && strip<554000) || (strip>576000 && strip<594000) {
            base=0x008003400da0;
        }
        return film_scale(base,shade);
    }
    if kind==1 {
        if ((u>>16)^(v>>16))&1 {return film_scale(base,500);}
    }
    if kind==2 || kind==3 {
        // Stepped panel lines and inset emissive apertures.
        let id=film_hash((u>>16)+(v>>16)*311+(1+((o-load64(gpu_launch_word(2)+368))>>8))*23);
        let edge=pt_min(film_abs((u&65535)-32768),film_abs((v&65535)-32768));
        let scale=2300+id/2;
        if (u&65535)<2600 || (v&65535)<2200 {scale=scale/8;}
        if (u&65535)<700 || (v&65535)<650 {scale=3800;}
        if id<350 {scale=scale/4;}
        if kind==3 && id>2100 && (u&65535)>7000 && (u&65535)<57000 && (v&65535)>11000 && (v&65535)<17200 {
            store64(p+56,film_sum(load64(p+56),pt_product(load64(p+48),pt_spectrum(p,0x09501ca03fe0))));
            scale=700;
        }
        if edge<180 && id<520 {scale=120;}
        return film_scale(base,scale);
    }
    return base;
}
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=input+index*160;
    if !load64(p+48) || !load64(p+64) {return 0;}
    let o=load64(p+64);let depth=load64(p+72)&4294967295;
    let j=0;
    while j<24 {
        store64(p+j,load64(p+j)+pt_mul(load64(p+24+j),depth));j=j+8;
    }
    let id=0;
    if load64(o)==3 {id=pt_mesh_frame(o,p);}
    else {id=pt_solid_frame(o,p);}
    let m=load64(gpu_launch_word(2)+360)+id*96;
    let parameters=load64(m+8)|(load64(m+16)<<13)|(4096<<26);
    let rgb=0;let emitted=0;let unlit=0;let transmission=load64(m+32);
    if load64(m+72)<0 {
        let lane=gpu_thread_x()*8;let attr=0;let bary=0;
        if load64(o)==3 {
            attr=load64(o+232)+((load64(p+72)>>48)&65535)*128;
            bary=load64(p+104);
        }
        gpu_shared_store64(lane,load64(p+80));gpu_shared_store64(lane+512,load64(p+88));
        gpu_shared_store64(lane+1024,load64(p+96));gpu_shared_store64(lane+1536,load64(p+128));
        gpu_shared_store64(lane+2048,load64(p+136));
        rgb=mt_material(m,o,attr,bary);
        pt_store(p+80,gpu_shared_load64(lane),gpu_shared_load64(lane+512),gpu_shared_load64(lane+1024));
        parameters=gpu_shared_load64(lane+2560);let channels=gpu_shared_load64(lane+3072);
        emitted=channels&0xffffffffffff;transmission=(channels>>48)&65535;
        unlit=load64(m+80)&4;
        if unlit {emitted=rgb;}
    }else {
        rgb=pt_pattern(m,p,o);emitted=film_scale(rgb,load64(m+24));
    }
    store64(p+152,(load64(p+152)&0xffffff)|(parameters<<24));
    store64(p+128,rgb|(transmission<<48));
    let base=pt_spectrum(p,rgb);
    let d=pt_dot(p+80,load64(p+24),load64(p+32),load64(p+40));
    if d>0 {pt_store(p+80,-load64(p+80),-load64(p+88),-load64(p+96));}
    store64(p+104,m);store64(p+112,base);store64(p+120,d);
    if gpu_launch_word(7)&128 {
        // In the retained material model emission is scaled textured
        // albedo and displaces the reflected fraction up to unity.
        emitted=film_scale(base,load64(m+24));
    }
    if emitted {store64(p+56,film_sum(load64(p+56),pt_product(load64(p+48),pt_spectrum(p,emitted))));}
    if (gpu_launch_word(7)&128) && load64(m+24) {
        store64(p+48,film_scale(load64(p+48),pt_max(0,4096-load64(m+24))));
    }
    if unlit {store64(p+48,0);}
    return 0;
}
fn main(){return 78;}
