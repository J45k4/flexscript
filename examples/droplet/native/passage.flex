// Trailing oblique view down the reactor shaft. Project the same world-space
// flight axis through each bulkhead, then composite from back to front.
fn passage(u,v,t) {
    let ax=u-4500;let ay=v+1520;
    let nose=6800+t*37/10;
    let cam=(nose-6800)*73/100;
    let depth=nose-cam;
    let x=5700+ax*(59000-cam)/10800;let y=ay*(59000-cam)/10800-1950;
    let c=core(x,y,t,steel(18));
    let z=53000;
    while z>cam+350 {
        if nose>=z && nose<z+9400 {
            let px=5700+ax*depth/10800;let py=ay*depth/10800-1950;
            let along=(px*3870-py*1330)>>12;
            let side=(px*1330+py*3870)>>12;
            c=droplet(along*6/5,side,t,1600,c);
        }
        let a=5700+ax*(z-cam)/10800;let b=ay*(z-cam)/10800-1950;
        // Beyond the inner raceway, use the rectangular service panels.
        let r=22000;
        if ca(a)<15500 && ca(b)<15500 {r=rootq(a*a+b*b);}
        let age=(nose-z)*10/37;
        let open=smoothq((age+180)*6);
        let ragged=mist(a*8+z,b*8)/4+mist(a*29,b*29)/9;
        let edge=r-4050-cm(open,ragged+2650);
        if edge>0 {
            let l=plate(a*6+z,b*4)/6;
            if r<11800 {
                let arc=ca(a)*65536/(r+1);
                l=plate(r*7+z,arc*2)/3;
                if tri(arc*2)<310 {l=l/5;}
                l=l+line(edge-510,75)+line(edge-1460,52)/3;
                if tri(arc*4)>760 {l=l+line(edge-740,142)*2;}
            }
            c=steel(l+9);
        }
        if age> -180 && age<4100 && r<11500 {
            let gas=smoke(a*5-age,b*5+z);
            let heat=cm(cm(open,line(age,3)),line(edge,6)+line(edge,80)*3);
            c=c+warm(cm(heat,cm(gas*2,gas*2)));
            c=fragments(a,b,age,z,c);
        }
        z=z-9400;
    }
    let flash=smoothq((t-13500)*8)*3;
    return c+warm(flash);
}
