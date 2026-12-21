import "scene.flex";
import "../gui/overlay.flex";

// Colors are RGB here, packed little-endian RGBA in the surface.
global STU_BG=0x101217;
global STU_PANEL=0x191c23;
global STU_BAR=0x1e222b;
global STU_WELL=0x11151c;
global STU_RIM=0x323743;
global STU_BUTTON=0x292f3a;
global STU_HOVER=0x353c49;
global STU_INK=0xecf0f7;
global STU_MUTED=0xabb4c3;
global STU_DIM=0x8792a5;
global STU_FOCUS=0x71e3c2;
global STU_FOCUS_BG=0x203e3c;
global STU_DARK=0x0d2723;
global STU_KEY=0xffbd70;
global STU_RED=0xff7c81;
global STU_GREEN=0x80e4aa;
global STU_BLUE=0x80b5ff;

fn stu_length_text(s){
    let ms=stu_duration(s);
    if ms%1000{return hud_fixed(ms,1000,3);}
    return hud_number(ms/1000);
}
