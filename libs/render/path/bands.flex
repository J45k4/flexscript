import "../../scene.flex";
// Equal-energy integration on 400..700 nm in 20 nm bins. RGB spectra
// form a partition of unity. The blue/green and green/red transitions
// are smoothsteps on [460,533] and [535,610] nm. With B as the 16x3
// basis and C as the 3x16 CIE 1931 two-degree XYZ matching functions,
// RGB response = 16 * inverse(C B) C. The signed lobes are essential.
// Last column is (lambda^-2 - 550^-2)/(400^-2 - 550^-2) for Cauchy IOR.
fn path_band(table,nm,basis,r,g,b,delta) {
    let v=table+((nm-400)/20)*40;
    store64(v,basis);sc_v(v+8,r,g,b);store64(v+32,delta);return 1;
}
fn path_bands(table) {
    path_band(table,400,sc_rgb(0,0,4096),1797,-3191,14731,4096);
    path_band(table,420,sc_rgb(0,0,4096),16303,-29701,140113,3288);
    path_band(table,440,sc_rgb(0,0,4096),35613,-69688,378295,2587);
    path_band(table,460,sc_rgb(0,0,4096),10013,-35070,358885,1976);
    path_band(table,480,sc_rgb(0,754,3342),-32671,50752,169288,1439);
    path_band(table,500,sc_rgb(0,2342,1754),-67966,160463,44992,966);
    path_band(table,520,sc_rgb(0,3753,343),-95104,328701,-10019,546);
    path_band(table,540,sc_rgb(52,4044,0),-35687,377104,-26362,172);
    path_band(table,560,sc_rgb(1062,3034,0),87177,303203,-23923,-163);
    path_band(table,580,sc_rgb(2654,1442,0),244015,142931,-11454,-463);
    path_band(table,600,sc_rgb(3897,199,0),345166,-18844,1473,-735);
    path_band(table,620,sc_rgb(4096,0,0),298551,-77034,6114,-980);
    path_band(table,640,sc_rgb(4096,0,0),160579,-52464,4169,-1203);
    path_band(table,660,sc_rgb(4096,0,0),59685,-20991,1670,-1405);
    path_band(table,680,sc_rgb(4096,0,0),16978,-6101,485,-1590);
    path_band(table,700,sc_rgb(4096,0,0),4128,-1495,119,-1760);
    return table;
}

// A 32- or 64-sample cycle gives more slots to the bands with the
// strongest signed colour response. Start with one slot per band, then
// greedily maximise the decrease in sum(|response|^2 / slots). This is
// the minimum-variance integer allocation for a flat incident spectrum.
// The physical wavelength ID remains 1..16 for transport and photons.
fn path_distribute(base,cycle) {
    let dst=base+640*(cycle/32);let j=0;
    while j<16 {store64(dst+j*40,1);j=j+1;}
    while j<cycle {
        let best=0;let top= -1;let i=0;
        while i<16 {
            let b=base+i*40;let r=load64(b+8);let g=load64(b+16);let z=load64(b+24);
            let n=load64(dst+i*40);let gain=(r*r+g*g+z*z)/(n*(n+1));
            if gain>top {top=gain;best=i;}
            i=i+1;
        }
        let p=dst+best*40;store64(p,load64(p)+1);j=j+1;
    }
    // Each row stores the slot count and three inverse-probability
    // weighted CIE coefficients. The camera reads only the ID arrays.
    let ids=base+1920+8*(cycle-32);let i=0;
    while i<16 {
        let p=dst+i*40;let n=load64(p);let w=8;
        while w<32 {
            let v=load64(base+40*i+w)*(cycle/16);
            let bias=n/2;if v<0 {bias= -bias;}
            store64(p+w,(v+bias)/n);w=w+8;
        }
        while n {store64(ids,i+1);ids=ids+8;n=n-1;}
        i=i+1;
    }
    return base;
}
