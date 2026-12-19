// Verify explicit dynamic J2 plane-stress plasticity and axial aluminum crush-can impact.
import "../explicit-fem.flex";

fn main() {
    // 1. J2 plane-stress return mapping exact consistency check.
    let s_tr = cad_sim_alloc(24);
    let s_out = cad_sim_alloc(24);
    let ep_ptr = cad_sim_alloc(8);
    let E_gpa = f64_from_i64(70);
    let nu = cad_f64_frac(33, 100);
    let sy_gpa = cad_f64_frac(276, 1000); // 276 MPa = 0.276 GPa
    let H_gpa = cad_f64_frac(689, 1000);
    // Uniaxial trial stress 0.50 GPa (> 0.276 GPa)
    store64(s_tr + 0, cad_f64_half());
    store64(s_tr + 8, 0);
    store64(s_tr + 16, 0);
    let dep = cad_crash_j2_plane_stress(s_tr, E_gpa, nu, sy_gpa, H_gpa, 0, s_out, ep_ptr);
    m_assert(f64_gt(dep, 0), "J2 uniaxial yielded");
    let vm_ret = cad_crash_vm_2d(load64(s_out), load64(s_out + 8), load64(s_out + 16));
    let flow_ret = f64_add(sy_gpa, f64_mul(H_gpa, load64(ep_ptr)));
    m_assert(f64_lt(cad_f64_abs(f64_sub(vm_ret, flow_ret)), cad_f64_pow10(-6)), "J2 uniaxial consistency");

    // Biaxial + shear trial stress.
    store64(s_tr + 0, cad_f64_frac(4, 10));
    store64(s_tr + 8, cad_f64_frac(2, 10));
    store64(s_tr + 16, cad_f64_frac(15, 100));
    dep = cad_crash_j2_plane_stress(s_tr, E_gpa, nu, sy_gpa, H_gpa, load64(ep_ptr), s_out, ep_ptr);
    m_assert(f64_gt(dep, 0), "J2 biaxial yielded");
    let vm2 = cad_crash_vm_2d(load64(s_out), load64(s_out + 8), load64(s_out + 16));
    let flow2 = f64_add(sy_gpa, f64_mul(H_gpa, load64(ep_ptr)));
    m_assert(f64_lt(cad_f64_abs(f64_sub(vm2, flow2)), cad_f64_pow10(-6)), "J2 biaxial consistency");
    cad_sim_free(s_tr, 24); cad_sim_free(s_out, 24); cad_sim_free(ep_ptr, 8);

    // 2. OpenCar aluminum crush-can axial impact: 250 x 90 x 90 mm, t=2.5 mm, 150 kg at 8 m/s (E0 = 4800 J).
    let mat = cad_sim_alloc(64);
    m_assert(cad_mat_lookup("Aluminum 6061-T6", mat), "Al 6061 lookup");
    let can = cad_crash_box_tube(
        f64_from_i64(250), f64_from_i64(90), f64_from_i64(90), cad_f64_frac(25, 10),
        6, 2, cad_f64_frac(15, 10), mat, f64_from_i64(150), f64_from_i64(8)
    );
    m_assert(can != 0, "crush can created");
    let res = cad_sim_alloc(80);
    m_assert(cad_crash_run(can, f64_from_i64(8), cad_f64_frac(4, 10), res), "crush can run");
    m_assert(load64(res + 0) == 1, "crush can finite/converged");
    m_assert(f64_gt(load64(res + 8), f64_from_i64(10)), "peak force > 10 kN");
    m_assert(f64_gt(load64(res + 16), 0), "mean force > 0 kN");
    m_assert(f64_gt(load64(res + 24), f64_from_i64(500)), "absorbed energy > 500 J");
    m_assert(f64_gt(load64(res + 40), f64_from_i64(5)) && f64_lt(load64(res + 40), f64_from_i64(250)), "intrusion physical");
    m_assert(f64_gt(load64(res + 48), cad_f64_frac(1, 100)), "plastic strain > 1%");
    cad_sim_free(res, 80);
    cad_sim_free(mat, 64);
    cad_crash_model_free(can);

    m_print(1, "PASS sim_explicit_crash\n");
    return 0;
}
