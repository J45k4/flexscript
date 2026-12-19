// Verify section-props, beam-fea (cantilever, torsion, buckling, chassis Kt),
// joint-margin, shell-audit, and parametric size-opt.
import "../section-props.flex";
import "../beam-fea.flex";
import "../joint-margin.flex";
import "../shell-audit.flex";
import "../size-opt.flex";

fn approx_rel_s(a, b, tol) {
    let denom = cad_f64_max(cad_f64_abs(b), cad_f64_pow10(-9));
    return f64_le(f64_div(cad_f64_abs(f64_sub(a, b)), denom), tol);
}

fn add_box_chassis_beams(m, L, W, H, sec, E, G, sy, rho, gid, with_diag) {
    // 8 nodes: 0..3 rear (x=0), 4..7 front (x=L); y=-W/2,+W/2; z=0,H
    let hw = f64_mul(W, cad_f64_half());
    let nhw = cad_f64_neg(hw);
    let n0 = cad_beam_add_node(m, 0, nhw, 0);
    let n1 = cad_beam_add_node(m, 0, hw, 0);
    let n2 = cad_beam_add_node(m, 0, nhw, H);
    let n3 = cad_beam_add_node(m, 0, hw, H);
    let n4 = cad_beam_add_node(m, L, nhw, 0);
    let n5 = cad_beam_add_node(m, L, hw, 0);
    let n6 = cad_beam_add_node(m, L, nhw, H);
    let n7 = cad_beam_add_node(m, L, hw, H);
    // Longitudinal rails
    cad_beam_add_elem(m, n0, n4, E, G, sec, sy, rho, gid);
    cad_beam_add_elem(m, n1, n5, E, G, sec, sy, rho, gid);
    cad_beam_add_elem(m, n2, n6, E, G, sec, sy, rho, gid);
    cad_beam_add_elem(m, n3, n7, E, G, sec, sy, rho, gid);
    // Rear bulkhead frame
    cad_beam_add_elem(m, n0, n1, E, G, sec, sy, rho, gid);
    cad_beam_add_elem(m, n2, n3, E, G, sec, sy, rho, gid);
    cad_beam_add_elem(m, n0, n2, E, G, sec, sy, rho, gid);
    cad_beam_add_elem(m, n1, n3, E, G, sec, sy, rho, gid);
    // Front bulkhead frame
    cad_beam_add_elem(m, n4, n5, E, G, sec, sy, rho, gid);
    cad_beam_add_elem(m, n6, n7, E, G, sec, sy, rho, gid);
    cad_beam_add_elem(m, n4, n6, E, G, sec, sy, rho, gid);
    cad_beam_add_elem(m, n5, n7, E, G, sec, sy, rho, gid);
    if with_diag {
        // Cross braces on top, bottom, sides, and front bulkhead.
        cad_beam_add_elem(m, n0, n5, E, G, sec, sy, rho, gid);
        cad_beam_add_elem(m, n2, n7, E, G, sec, sy, rho, gid);
        cad_beam_add_elem(m, n0, n6, E, G, sec, sy, rho, gid);
        cad_beam_add_elem(m, n1, n7, E, G, sec, sy, rho, gid);
        cad_beam_add_elem(m, n4, n7, E, G, sec, sy, rho, gid);
    }
    return 1;
}

fn main() {
    // 1. Section properties: polygon loops vs analytical hollow rect 80 x 120 x 3 mm.
    let sec_a = cad_sim_alloc(160);
    let sec_p = cad_sim_alloc(160);
    m_assert(cad_sec_hollow_rect(f64_from_i64(80), f64_from_i64(120), f64_from_i64(3), sec_a), "hollow rect");
    let outer = cad_sim_alloc(4 * 16);
    store64(outer + 0, f64_from_i64(-40)); store64(outer + 8, f64_from_i64(-60));
    store64(outer + 16, f64_from_i64(40)); store64(outer + 24, f64_from_i64(-60));
    store64(outer + 32, f64_from_i64(40)); store64(outer + 40, f64_from_i64(60));
    store64(outer + 48, f64_from_i64(-40)); store64(outer + 56, f64_from_i64(60));
    let inner = cad_sim_alloc(4 * 16);
    // CW hole
    store64(inner + 0, f64_from_i64(-37)); store64(inner + 8, f64_from_i64(-57));
    store64(inner + 16, f64_from_i64(-37)); store64(inner + 24, f64_from_i64(57));
    store64(inner + 32, f64_from_i64(37)); store64(inner + 40, f64_from_i64(57));
    store64(inner + 48, f64_from_i64(37)); store64(inner + 56, f64_from_i64(-57));
    let loops = cad_sim_alloc(32);
    store64(loops + 0, 4); store64(loops + 8, outer);
    store64(loops + 16, 4); store64(loops + 24, inner);
    m_assert(cad_sec_from_loops(loops, 2, sec_p), "loops sec");
    m_assert(approx_rel_s(load64(sec_p + 0), load64(sec_a + 0), cad_f64_pow10(-6)), "sec A");
    m_assert(approx_rel_s(load64(sec_p + 24), load64(sec_a + 24), cad_f64_pow10(-6)), "sec Ixx");
    m_assert(approx_rel_s(load64(sec_p + 32), load64(sec_a + 32), cad_f64_pow10(-6)), "sec Iyy");
    m_assert(approx_rel_s(load64(sec_p + 72), load64(sec_a + 72), cad_f64_pow10(-6)), "sec Zx");
    m_assert(approx_rel_s(load64(sec_p + 88), load64(sec_a + 88), cad_f64_frac(2, 100)), "sec J");

    // 2. Cantilever beam tip deflection: delta = P * L^3 / (3 * E * I)
    let E = f64_from_i64(200000);
    let G = f64_from_i64(77000);
    let sy = f64_from_i64(250);
    let rho = f64_from_i64(7850);
    let bm = cad_beam_model_new(4, 4);
    let n0 = cad_beam_add_node(bm, 0, 0, 0);
    let n1 = cad_beam_add_node(bm, f64_from_i64(1000), 0, 0);
    cad_beam_set_fix(bm, n0, 63);
    cad_beam_add_elem(bm, n0, n1, E, G, sec_a, sy, rho, 0);
    // Load P = -1000 N in global Z (bends about local Y -> uses Iy = sec_a.Ixx).
    cad_beam_add_load(bm, n1, 2, f64_from_i64(-1000));
    let res = cad_sim_alloc(88);
    m_assert(cad_beam_solve(bm, res), "cantilever solve");
    let u = load64(res + 56);
    let uz_tip = load64(u + (n1 * 6 + 2) * 8);
    let delta_exp = f64_div(f64_mul(f64_from_i64(-1000), cad_f64_pow3(f64_from_i64(1000))),
                            f64_mul(f64_from_i64(3), f64_mul(E, load64(sec_a + 24))));
    m_assert(approx_rel_s(uz_tip, delta_exp, cad_f64_pow10(-4)), "cantilever deflection");
    let er = load64(res + 64);
    m_assert(approx_rel_s(load64(er + 32), f64_from_i64(1000000), cad_f64_pow10(-4)), "cantilever root moment");
    cad_beam_free_result_n(res, 1);

    // 3. Torsion bar: theta = T * L / (G * J)
    cad_beam_clear_loads(bm);
    cad_beam_add_load(bm, n1, 3, f64_from_i64(100000));
    m_assert(cad_beam_solve(bm, res), "torsion solve");
    let rx_tip = load64(load64(res + 56) + (n1 * 6 + 3) * 8);
    let theta_exp = f64_div(f64_mul(f64_from_i64(100000), f64_from_i64(1000)), f64_mul(G, load64(sec_a + 88)));
    m_assert(approx_rel_s(rx_tip, theta_exp, cad_f64_pow10(-4)), "torsion twist");
    cad_beam_free_result_n(res, 1);

    // 4. Euler buckling column: lambda_b = 1.0 at P = pi^2 * E * Imin / L^2
    let bm_b = cad_beam_model_new(4, 4);
    let bn0 = cad_beam_add_node(bm_b, 0, 0, 0);
    let bn1 = cad_beam_add_node(bm_b, f64_from_i64(2000), 0, 0);
    cad_beam_set_fix(bm_b, bn0, 63);
    cad_beam_add_elem(bm_b, bn0, bn1, E, G, sec_a, sy, rho, 0);
    let imin = cad_f64_min(load64(sec_a + 24), load64(sec_a + 32));
    let pi2 = f64_mul(cad_f64_pi(), cad_f64_pi());
    let pcr = f64_div(f64_mul(f64_mul(pi2, E), imin), f64_mul(f64_from_i64(2000), f64_from_i64(2000)));
    cad_beam_add_load(bm_b, bn1, 0, cad_f64_neg(pcr));
    m_assert(cad_beam_solve(bm_b, res), "buckling solve");
    m_assert(approx_rel_s(load64(res + 40), cad_f64_one(), cad_f64_pow10(-3)), "Euler buckling factor 1.0");
    cad_beam_free_result_n(res, 1);
    cad_beam_model_free(bm_b);
    cad_beam_model_free(bm);

    // 5. Spaceframe chassis torsional stiffness: diagonal bracing should boost Kt > 3x.
    let c_open = cad_beam_model_new(16, 32);
    let c_braced = cad_beam_model_new(16, 32);
    add_box_chassis_beams(c_open, f64_from_i64(2000), f64_from_i64(1200), f64_from_i64(600), sec_a, E, G, sy, rho, 0, 0);
    add_box_chassis_beams(c_braced, f64_from_i64(2000), f64_from_i64(1200), f64_from_i64(600), sec_a, E, G, sy, rho, 0, 1);
    let kt_open = cad_beam_torsional_stiffness(c_open, 4, 5, 0, 1, f64_from_i64(1000), res);
    cad_beam_free_result_n(res, load64(c_open + 16));
    let kt_braced = cad_beam_torsional_stiffness(c_braced, 4, 5, 0, 1, f64_from_i64(1000), res);
    cad_beam_free_result_n(res, load64(c_braced + 16));
    m_assert(f64_gt(kt_open, 0), "kt_open positive");
    m_assert(f64_gt(kt_braced, f64_mul(kt_open, f64_from_i64(3))), "bracing boosts Kt > 3x");
    cad_beam_model_free(c_open);

    // 6. Sizing optimizer: start over-built at t=8mm and optimize down while meeting Kt & SF>=2.0.
    let groups = cad_sim_alloc(72);
    store64(groups + 0, 0);                      // hollow_rect
    store64(groups + 8, f64_from_i64(80));       // w
    store64(groups + 16, f64_from_i64(120));     // h
    store64(groups + 24, f64_from_i64(8));       // t_init
    store64(groups + 32, f64_from_i64(2));       // t_min
    store64(groups + 40, f64_from_i64(10));      // t_max
    cad_beam_set_fix(c_braced, 0, 63);
    cad_beam_set_fix(c_braced, 1, 63);
    cad_beam_add_load(c_braced, 4, 2, f64_from_i64(3000));
    cad_beam_add_load(c_braced, 5, 2, f64_from_i64(-3000));
    let sspec = cad_sim_alloc(72);
    store64(sspec + 0, cad_f64_two());           // target_sf
    store64(sspec + 8, cad_f64_frac(25, 10));    // target_buckling
    store64(sspec + 16, f64_mul(kt_braced, cad_f64_frac(7, 10))); // min Kt = 70% of 3mm baseline
    store64(sspec + 24, 0);
    store64(sspec + 32, 25);
    store64(sspec + 40, 4); store64(sspec + 48, 5);
    store64(sspec + 56, 0); store64(sspec + 64, 1);
    let sres = cad_sim_alloc(64);
    m_assert(cad_sopt_run(c_braced, groups, 1, sspec, sres), "size-opt run");
    m_assert(load64(sres + 0) == 1, "size-opt feasible");
    m_assert(f64_gt(load64(sres + 24), f64_from_i64(30)), "size-opt saved > 30% mass");
    m_assert(f64_ge(load64(sres + 40), cad_f64_two()), "size-opt SF >= 2");
    m_assert(f64_ge(load64(sres + 32), load64(sspec + 16)), "size-opt Kt met");
    cad_beam_model_free(c_braced);

    // 7. Joint margin checks.
    let jres = cad_sim_alloc(48);
    m_assert(cad_joint_check_bolt(f64_from_i64(5000), f64_from_i64(8000), f64_from_i64(10),
                                  f64_from_i64(600), 2, 1, f64_from_i64(6), f64_from_i64(276), jres), "bolt check");
    m_assert(load64(jres + 40) == 1, "bolt passes");
    m_assert(cad_joint_check_weld(f64_from_i64(10000), f64_from_i64(5000), f64_from_i64(200000),
                                  f64_from_i64(4), f64_from_i64(100), f64_from_i64(150), jres), "weld check");
    m_assert(load64(jres + 32) == 1, "weld passes");
    m_assert(cad_joint_check_adhesive(f64_from_i64(4000), f64_from_i64(500), f64_from_i64(2000),
                                      f64_from_i64(12), f64_from_i64(4), jres), "adhesive check");
    m_assert(load64(jres + 24) == 1, "adhesive passes");

    // 8. Shell audit: solid 100x100x1000 aluminum beam flagged (>75% savings); 3mm tube kept.
    let srec = cad_sim_alloc(200);
    let ares = cad_sim_alloc(64);
    store64(srec + 0, f64_from_i64(10000000)); // volume
    store64(srec + 8, f64_from_i64(420000));   // area
    store64(srec + 40, 0); store64(srec + 48, 0); store64(srec + 56, 0);
    store64(srec + 64, f64_from_i64(1000)); store64(srec + 72, f64_from_i64(100)); store64(srec + 80, f64_from_i64(100));
    store64(srec + 160, 1);
    m_assert(cad_audit_part(srec, f64_from_i64(2700), f64_from_i64(3), ares), "audit solid");
    m_assert(load64(ares + 48) == 1, "solid slab flagged");
    m_assert(f64_gt(load64(ares + 40), f64_from_i64(75)), "solid savings > 75%");
    m_assert(m_eq(load64(ares + 56), "hollow_extrusion"), "rec hollow_extrusion");
    // Thin hollow beam: same bbox, volume = 3mm * perimeter * len = 1.2e6 mm^3, area ~ 8.4e5 mm^2
    store64(srec + 0, f64_from_i64(1200000));
    store64(srec + 8, f64_from_i64(840000));
    m_assert(cad_audit_part(srec, f64_from_i64(2700), f64_from_i64(3), ares), "audit hollow");
    m_assert(load64(ares + 48) == 0, "hollow beam not flagged");

    cad_sim_free(sec_a, 160); cad_sim_free(sec_p, 160);
    cad_sim_free(outer, 64); cad_sim_free(inner, 64); cad_sim_free(loops, 32);
    cad_sim_free(res, 88); cad_sim_free(groups, 72); cad_sim_free(sspec, 72);
    cad_sim_free(sres, 64); cad_sim_free(jres, 48); cad_sim_free(srec, 200); cad_sim_free(ares, 64);
    m_print(1, "PASS sim_section_beam_opt\n");
    return 0;
}
