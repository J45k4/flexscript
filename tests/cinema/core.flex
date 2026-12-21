import "../../libs/test.flex";
import "../../libs/cinema/cinema.flex";
import "animation.flex";
import "optics.flex";
import "skeleton.flex";

fn check_close(actual,expected,tolerance,msg) {
    ft_ge(actual,expected-tolerance,msg);
    ft_le(actual,expected+tolerance,msg);
    return 0;
}

fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("sorted signed keyframes") {check_keys();ft_end();}
    if ft_case("curves and analytic motion") {check_curves();ft_end();}
    if ft_case("cuts and nonlinear time") {check_cuts();ft_end();}
    if ft_case("retimed motion and reverse tangents") {check_retimed_motion();ft_end();}
    if ft_case("sequence persistence") {check_storage();ft_end();}
    if ft_case("camera ABI and basis") {check_basis();ft_end();}
    if ft_case("projection, lens and focus plane") {check_lens();ft_end();}
    if ft_case("exposure and shutter") {check_shutter();ft_end();}
    if ft_case("rig playback and subject tracking") {check_rig();ft_end();}
    if ft_case("rigid pose channels") {check_pose();ft_end();}
    if ft_case("hierarchical animation and skinning") {check_skin();ft_end();}
    if ft_case("rotated inverse bind") {check_bind_rotation();ft_end();}
    return ft_summary();
}
