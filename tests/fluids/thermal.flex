import "../../libs/physics/thermal.flex";
import "../../scripts/lib/host.flex";
fn main() {
    let a=thermal_exchange(0,-360,1000,7);
    h_assert(thermal_cold(a)==360 && !thermal_water(a),"fresh frost");
    let b=thermal_relax(a,32,0,20);
    h_assert(thermal_cold(b)==360 && thermal_hold(b)==6,"still air");
    let c=thermal_relax(b,32,145,20);
    h_assert(thermal_cold(c)==215 && thermal_water(c)==145 && !thermal_hold(c),"heat penetrates frost");
    h_assert(thermal_cold(thermal_relax(c,32,1,20))==182,"a weak heat source cannot slow the ambient thaw");
    let d=thermal_exchange(c,-145,1000,7);
    h_assert(d==a && !thermal_vapor(c,d),"refreeze");
    let steam=thermal_exchange(d,800,1000,0);
    h_assert(!thermal_cold(steam) && thermal_water(steam)==140 && thermal_vapor(d,steam)==220,"phase change");
    h_assert(thermal_cold(thermal_exchange(a,-10000,500,2))==1000 &&
        thermal_cold(thermal_exchange(a,-360,2000,2))==540,"thermal mass and saturation");
    h_assert(thermal_glide(100,0,1000)==96 && !thermal_glide(100,0,0),"sliding");
    h_assert(thermal_brittle(20,1000,1500)==50 && thermal_brittle(20,120,1500)==20,"brittleness");
    let t=thermal_layer(6);
    h_assert(!thermal_layer(0) && !thermal_write(t,6,a,1) && !thermal_read(t,-1),"layer bounds");
    thermal_write(t,2,a,3);thermal_write(t,3,b,1);thermal_write(t,4,c,2);
    thermal_write(t,2,c,9);thermal_write(t,3,0,0);
    h_assert(thermal_count(t)==2 && thermal_key(t,1)==4 && thermal_tag(t,2)==9,"active set");
    thermal_write(t,4,0,0);thermal_write(t,4,d,8);
    thermal_clear(t);
    h_assert(!thermal_count(t) && !thermal_read(t,2) && !thermal_tag(t,4),"level reset");
    h_print(1,"Thermal surface checks passed.\n");return 0;
}
