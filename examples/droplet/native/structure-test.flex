import "../../../scripts/lib/build.flex";
import "hull.flex";
import "flight-axis.flex";
fn report(name,n) {h_print(2,name);h_print(2,h_int(n));h_print(2,"\n");return 0;}
fn test_material() {
    let w=st_world(2,1);
    let p=st_init(w,0,0,0,0,100);let q=st_init(w,1,10000,0,0,100);
    let b=st_link(w,0,1,50,180,100,20);
    h_assert(b && !st_link(w,0,1,50,180,100,20),"link capacity");
    store64(q,10400);st_step(w);
    h_assert(load64(p+24)==40 && load64(q+24)== -40,"elastic force and momentum");
    h_assert(load64(b+16)==10000 && !load64(b+40),"elastic rest length");
    store64(q,load64(p)+11000);st_step(w);
    h_assert(load64(b+16)>10000 && load64(b+40)>0,"permanent deformation");
    store64(q,load64(p)+13000);
    h_assert(st_step(w)==1 && load64(b+40)==1000,"overload");
    let v=load64(p+24);
    h_assert(st_step(w)==0 && load64(p+24)==v && load64(q+24)== -v,"irreversible fracture");
    return 0;
}
fn test_contact() {
    let w=st_world(2,1);
    let p=st_init(w,0,-580,0,0,500);let q=st_init(w,1,580,0,0,500);
    store64(p+24,100);store64(q+24,-100);
    st_step(w);
    h_assert(load64(w+56)==1 && load64(p+24)== -30 && load64(q+24)==30,"normal restitution");
    h_assert(load64(q)-load64(p)==1000,"contact projection");
    store64(p+24,100);store64(q+24,-100);store64(p+32,70);
    st_step(w);
    h_assert(load64(p+88)!=0 && load64(q+88)!=0,"frictional spin");
    h_assert(load64(p+32)+load64(q+32)==70,"tangential momentum");
    return 0;
}
fn test_path() {
    let i=0;
    while i<2000 {
        let x=hull_x(i,3,7,11);let y=hull_y(i,3,7);let z=hull_z(i,3,11);
        h_assert(hull_x(i,x,y,z)==3 && hull_y(i,x,y)==7 && hull_z(i,x,z)==11,"axis transform");
        i=i+1;
    }
    return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    test_material();test_contact();test_path();
    let w=hull_build();
    h_assert(load64(w+24)==14640,"hull topology including face seams");
    let i=0;while i<10 {h_assert(!st_step(w),"unloaded rupture");i=i+1;}
    h_assert(!load64(w+56),"unloaded overlap");
    let cache=hull_bake(w,3400,66000,0);
    let file=h_read("build/native-film/hull.bin");
    h_assert(h_file_size==1728*8+391*1728*40,"cache length");
    i=0;
    while i<h_file_size {
        h_assert(load64(cache+i)==load64(file+i),"deterministic replay");
        i=i+8;
    }
    let broken=0;i=0;
    while i<load64(w+24) {
        if load64(load64(w+16)+i*64+40)==1000 {broken=broken+1;}
        i=i+1;
    }
    h_assert(broken>0 && broken<load64(w+24) && load64(w+56)>0,"partial failure and collisions");
    i=0;let early=0;let late=0;let endpoints=0;
    while i<1728 {
        endpoints=endpoints+load64(st_node(w,i)+56);
        if i<864 {
            if load64(cache+i*8)<=100 {early=early+1;}
            if load64(cache+i*8)<=1000 {late=late+1;}
        }
        i=i+1;
    }
    h_assert(endpoints==broken*2 && early>0 && early<late && late==864,"progressive release");
    report("Failed links ",broken);report("Contact resolutions ",load64(w+56));
    report("Outer panels in motion at 100 ms ",early);
    return 0;
}
