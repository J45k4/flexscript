import "station.flex";
import "../../libs/cinema/cinema.flex";
// PERIAPSIS. Direct the camera, vehicle and burst on independent tracks.
// Positions below are millimetres. Angles are milliradians. Lenses are µm.
// Every cut owns a full set of rig channels, so the shutter cannot see
// across an edit. The breach has a separate, monotonically retimed clock.
global ORB_ACTOR=33;
global ORB_DRIVE=39;
global ORB_DAMAGE=40;
global ORB_GAIN=41;
global ORB_END_MS=22000;
fn orb_camera_key(q,base,t,x,y,z,u,v,a,roll,lens,focus) {
    h_assert(cine_rig_key(q,base,t,mm(x),mm(y),mm(z),mm(u),mm(v),mm(a),roll*1000,lens,mm(focus),125000),"rig key");
    return 0;
}
fn orb_ship_key(q,t,x,y,z,rx,ry,rz,drive) {
    h_assert(cine_pose_key(q,ORB_ACTOR,t,mm(x),mm(y),mm(z),rx*1000,ry*1000,rz*1000),"ship key");
    h_assert(cine_key(cine_channel(q,ORB_DRIVE),t,drive),"drive key");return 0;
}
fn orb_flight(q) {
    orb_ship_key(q,0,6110,-400,8900,-160,2310,-280,3950);
    orb_ship_key(q,770,3930,-160,7010,-315,2490,-125,3180);
    orb_ship_key(q,1700,2200,90,5630,-540,2550,-94,2580);
    orb_ship_key(q,3550,540,470,4320,-94,2330,-265,1770);
    orb_ship_key(q,4980,-590,630,3230,420,2220,52,1460);
    orb_ship_key(q,5820,-1080,472,2520,620,2070,-330,2630);
    orb_ship_key(q,6800,-1510,975,1480,145,2040,-423,2250);
    orb_ship_key(q,7590,-2180,1080,360,-433,2200,250,1560);
    orb_ship_key(q,9000,-3370,115,-1450,-221,2140,790,2560);
    orb_ship_key(q,10500,-5010,-1650,-4430,270,2090,770,2650);
    orb_ship_key(q,12100,-6980,-3560,-8150,745,2020,610,3560);
    orb_ship_key(q,14100,-8730,-4770,-13270,1350,1700,120,2040);
    orb_ship_key(q,16200,-8520,-3840,-18120,810,1240,260,2350);
    orb_ship_key(q,18100,-6320,-3870,-22660,430,990,-165,2320);
    orb_ship_key(q,19500,-3230,-4700,-26640,-175,843,-262,2780);
    orb_ship_key(q,20500,850,-5910,-31000,-495,752,-286,4470);
    orb_ship_key(q,22000,18000,-12200,-46500,-324,721,-401,6400);
    let time=cine_channel(q,ORB_DAMAGE);
    cine_key(time,0,-4100);cine_key(time,2800,-1390);cine_key(time,4300,0);cine_key(time,5300,700);
    cine_key(time,5450,770);cine_key(time,6220,1030);cine_key(time,7060,1460);
    cine_key(time,8500,2710);cine_key(time,9510,3600);
    let gain=cine_channel(q,ORB_GAIN);
    cine_key(gain,0,4096);cine_key(gain,5420,4096);cine_key(gain,5630,3030);
    cine_key(gain,6720,3730);cine_key(gain,8060,4170);cine_key(gain,9560,3680);
    cine_key(gain,11250,2590);cine_key(gain,12000,2450);cine_key(gain,15100,2420);cine_key(gain,16500,4096);cine_key(gain,22000,3660);
    return 0;
}
fn orb_edit() {
    let q=cine_sequence(42,32,8);h_assert(q,"timeline");
    orb_flight(q);
    h_assert(cine_cut(q,0,12000,0,0,12000,-1),"inbound");
    h_assert(cine_cut(q,12000,16400,11,12000,16400,-1),"reverse");
    h_assert(cine_cut(q,16400,22001,22,16400,22001,-1),"departure");
    orb_camera_key(q,0,0,4610,160,11900,1120,315,2330,-170,22400,3590);
    orb_camera_key(q,0,770,3370,592,12370,690,-105,910,-72,24700,5440);
    orb_camera_key(q,0,1700,1650,1020,12400,0,-240,0,83,25700,6850);
    orb_camera_key(q,0,3150,-350,1140,10980,-860,155,1210,156,28800,6710);
    orb_camera_key(q,0,4210,-1680,740,9320,-1710,55,2220,210,27900,5940);
    orb_camera_key(q,0,5040,-2700,65,8210,-2770,-460,2680,298,26200,4900);
    orb_camera_key(q,0,5500,-3230,-275,7590,-3420,-850,2930,390,26300,4270);
    orb_camera_key(q,0,6180,-3820,-913,6420,-3810,-1150,3020,461,25800,3140);
    orb_camera_key(q,0,6740,-3830,-1330,5630,-3770,-980,2500,541,21900,2590);
    orb_camera_key(q,0,7230,-2950,-740,5030,-3110,-280,1660,444,20800,3490);
    orb_camera_key(q,0,7810,-1660,262,4220,-2600,475,210,219,20800,4080);
    orb_camera_key(q,0,8980,-950,2050,2500,-3310,170,-1500,265,23300,5020);
    orb_camera_key(q,0,10310,-2070,1230,55,-4730,-1280,-3940,116,23700,5300);
    orb_camera_key(q,0,11100,-3160,400,-1430,-5820,-2420,-5970,-35,23400,5500);
    orb_camera_key(q,0,12000,-4630,-1080,-3620,-7170,-3850,-8650,-137,26300,6100);
    orb_camera_key(q,11,12000,-11950,-3350,-15500,-4560,-1590,-3510,62,32600,8690);
    orb_camera_key(q,11,14020,-15190,-4970,-16850,-7390,-3850,-11020,218,34700,7380);
    orb_camera_key(q,11,15500,-15230,-3190,-17360,-8500,-4470,-16030,171,27100,6480);
    orb_camera_key(q,11,16400,-14920,-1700,-16100,-8420,-3910,-19070,10,24700,7300);
    orb_camera_key(q,22,16400,-10700,-2220,-12180,-7570,-3790,-20160,-143,29900,7130);
    orb_camera_key(q,22,17900,-11150,-2910,-16800,-5660,-3950,-23340,-302,33400,7440);
    orb_camera_key(q,22,19500,-9200,-3030,-20850,-2890,-4760,-27440,-122,38600,8240);
    orb_camera_key(q,22,20600,-6650,-3170,-24010,1380,-6320,-32770,0,41100,11900);
    orb_camera_key(q,22,22000,-4660,-3580,-26630,13610,-11000,-46400,99,41000,26000);
    return q;
}
