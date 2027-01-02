// A profile is independent of the scene, current joint pose and playback clock.
// Public field numbers are stable across profile revisions.
global HUMAN_HEIGHT=0;
global HUMAN_SHOULDERS=1;
global HUMAN_HIPS=2;
global HUMAN_LEGS=3;
global HUMAN_ARMS=4;
global HUMAN_MUSCLE=5;
global HUMAN_FAT=6;
global HUMAN_CHEST=7;
global HUMAN_JAW=8;
global HUMAN_CHEEKS=9;
global HUMAN_EYES=10;
global HUMAN_NOSE=11;
global HUMAN_SMILE=12;
global HUMAN_SKIN=13;
global HUMAN_HAIR=14;
global HUMAN_HAIR_COLOUR=15;
global HUMAN_IRIS=16;
global HUMAN_BEARD=17;
global HUMAN_GLASSES=18;
global HUMAN_TOP=19;
global HUMAN_BOTTOM=20;
global HUMAN_SHOES=21;
global HUMAN_TOP_COLOUR=22;
global HUMAN_BOTTOM_COLOUR=23;
global HUMAN_SHOE_COLOUR=24;
global HUMAN_ACCENT=25;
global HUMAN_HAT=26;
global HUMAN_BAG=27;
global HUMAN_VEST=28;
global HUMAN_BELT=29;
global HUMAN_GLOVES=30;
global HUMAN_PRINT=31;
global HUMAN_WATCH=32;
global HUMAN_JEWELLERY=33;
global HUMAN_AGE=34;
global HUMAN_BASE_COLOUR=35;
global HUMAN_GEAR_COLOUR=36;
global HUMAN_HAT_COLOUR=37;
global HUMAN_FACE_WIDTH=38;
global HUMAN_EYE_OPENING=39;
global HUMAN_BROW_ANGLE=40;
global HUMAN_NOSE_WIDTH=41;
global HUMAN_MOUTH_WIDTH=42;
global HUMAN_FIELDS=43;

global HUMAN_HAIR_SHORT=0;
global HUMAN_HAIR_WAVES=1;
global HUMAN_HAIR_BUN=2;
global HUMAN_HAIR_BOB=3;
global HUMAN_HAIR_CURLS=4;
global HUMAN_HAIR_NONE=5;
global HUMAN_HAIR_TOUSLED=6;
global HUMAN_HAIR_KNOT=7;
global HUMAN_TEE=10;
global HUMAN_JACKET=11;
global HUMAN_HOODIE=12;
global HUMAN_FLIGHT=13;
global HUMAN_FIELD_SHIRT=14;
global HUMAN_UNIFORM=15;
global HUMAN_OVERSHIRT=16;
global HUMAN_JEANS=20;
global HUMAN_JOGGERS=21;
global HUMAN_CARGO=22;
global HUMAN_WORKWEAR=23;
global HUMAN_LINEN=24;
global HUMAN_SNEAKERS=30;
global HUMAN_BOOTS=31;
global HUMAN_HIGH_TOPS=32;
global HUMAN_CAP=1;
global HUMAN_SLING=1;
global HUMAN_TOTE=2;
global HUMAN_UTILITY_VEST=1;
global HUMAN_LEATHER_BELT=1;
global HUMAN_DUTY_BELT=2;
global HUMAN_SUNSET=1;
global HUMAN_WAVES=2;
global HUMAN_STUBBLE=3;

// Byte layout of a person. The profile is the only serializable part.
//   0 engine (borrowed), 8 dirty field mask, 16 action, 24 time in ms,
//   32 build scratch, 40..56 position, 64 heading, 72..80 gaze offsets,
//   88 transition duration, 96 pose dirty, 104 external pose, 112 gesture,
//   120 rig-only attachment (the application supplies its own surfaces),
//   128..471 profile, 472..527 game controller, 528..655 animation scratch,
//   656..767 per-joint flexion cache. Surface records from 768 consist of
//   node, mesh, editable mesh flag and colour role. Then three poses (last,
//   incoming and crossfade origin), joint handles, cached texture ids
//   and the right and left arm swing factors for locomotion.
global hu_slots=192;
global hu_poses=6912;
global hu_pose_bytes=240;
global hu_bones=7632;
global hu_textures=7768;
global hu_swing=7920;
global hu_bytes=7936;
global hu_all=8796093022207;
fn human_get(p,field) {
    if !p || field<0 || field>=HUMAN_FIELDS {return -1;}
    return load64(p+128+field*8);
}
fn human_min(field) {
    if field<0 || field>=HUMAN_FIELDS {return -1;}
    if field==HUMAN_HEIGHT {return 1450;}
    if field==HUMAN_SHOULDERS {return 300;}
    if field==HUMAN_HIPS {return 270;}
    if field==HUMAN_LEGS {return 475;}
    if field==HUMAN_ARMS {return 850;}
    if field==HUMAN_TOP {return HUMAN_TEE;}
    if field==HUMAN_BOTTOM {return HUMAN_JEANS;}
    if field==HUMAN_SHOES {return HUMAN_SNEAKERS;}
    return 0;
}
fn human_max(field) {
    if field<0 || field>=HUMAN_FIELDS {return -1;}
    if field==HUMAN_HEIGHT {return 2100;}
    if field==HUMAN_SHOULDERS {return 520;}
    if field==HUMAN_HIPS {return 480;}
    if field==HUMAN_LEGS {return 575;}
    if field==HUMAN_ARMS {return 1150;}
    if field==HUMAN_HAIR {return HUMAN_HAIR_KNOT;}
    if field==HUMAN_BEARD {return HUMAN_STUBBLE;}
    if field==HUMAN_GLASSES {return 1;}
    if field==HUMAN_TOP {return HUMAN_OVERSHIRT;}
    if field==HUMAN_BOTTOM {return HUMAN_LINEN;}
    if field==HUMAN_SHOES {return HUMAN_HIGH_TOPS;}
    if field==HUMAN_BAG || field==HUMAN_BELT || field==HUMAN_PRINT {return 2;}
    if field==HUMAN_AGE || field>=HUMAN_FACE_WIDTH {return 1000;}
    if field>=HUMAN_HAT && field<HUMAN_AGE {return 1;}
    if field>=HUMAN_SKIN {return 0xffffff;}
    return 1000;
}
fn human_set(p,field,value) {
    if !p || field<0 || field>=HUMAN_FIELDS || value<human_min(field) || value>human_max(field) {return 0;}
    let v=p+128+field*8;
    if load64(v)!=value {
        store64(v,value);store64(p+8,load64(p+8)|(1<<field));
    }
    return 1;
}
fn human_height(p,mm) {return human_set(p,HUMAN_HEIGHT,mm);}
fn human_shoulders(p,mm) {return human_set(p,HUMAN_SHOULDERS,mm);}
fn human_hips(p,mm) {return human_set(p,HUMAN_HIPS,mm);}
fn human_muscle(p,amount) {return human_set(p,HUMAN_MUSCLE,amount);}
fn human_body_fat(p,amount) {return human_set(p,HUMAN_FAT,amount);}
fn human_hair(p,style) {return human_set(p,HUMAN_HAIR,style);}
fn human_wear(p,piece) {
    if piece>=HUMAN_SNEAKERS {return human_set(p,HUMAN_SHOES,piece);}
    if piece>=HUMAN_JEANS {return human_set(p,HUMAN_BOTTOM,piece);}
    return human_set(p,HUMAN_TOP,piece);
}

// One source of measurements for the mesh, joints, controller and animation.
// Lengths are millimetres. Height includes the soles but excludes hair.
fn hu_h(p) {return human_get(p,HUMAN_HEIGHT);}
fn hu_head(p) {return 240*hu_head_scale(p)/1000;}
fn hu_head_scale(p) {return 965+(hu_h(p)-1750)/5;}
fn hu_chin(p) {return hu_h(p)-hu_head(p);}
fn hu_shoulder_y(p) {return hu_chin(p)-hu_h(p)*36/1000;}
// The shoulder joint lies below the seam, inside the sleeve cap. Keep
// the resting elbow and wrist reach independent of this pivot offset.
fn hu_socket_drop(p) {return hu_h(p)*41/1000;}
fn hu_hip_y(p) {return hu_h(p)*human_get(p,HUMAN_LEGS)/1000;}
fn hu_ankle(p) {return hu_h(p)*43/1000;}
fn hu_thigh(p) {return (hu_hip_y(p)-hu_ankle(p))*51/100;}
fn hu_shin(p) {return hu_hip_y(p)-hu_ankle(p)-hu_thigh(p);}
fn hu_upper(p) {return hu_h(p)*181*human_get(p,HUMAN_ARMS)/1000000+24-hu_socket_drop(p);}
fn hu_fore(p) {return hu_h(p)*151*human_get(p,HUMAN_ARMS)/1000000;}
fn hu_muscle(p) {return human_get(p,HUMAN_MUSCLE);}
fn hu_fat(p) {return human_get(p,HUMAN_FAT);}
fn hu_sh(p) {return human_get(p,HUMAN_SHOULDERS)/2;}
fn hu_leg_x(p) {return human_get(p,HUMAN_HIPS)/4;}
fn hu_bulk(p) {return (hu_muscle(p)*15+hu_fat(p)*17)/1000;}
fn hu_arm_r(p) {return hu_h(p)*19/1000+hu_bulk(p);}
fn hu_hand_scale(p) {return hu_h(p)*1000/1760+(hu_muscle(p)-400)/14+(hu_fat(p)-300)/20;}
fn hu_hip_r(p) {return 2*hu_leg_x(p)+hu_fat(p)*26/1000;}
// The rib cage fits between the arm sockets. Keep the two sleeve caps
// outside the chest and leave room for the waist to taper below the ribs.
fn hu_shoulder_r(p) {return game_max(hu_sh(p)*84/100+hu_bulk(p),hu_hip_r(p)*68/100);}
fn hu_waist(p) {return (hu_sh(p)*27+hu_hip_r(p)*37)/100+hu_fat(p)*67/1000+hu_muscle(p)/74;}
fn hu_depth(p) {return hu_h(p)*45/1000+hu_fat(p)*48/1000+hu_muscle(p)/57;}
fn human_eye_height(p) {if !p {return 0;}return hu_chin(p)+107*hu_head_scale(p)/1000;}
fn human_radius(p) {
    if !p {return 0;}
    return game_max(hu_hip_r(p),hu_sh(p)+hu_arm_r(p))+15;
}
// A game mass for carrying and prop impulses. The parameters are artistic
// controls. This estimate has no medical or anthropometric interpretation.
fn human_mass_kg(p) {
    if !p {return 0;}
    let width=hu_sh(p)+hu_hip_r(p);
    return game_clamp(hu_h(p)*width*(hu_depth(p)+hu_muscle(p)/52)*74/78500000,32,220);
}
// Borrowed game_character. Resizing does not reset a jump or change position.
fn human_controller(p) {
    if !p {return 0;}
    store64(p+496,human_radius(p));store64(p+504,hu_h(p));return p+472;
}

// Binary profile for saves or network replication. Eight-byte little-endian
// tag followed by the field words. Check every field before changing any.
fn human_profile_bytes() {return 8+HUMAN_FIELDS*8;}
fn human_pack(p,out,capacity) {
    if !p || !out || capacity<human_profile_bytes() {return 0;}
    store64(out,0x0003004e414d5548);
    en_copy(out+8,p+128,HUMAN_FIELDS*8);return human_profile_bytes();
}
// A wardrobe change preserves the face and body, including age.
fn human_clear_accessories(p) {
    if !p {return 0;}
    let i=HUMAN_HAT;
    while i<HUMAN_AGE {human_set(p,i,0);i=i+1;}
    human_set(p,HUMAN_BASE_COLOUR,0xede2c9);
    human_set(p,HUMAN_GEAR_COLOUR,0x302b2a);
    human_set(p,HUMAN_HAT_COLOUR,0x242732);return 1;
}
fn hu_neutral_features(p) {
    let i=HUMAN_FACE_WIDTH;
    while i<HUMAN_FIELDS {human_set(p,i,500);i=i+1;}
}
fn human_unpack(p,data,bytes) {
    if !p || !data || bytes<8 {return 0;}
    let n=HUMAN_FIELDS;
    if bytes==216 && load64(data)==0x0001004e414d5548 {n=26;}
    else if bytes==312 && load64(data)==0x0002004e414d5548 {n=38;}
    else if bytes!=human_profile_bytes() || load64(data)!=0x0003004e414d5548 {return 0;}
    let i=0;
    while i<n {
        let v=load64(data+8+i*8);
        if v<human_min(i) || v>human_max(i) {return 0;}
        i=i+1;
    }
    if n==26 {human_clear_accessories(p);human_set(p,HUMAN_AGE,0);}
    if n<HUMAN_FIELDS {hu_neutral_features(p);}
    i=0;while i<n {human_set(p,i,load64(data+8+i*8));i=i+1;}
    return 1;
}
// A variation copies only design fields. The destination keeps its own
// scene, joints, placement, action, clock, controller and held objects.
fn human_copy(dst,src) {
    if !dst || !src {return 0;}
    let i=0;
    while i<HUMAN_FIELDS {
        human_set(dst,i,human_get(src,i));i=i+1;
    }
    return 1;
}
fn human_clone(src) {
    if !src {return 0;}
    let dst=human_create();
    if dst {human_copy(dst,src);human_controller(dst);}
    return dst;
}
fn human_create() {
    let p=engine_buffer(hu_bytes);if !p {return 0;}
    store64(p+hu_swing,1000);store64(p+hu_swing+8,1000);
    en_vec(p+128,1750,364,326);en_vec(p+152,530,1000,400);
    en_vec(p+176,240,230,540);en_vec(p+200,500,500,500);
    en_vec(p+224,780,0xc17a54,HUMAN_HAIR_WAVES);en_vec(p+248,0x35211e,0x613421,0);
    en_vec(p+272,0,HUMAN_JACKET,HUMAN_JEANS);en_vec(p+296,HUMAN_SNEAKERS,0xc55531,0x253753);
    store64(p+320,0xf2eee3);store64(p+328,0xffd18c);
    human_clear_accessories(p);hu_neutral_features(p);
    store64(p+8,hu_all);human_controller(p);return p;
}
// Independent local random stream. No renderer or gameplay RNG state.
fn hu_random(seed) {return ((seed&0xffffffff)*1664525+1013904223)&0xffffffff;}
// Vary just the measurements. The amount is the maximum change in
// thousandths of each slider's full range, relative to this profile.
fn human_vary_build(p,seed,amount) {
    if !p || amount<0 || amount>1000 {return 0;}
    seed=hu_random(hu_random(seed));let i=HUMAN_HEIGHT;
    while i<=HUMAN_CHEST {
        let lo=human_min(i);let hi=human_max(i);
        let reach=(hi-lo)*amount/1000;let start=human_get(p,i);
        let a=game_max(lo,start-reach);let b=game_min(hi,start+reach);
        seed=hu_random(seed);
        human_set(p,i,a+((seed>>8)*(b-a+1)>>24));
        i=i+1;
    }
    return 1;
}
fn hu_pick(seed,a,b,c,d,e,f) {
    let i=(seed>>16)%6;
    if i==0 {return a;}if i==1 {return b;}if i==2 {return c;}
    if i==3 {return d;}if i==4 {return e;}return f;
}
fn human_seed(p,seed) {
    if !p {return 0;}
    human_clear_accessories(p);seed=hu_random(hu_random(seed));let i=0;
    while i<=HUMAN_SMILE {
        seed=hu_random(seed);let lo=human_min(i);let span=human_max(i)-lo;
        // Correlate frame width with stature while keeping independent
        // variation. Manual edits can still use the full design range.
        let value=lo+span/8+(seed>>10)*(span*3/4)/4194304;
        if i==HUMAN_SHOULDERS || i==HUMAN_HIPS {
            value=lo+(value-lo)*7/10+(hu_h(p)-1750)/9;
        }
        human_set(p,i,game_clamp(value,lo,lo+span));
        i=i+1;
    }
    seed=hu_random(seed);
    human_set(p,HUMAN_SKIN,hu_pick(seed,0xf0bf96,0x874934,0xd78e62,0x643a2b,0xf3cbad,0xb36a45));
    seed=hu_random(seed);human_hair(p,(seed>>13)%8);
    seed=hu_random(seed);
    human_set(p,HUMAN_HAIR_COLOUR,hu_pick(seed,0x211c23,0x86422b,0x432323,0xba7a44,0x302425,0x716263));
    seed=hu_random(seed);
    human_set(p,HUMAN_IRIS,hu_pick(seed,0x456655,0x576e85,0x6a4832,0x322527,0x79502c,0x3b2923));
    seed=hu_random(seed);human_set(p,HUMAN_BEARD,(seed>>14)%3*(hu_random(seed)%4==0));
    human_set(p,HUMAN_GLASSES,(seed>>20)%4==0);
    seed=hu_random(seed);human_wear(p,HUMAN_TEE+(seed>>14)%7);
    seed=hu_random(seed);human_wear(p,HUMAN_JEANS+(seed>>14)%5);
    seed=hu_random(seed);human_wear(p,HUMAN_SNEAKERS+(seed>>20)%3);
    seed=hu_random(seed);human_set(p,HUMAN_TOP_COLOUR,hu_pick(seed,0x315e62,0xb3472b,0xd5a64e,0x72744d,0x606d94,0x653d51));
    seed=hu_random(seed);human_set(p,HUMAN_BOTTOM_COLOUR,hu_pick(seed,0x292c3c,0x394765,0x51483e,0x304148,0x524448,0x384353));
    seed=hu_random(seed);human_set(p,HUMAN_SHOE_COLOUR,hu_pick(seed,0xeccba2,0x2d292b,0xece7d7,0x453636,0xbe562a,0x292f42));
    seed=hu_random(seed);human_set(p,HUMAN_ACCENT,hu_pick(seed,0xf5c271,0xe5e2c6,0xeaeae1,0xecd399,0xf9aa5d,0xb4ded1));
    seed=hu_random(seed);
    human_set(p,HUMAN_HAT,(seed>>8)%4==0);
    human_set(p,HUMAN_BAG,(seed>>11)%5%3);
    human_set(p,HUMAN_WATCH,(seed>>17)%2);
    human_set(p,HUMAN_AGE,(seed>>19)%750);
    human_set(p,HUMAN_PRINT,(seed>>14)%3);
    if human_get(p,HUMAN_TOP)==HUMAN_UNIFORM {human_set(p,HUMAN_BELT,HUMAN_DUTY_BELT);}
    if human_get(p,HUMAN_TOP)==HUMAN_FIELD_SHIRT {human_set(p,HUMAN_VEST,HUMAN_UTILITY_VEST);}
    i=HUMAN_FACE_WIDTH;
    while i<HUMAN_FIELDS {
        seed=hu_random(seed);human_set(p,i,130+(seed>>8)*741/16777216);
        i=i+1;
    }
    return 1;
}
fn human_generate(seed) {let p=human_create();human_seed(p,seed);return p;}
