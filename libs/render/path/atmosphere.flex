import "math.flex";
// Infinite-distance celestial sphere. Use a normalized direction throughout
// so secondary paths see the same terminator, limb and cloud field.
fn pt_ease(x) {return ((x*x>>12)*(12288-2*x))>>12;}
fn pt_lerp(a,b,k) {return a+((b-a)*k>>12);}
fn pt_noise(x,y) {
    let a=(x>>12)+(y>>12)*3889;let u=pt_ease(x&4095);let v=pt_ease(y&4095);
    return pt_lerp(pt_lerp(film_hash(a),film_hash(a+1),u),pt_lerp(film_hash(a+3889),film_hash(a+3890),u),v);
}
fn pt_fbm(x,y) {
    let sum=0;let weight=2048;let i=0;
    while i<6 {
        sum=sum+((pt_noise(x,y)*weight)>>12);
        let b=(x*7-y*4)>>2;
        y=((x*4+y*7)>>2)+178973;x=b-38107;weight=weight*9>>4;i=i+1;
    }
    return sum;
}
fn pt_exp(x) {
    return pt_round(gpu_f32_mul(0x45800000,gpu_f32_exp2_approx(gpu_f32_mul(pt_float(-x),0x39800000))));
}
fn pt_stars(x,y,z) {
    let u=x+((y*z)>>17);let v=y-((x*z)>>17);
    let star=0;let i=0;
    while i<3 {
        let q=(u>>9)+((v>>9)*3187)+(z>>15)*93833+i*7919;
        let s=pt_hash(q);
        if (s&4095)<42 {
            let a=(u&511)-100-((s>>12)&255);let b=(v&511)-100-((s>>20)&255);
            let power=90+((s>>26)*(s>>26)>>1);
            star=star+(pt_exp((a*a+b*b)*5)*power>>12);
        }
        u=u*2+10287;v=v*2-15703;i=i+1;
    }
    return star;
}
fn pt_galaxy(x,y,z) {
    let u=x+y/2;let v=y-x/2+z/4;
    let dust=pt_fbm(u,v*3);
    let density=pt_exp(film_abs(v+dust-2100)/2);
    let veil=(density*dust*dust)>>28;
    let stars=pt_stars(x,y,z);
    return film_pack(2+veil/2+stars,4+veil*3/4+stars,9+veil+stars*11/10);
}
fn pt_clouds(nx,ny,nz,light,limb) {
    let u=nx+ny/4-nz/3;let v=ny-nx/4+nz/8;
    let a=pt_fbm(u*2,v*3);
    let b=pt_fbm(u*4+a*7,v*7+a*10);
    let d=pt_fbm(u*16+b*10,v*31+b*12+a*6);
    let bands=pt_noise(u/6+a,v*8+a*8+b*2);
    let storm=pt_clamp(((d*2+b+bands)>>2)-650,0,3500);
    let haze=pt_clamp(4096-(limb>>3),0,4096);
    let bright=pt_max(0,light+1200);
    let f=pt_clamp((bright*3)>>5,0,4096);
    let lit=(((storm*storm*storm)>>20)+bands/4+80)*(f+280)>>12;
    let cloud=pt_clamp((storm-1270)*3,0,4096);
    let deep=film_pack(7+(lit>>3),16+lit*4/14,30+lit*11/22);
    let white=film_pack(14+lit*5/4,24+lit*7/8,39+lit*3/5);
    let sea=pt_mix(deep,white,cloud);
    if light<8400 {
        let urban=pt_cities(nx+nz/2,ny+nx/6,cloud);
        let night=pt_clamp((8400-light)/3,0,4096);
        let nightcolor=film_pack(4+lit/12,11+lit/6,24+lit/3);
        let fade=pt_clamp(3200-(light>>1),0,3500);
        sea=pt_mix(sea,nightcolor,fade);
        sea=film_sum(sea,film_scale(urban,night));
        sea=film_sum(sea,film_scale(pt_aurora(nx+nz/2,ny+nx/6),night));
    }
    let amber=pt_max(0,4096-((light+3000)>>2));
    let dusk=((pt_clamp(((light+4100)*3)>>5,0,4096)*amber)>>12)*2;
    let blue=pt_exp(film_abs(light+4600)*2);
    return film_sum(sea,film_pack(dusk+haze/25+blue/95,dusk*5/8+haze/13+blue/43,dusk*2/5+haze/8+blue/24));
}
fn pt_planet(w,x,y,z) {
    let sun=pt_dot(w+440,x,y,z);let facing=pt_dot(w+408,x,y,z);
    let radius=load64(w+432);
    let sin2=pt_max(0,4294967296-facing*facing);
    let height=(sin2-radius*radius)>>16;
    let surface=0;let limb=0;let light=0;
    if facing>0 && height<0 {
        limb=pt_sqrt(radius*radius-sin2);
        let t=facing-limb;
        let nx=pt_div16(pt_mul(t,x)-load64(w+408),radius);
        let ny=pt_div16(pt_mul(t,y)-load64(w+416),radius);
        let nz=pt_div16(pt_mul(t,z)-load64(w+424),radius);
        light=pt_dot(w+440,nx,ny,nz);
        surface=pt_clouds(nx,ny,nz,light,limb);
    }else {
        surface=pt_moon(x,y,z,pt_galaxy(x,y,z));
        let separation=pt_max(0,65536-sun);
        let glare=pt_ratio(390000,50+separation)+pt_ratio(140000,890+separation);
        surface=film_sum(surface,film_pack(glare,glare*3/5,glare/4));
    }
    if facing>0 && height<7500 && height> -18000 {
        let side=pt_dot(w+440,load64(w+408),load64(w+416),load64(w+424));
        let phase=pt_clamp((pt_mul(facing,sun)-side+8200)>>2,0,4096);
        let air=film_abs(height);if height>0 {air=air*3;}
        let rim=pt_exp(air*12)*3+pt_exp(air*2)/3;
        let fire=rim*phase>>12;
        surface=film_sum(surface,film_pack(fire+rim/15,fire*9/10+rim/4,fire*3/4+rim/2));
    }
    return surface;
}

// An airless, cratered companion. Work in a direction chart centred
// on a second sphere. Its surface has its own terminator and fine regolith.
fn pt_moon(x,y,z,sky) {
    let a=x-57021;let b=y-16436;let c=z-27879;
    let r2=a*a+b*b+c*c;
    if r2>183000000 {return sky;}
    let r=pt_sqrt(r2);let limb=pt_exp(film_abs(r-8470)*11);
    if r>=8470 {return film_sum(sky,film_pack(limb/200,limb/100,limb/55));}
    let depth=pt_sqrt(8470*8470-r2);
    // Warp the chart over the front hemisphere. Dark low-lying plains
    // interrupt the uplands and lit crater rims near the terminator.
    let u=(a-c)*3-depth*2;let v=b*4+depth;
    let plain=pt_fbm(u,v);let dust=pt_fbm(u*5+plain,v*4+plain);
    let detail=pt_noise(u*16,v*16);
    let maria=pt_clamp((pt_fbm((u+plain)/3,(v+dust)/3)-2020)*9,0,4096);
    let rock=pt_clamp(610+(plain*plain>>13)+(dust>>2)+detail/6,290,3000);
    rock=rock*(4096-(maria*5>>3))>>12;
    let k=0;
    while k<3 {
        let seed=(u>>13)+(v>>13)*5153;
        let h=pt_hash(seed);
        let dx=(u&8191)-3140-(h&2047);let dy=(v&8191)-3140-((h>>11)&2047);
        let cr=pt_sqrt(dx*dx+dy*dy);
        let size=790+((h>>21)&2047);
        if cr<size {
            rock=rock+pt_ratio((dx+dy)*590,size)-293;
            if cr<size/5 {rock=rock+132;}
        }
        if film_abs(cr-size)<206 {rock=rock+388;}
        u=u*3+11945;v=v*3-1827;k=k+1;
    }
    let light=pt_clamp((depth*4-b*3-a*4+c*3-16310)>>3,73,4096);
    let v0=pt_max(0,rock*light>>12);
    return film_pack(v0*5/11+limb/100,v0*7/11+limb/62,v0*8/11+limb/38);
}
// Settlements follow the coast. Three scales of connected infrastructure
// and small luminous cores read through gaps in the cloud deck at dusk.
fn pt_cities(u,v,cloud) {
    let land=pt_fbm(u*2+18713,v*2-28765)-2360;
    let small=pt_noise(u*7,v*7);
    let shape=pt_max(0,3400-film_abs(land+(small>>3)-250)*5);
    let lines=pt_noise(u*3+40001,v*3+13374);
    let coast=pt_max(0,4096-film_abs(lines-1900)*4);
    let industrial=pt_max(0,pt_fbm(u*8,v*8)-1900);
    let latent=pt_max(0,shape+industrial*2+coast-6040);
    let x=u+(v>>2);let y=v-(u>>2);
    let dot=film_hash((x>>5)+((y>>5)*9931));
    let road=pt_max(0,370-film_abs(pt_noise(x*38,y*38)-2260));
    let blocks=pt_max(0,dot-3320);
    let flux=(blocks*blocks>>7)+(road*road>>8)+dot/65;
    let lights=(((flux*latent)>>12)*latent)>>12;
    let mask=pt_max(180,4200-cloud);
    let warm=((lights+latent/18)*mask)>>12;
    return film_pack(warm*3,warm*5/4,warm*2/5);
}
fn pt_aurora(u,v) {
    let edge=pt_noise(u,114090)-2048;let curl=pt_noise(u*3,47248)-2048;
    let curve=24100+u/4+edge*2/3+curl/4+(pt_noise(u*5+edge,80071)-2048)/8;
    let d=v-curve;
    if d< -2900 || d>4900 {return 0;}
    let veil=pt_noise((u+d/5)*17,9133);
    let ray=pt_noise((u+d/5)*74,133348);
    let intensity=pt_clamp(3990-film_abs(u+10700)/3+veil/2,0,4096);
    let glow=pt_exp(film_abs(d)*5)+pt_exp(film_abs(d+640)*12);
    if d<0 {glow=glow*pt_exp(-d*11)>>12;}
    let a=((glow*intensity)>>12)*(veil+ray/2)>>12;
    return film_pack(a/55,a/8,a/9+(pt_exp(film_abs(d-1300)*6)*intensity>>16));
}
