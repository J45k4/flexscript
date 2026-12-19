// Verify linalg (Cholesky, LU, CSR+PCG, 3x3 symmetric Jacobi eigen) and mass/inertia tensor.
import "../mass.flex";

fn approx_rel(a, b, tol) {
    let denom = cad_f64_max(cad_f64_abs(b), cad_f64_one());
    return f64_le(f64_div(cad_f64_abs(f64_sub(a, b)), denom), tol);
}

fn approx_abs(a, b, tol) {
    return f64_le(cad_f64_abs(f64_sub(a, b)), tol);
}

fn build_box_mesh(x0, y0, z0, x1, y1, z1, out_v, out_t) {
    // 8 corners of axis-aligned box.
    let xs = cad_sim_alloc(16); let ys = cad_sim_alloc(16); let zs = cad_sim_alloc(16);
    store64(xs, x0); store64(xs + 8, x1);
    store64(ys, y0); store64(ys + 8, y1);
    store64(zs, z0); store64(zs + 8, z1);
    let idx = 0;
    let iz = 0;
    while iz < 2 {
        let iy = 0;
        while iy < 2 {
            let ix = 0;
            while ix < 2 {
                store64(out_v + idx * 24 + 0, load64(xs + ix * 8));
                store64(out_v + idx * 24 + 8, load64(ys + iy * 8));
                store64(out_v + idx * 24 + 16, load64(zs + iz * 8));
                idx = idx + 1;
                ix = ix + 1;
            }
            iy = iy + 1;
        }
        iz = iz + 1;
    }
    cad_sim_free(xs, 16); cad_sim_free(ys, 16); cad_sim_free(zs, 16);
    // 12 outward-wound CCW triangles:
    // corners: 0=(0,0,0) 1=(1,0,0) 2=(0,1,0) 3=(1,1,0) 4=(0,0,1) 5=(1,0,1) 6=(0,1,1) 7=(1,1,1)
    let faces = m_take(36 * 8);
    let k = 0;
    // -Z: 0,2,3,1
    store64(faces + k * 8, 0); k = k + 1; store64(faces + k * 8, 2); k = k + 1; store64(faces + k * 8, 3); k = k + 1;
    store64(faces + k * 8, 0); k = k + 1; store64(faces + k * 8, 3); k = k + 1; store64(faces + k * 8, 1); k = k + 1;
    // +Z: 4,5,7,6
    store64(faces + k * 8, 4); k = k + 1; store64(faces + k * 8, 5); k = k + 1; store64(faces + k * 8, 7); k = k + 1;
    store64(faces + k * 8, 4); k = k + 1; store64(faces + k * 8, 7); k = k + 1; store64(faces + k * 8, 6); k = k + 1;
    // -Y: 0,1,5,4
    store64(faces + k * 8, 0); k = k + 1; store64(faces + k * 8, 1); k = k + 1; store64(faces + k * 8, 5); k = k + 1;
    store64(faces + k * 8, 0); k = k + 1; store64(faces + k * 8, 5); k = k + 1; store64(faces + k * 8, 4); k = k + 1;
    // +Y: 2,6,7,3
    store64(faces + k * 8, 2); k = k + 1; store64(faces + k * 8, 6); k = k + 1; store64(faces + k * 8, 7); k = k + 1;
    store64(faces + k * 8, 2); k = k + 1; store64(faces + k * 8, 7); k = k + 1; store64(faces + k * 8, 3); k = k + 1;
    // -X: 0,4,6,2
    store64(faces + k * 8, 0); k = k + 1; store64(faces + k * 8, 4); k = k + 1; store64(faces + k * 8, 6); k = k + 1;
    store64(faces + k * 8, 0); k = k + 1; store64(faces + k * 8, 6); k = k + 1; store64(faces + k * 8, 2); k = k + 1;
    // +X: 1,3,7,5
    store64(faces + k * 8, 1); k = k + 1; store64(faces + k * 8, 3); k = k + 1; store64(faces + k * 8, 7); k = k + 1;
    store64(faces + k * 8, 1); k = k + 1; store64(faces + k * 8, 7); k = k + 1; store64(faces + k * 8, 5); k = k + 1;
    let i = 0;
    while i < 36 { store64(out_t + i * 8, load64(faces + i * 8)); i = i + 1; }
    return 1;
}

fn main() {
    // 1. Decimal parser check.
    m_assert(approx_rel(cad_f64_parse_str("123.45"), cad_f64_frac(12345, 100), cad_f64_pow10(-12)), "parse decimal");
    m_assert(approx_rel(cad_f64_parse_str("-2.5e3"), f64_from_i64(-2500), cad_f64_pow10(-12)), "parse sci neg");

    // 2. Cholesky 4x4 SPD solve.
    let A = cad_sim_alloc(16 * 8);
    let b = cad_sim_alloc(4 * 8);
    let x = cad_sim_alloc(4 * 8);
    let r = cad_sim_alloc(4 * 8);
    let i = 0;
    while i < 4 {
        store64(A + (i * 4 + i) * 8, f64_from_i64(4));
        if i > 0 { store64(A + (i * 4 + i - 1) * 8, f64_from_i64(-1)); }
        if i < 3 { store64(A + (i * 4 + i + 1) * 8, f64_from_i64(-1)); }
        store64(b + i * 8, f64_from_i64(i + 1));
        i = i + 1;
    }
    m_assert(cad_la_cholesky_solve(A, b, x, 4), "Cholesky failed");
    cad_la_matvec(A, x, r, 4, 4);
    i = 0;
    while i < 4 {
        m_assert(approx_abs(load64(r + i * 8), load64(b + i * 8), cad_f64_pow10(-12)), "Cholesky residual");
        i = i + 1;
    }

    // 3. LU non-symmetric solve.
    let Lu = cad_sim_alloc(9 * 8);
    let bl = cad_sim_alloc(3 * 8);
    let xl = cad_sim_alloc(3 * 8);
    let rl = cad_sim_alloc(3 * 8);
    store64(Lu + 0, f64_from_i64(0)); store64(Lu + 8, f64_from_i64(2)); store64(Lu + 16, f64_from_i64(1));
    store64(Lu + 24, f64_from_i64(1)); store64(Lu + 32, f64_from_i64(-2)); store64(Lu + 40, f64_from_i64(-3));
    store64(Lu + 48, f64_from_i64(-1)); store64(Lu + 56, f64_from_i64(1)); store64(Lu + 64, f64_from_i64(2));
    store64(bl + 0, f64_from_i64(-8)); store64(bl + 8, f64_from_i64(0)); store64(bl + 16, f64_from_i64(3));
    m_assert(cad_la_lu_solve(Lu, bl, xl, 3), "LU failed");
    cad_la_matvec(Lu, xl, rl, 3, 3);
    i = 0;
    while i < 3 {
        m_assert(approx_abs(load64(rl + i * 8), load64(bl + i * 8), cad_f64_pow10(-12)), "LU residual");
        i = i + 1;
    }

    // 4. CSR + PCG 50x50 tridiagonal solve.
    let n = 50;
    let coo = cad_coo_new(200);
    let bc = cad_sim_alloc(n * 8);
    let xc = cad_sim_alloc(n * 8);
    let rc = cad_sim_alloc(n * 8);
    i = 0;
    while i < n {
        cad_coo_add(coo, i, i, f64_from_i64(4));
        if i > 0 { cad_coo_add(coo, i, i - 1, f64_from_i64(-1)); }
        if i < n - 1 { cad_coo_add(coo, i, i + 1, f64_from_i64(-1)); }
        store64(bc + i * 8, f64_from_i64(1));
        i = i + 1;
    }
    let csr = cad_coo_to_csr(coo, n);
    m_assert(csr != 0, "CSR build failed");
    let iters = cad_la_csr_pcg(csr, bc, xc, 500, cad_f64_pow10(-10));
    m_assert(iters > 0, "PCG did not converge");
    cad_csr_matvec(csr, xc, rc);
    i = 0;
    while i < n {
        m_assert(approx_abs(load64(rc + i * 8), load64(bc + i * 8), cad_f64_pow10(-9)), "PCG residual");
        i = i + 1;
    }
    cad_csr_free(csr); cad_coo_free(coo);

    // 5. Symmetric 3x3 Jacobi eigensolver: diag(1,2,3) rotated? Check known matrix [[2,-1,0],[-1,2,-1],[0,-1,2]]
    // Eigenvalues: 2 - sqrt(2), 2, 2 + sqrt(2).
    let m6 = cad_sim_alloc(48);
    let evals = cad_sim_alloc(24);
    let evecs = cad_sim_alloc(72);
    store64(m6 + 0, f64_from_i64(2)); store64(m6 + 8, f64_from_i64(2)); store64(m6 + 16, f64_from_i64(2));
    store64(m6 + 24, f64_from_i64(-1)); store64(m6 + 32, f64_from_i64(0)); store64(m6 + 40, f64_from_i64(-1));
    m_assert(cad_la_sym3_eigen(m6, evals, evecs), "Eigen failed");
    let rt2 = f64_sqrt(cad_f64_two());
    m_assert(approx_abs(load64(evals + 0), f64_sub(cad_f64_two(), rt2), cad_f64_pow10(-10)), "eig 0");
    m_assert(approx_abs(load64(evals + 8), cad_f64_two(), cad_f64_pow10(-10)), "eig 1");
    m_assert(approx_abs(load64(evals + 16), f64_add(cad_f64_two(), rt2), cad_f64_pow10(-10)), "eig 2");
    // Orthonormality check on V^T V = I.
    let c = 0;
    while c < 3 {
        let d = 0;
        while d < 3 {
            let dot = 0;
            let k = 0;
            while k < 3 {
                dot = f64_add(dot, f64_mul(load64(evecs + (k * 3 + c) * 8), load64(evecs + (k * 3 + d) * 8)));
                k = k + 1;
            }
            let exp = 0; if c == d { exp = cad_f64_one(); }
            m_assert(approx_abs(dot, exp, cad_f64_pow10(-10)), "eig orthonormal");
            d = d + 1;
        }
        c = c + 1;
    }

    // 6. Material database check.
    let mat = cad_sim_alloc(64);
    m_assert(cad_mat_lookup("Aluminum 6061-T6", mat), "Al lookup");
    m_assert(approx_abs(load64(mat), f64_from_i64(2700), cad_f64_pow10(-9)), "Al density");
    m_assert(approx_abs(load64(mat + 8), f64_from_i64(68900), cad_f64_pow10(-9)), "Al E");
    m_assert(!cad_mat_lookup("mystery-material", mat), "Unknown material should return 0");

    // 7. Exact box 100 x 60 x 40 mm translated to (500, -300, 200).
    let verts = cad_sim_alloc(8 * 24);
    let tris = cad_sim_alloc(12 * 24);
    let rec = cad_sim_alloc(200);
    build_box_mesh(f64_from_i64(500), f64_from_i64(-300), f64_from_i64(200),
                   f64_from_i64(600), f64_from_i64(-240), f64_from_i64(240), verts, tris);
    m_assert(cad_mass_tri_solid(verts, 8, tris, 12, rec), "Box mass solid failed");
    let vol_exp = f64_from_i64(240000);
    let area_exp = f64_from_i64(24800);
    m_assert(approx_rel(load64(rec + 0), vol_exp, cad_f64_pow10(-9)), "Box volume");
    m_assert(approx_rel(load64(rec + 8), area_exp, cad_f64_pow10(-9)), "Box surface area");
    m_assert(approx_abs(load64(rec + 16), f64_from_i64(550), cad_f64_pow10(-9)), "Box cx");
    m_assert(approx_abs(load64(rec + 24), f64_from_i64(-270), cad_f64_pow10(-9)), "Box cy");
    m_assert(approx_abs(load64(rec + 32), f64_from_i64(220), cad_f64_pow10(-9)), "Box cz");
    // Analytical unit-density centroidal inertia: V/12 * (b^2 + c^2)
    let v12 = f64_div(vol_exp, f64_from_i64(12));
    let ixx_exp = f64_mul(v12, f64_from_i64(3600 + 1600));
    let iyy_exp = f64_mul(v12, f64_from_i64(10000 + 1600));
    let izz_exp = f64_mul(v12, f64_from_i64(10000 + 3600));
    m_assert(approx_rel(load64(rec + 88), ixx_exp, cad_f64_pow10(-6)), "Box Ixx");
    m_assert(approx_rel(load64(rec + 96), iyy_exp, cad_f64_pow10(-6)), "Box Iyy");
    m_assert(approx_rel(load64(rec + 104), izz_exp, cad_f64_pow10(-6)), "Box Izz");
    m_assert(approx_rel(load64(rec + 112), 0, cad_f64_pow10(-6)), "Box Ixy zero");
    m_assert(approx_rel(load64(rec + 120), 0, cad_f64_pow10(-6)), "Box Ixz zero");
    m_assert(approx_rel(load64(rec + 128), 0, cad_f64_pow10(-6)), "Box Iyz zero");

    // 8. Parallel-axis combination of two identical boxes at x = -100 and x = +100.
    let acc_I = cad_sim_alloc(48);
    let p_I = cad_sim_alloc(48);
    let cg1 = cad_sim_alloc(24);
    let cg2 = cad_sim_alloc(24);
    let asm_cg = cad_sim_alloc(24);
    let rho_scale = f64_mul(f64_from_i64(2700), cad_f64_pow10(-9)); // kg/mm^3
    let m_box = f64_mul(vol_exp, rho_scale);
    i = 0;
    while i < 6 { store64(p_I + i * 8, f64_mul(load64(rec + 88 + i * 8), rho_scale)); i = i + 1; }
    store64(cg1, f64_from_i64(-100));
    store64(cg2, f64_from_i64(100));
    cad_mass_inertia_combine(acc_I, m_box, p_I, cg1, asm_cg);
    cad_mass_inertia_combine(acc_I, m_box, p_I, cg2, asm_cg);
    let iyy_asm_exp = f64_mul(cad_f64_two(), f64_add(load64(p_I + 8), f64_mul(m_box, f64_from_i64(10000))));
    m_assert(approx_rel(load64(acc_I + 8), iyy_asm_exp, cad_f64_pow10(-6)), "Parallel axis Iyy");

    cad_sim_free(A, 16 * 8); cad_sim_free(b, 32); cad_sim_free(x, 32); cad_sim_free(r, 32);
    cad_sim_free(Lu, 72); cad_sim_free(bl, 24); cad_sim_free(xl, 24); cad_sim_free(rl, 24);
    cad_sim_free(bc, n * 8); cad_sim_free(xc, n * 8); cad_sim_free(rc, n * 8);
    cad_sim_free(m6, 48); cad_sim_free(evals, 24); cad_sim_free(evecs, 72);
    cad_sim_free(mat, 64); cad_sim_free(verts, 8 * 24); cad_sim_free(tris, 12 * 24); cad_sim_free(rec, 200);
    cad_sim_free(acc_I, 48); cad_sim_free(p_I, 48); cad_sim_free(cg1, 24); cad_sim_free(cg2, 24); cad_sim_free(asm_cg, 24);
    m_print(1, "PASS sim_linalg_mass\n");
    return 0;
}
