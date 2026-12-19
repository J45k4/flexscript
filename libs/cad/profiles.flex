// Parametric 3D structural profile solid generators (hollow extrusions, tubes,
// C-channels, I-beams, and rib-stiffened pocketed plates).
import "api.flex";

fn cad_prof_hollow_rect(len_mm, w_mm, h_mm, wall_mm) {
    let iw = w_mm - 2 * wall_mm;
    let ih = h_mm - 2 * wall_mm;
    if len_mm <= 0 || wall_mm <= 0 || iw <= 0 || ih <= 0 {
        cg_fail("Invalid hollow rectangle dimensions");
        return cg_array();
    }
    let outer = cad_box(len_mm, w_mm, h_mm);
    let inner = cad_move(cad_box(len_mm + 2, iw, ih), -1, wall_mm, wall_mm);
    return cad_subtract(outer, inner);
}

fn cad_prof_round_tube(len_mm, od_mm, wall_mm, segs) {
    let id = od_mm - 2 * wall_mm;
    if len_mm <= 0 || wall_mm <= 0 || id <= 0 {
        cg_fail("Invalid round tube dimensions");
        return cg_array();
    }
    let outer = cad_cylinder(od_mm / 2, len_mm, segs);
    let inner = cad_move(cad_cylinder(id / 2, len_mm + 2, segs), 0, 0, -1);
    return cad_subtract(outer, inner);
}

fn cad_prof_c_channel(len_mm, w_mm, h_mm, wall_mm) {
    let ih = h_mm - 2 * wall_mm;
    if len_mm <= 0 || wall_mm <= 0 || w_mm <= wall_mm || ih <= 0 {
        cg_fail("Invalid C-channel dimensions");
        return cg_array();
    }
    let outer = cad_box(len_mm, w_mm, h_mm);
    let cut = cad_move(cad_box(len_mm + 2, w_mm, ih), -1, wall_mm, wall_mm);
    return cad_subtract(outer, cut);
}

fn cad_prof_i_beam(len_mm, w_mm, h_mm, tf_mm, tw_mm) {
    let hw = h_mm - 2 * tf_mm;
    let side = (w_mm - tw_mm) / 2;
    if len_mm <= 0 || tf_mm <= 0 || tw_mm <= 0 || hw <= 0 || side <= 0 {
        cg_fail("Invalid I-beam dimensions");
        return cg_array();
    }
    let outer = cad_box(len_mm, w_mm, h_mm);
    let cut_a = cad_move(cad_box(len_mm + 2, side + 1, hw), -1, -1, tf_mm);
    let cut_b = cad_move(cad_box(len_mm + 2, side + 1, hw), -1, side + tw_mm, tf_mm);
    return cad_subtract(cad_subtract(outer, cut_a), cut_b);
}

fn cad_prof_lightened_plate(len_mm, w_mm, thick_mm, border_mm, rib_mm, pockets_x, pockets_y) {
    if len_mm <= 0 || w_mm <= 0 || thick_mm <= 0 || pockets_x < 1 || pockets_y < 1 {
        cg_fail("Invalid lightened plate dimensions");
        return cg_array();
    }
    let pw = (len_mm - 2 * border_mm - (pockets_x - 1) * rib_mm) / pockets_x;
    let ph = (w_mm - 2 * border_mm - (pockets_y - 1) * rib_mm) / pockets_y;
    if pw <= 0 || ph <= 0 {
        cg_fail("Lightening pockets leave no material");
        return cg_array();
    }
    let body = cad_box(len_mm, w_mm, thick_mm);
    let ix = 0;
    while ix < pockets_x && !cg_error {
        let iy = 0;
        while iy < pockets_y && !cg_error {
            let ox = border_mm + ix * (pw + rib_mm);
            let oy = border_mm + iy * (ph + rib_mm);
            let hole = cad_move(cad_box(pw, ph, thick_mm + 2), ox, oy, -1);
            body = cad_subtract(body, hole);
            iy = iy + 1;
        }
        ix = ix + 1;
    }
    return body;
}
