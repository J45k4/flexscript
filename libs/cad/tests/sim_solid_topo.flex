// Verify 3D voxelizer, closed mesh extraction, H8 solid FEA, and SIMP topology optimization.
import "../mass.flex";
import "../voxel.flex";
import "../solid-fea.flex";
import "../topo-opt.flex";

fn make_box_for_vox(x0, y0, z0, x1, y1, z1, out_v, out_t) {
    let xs = cad_sim_alloc(16); let ys = cad_sim_alloc(16); let zs = cad_sim_alloc(16);
    store64(xs, x0); store64(xs + 8, x1);
    store64(ys, y0); store64(ys + 8, y1);
    store64(zs, z0); store64(zs + 8, z1);
    let idx = 0; let iz = 0;
    while iz < 2 {
        let iy = 0;
        while iy < 2 {
            let ix = 0;
            while ix < 2 {
                store64(out_v + idx * 24 + 0, load64(xs + ix * 8));
                store64(out_v + idx * 24 + 8, load64(ys + iy * 8));
                store64(out_v + idx * 24 + 16, load64(zs + iz * 8));
                idx = idx + 1; ix = ix + 1;
            }
            iy = iy + 1;
        }
        iz = iz + 1;
    }
    cad_sim_free(xs, 16); cad_sim_free(ys, 16); cad_sim_free(zs, 16);
    let f = m_take(36 * 8); let k = 0;
    store64(f + k * 8, 0); k = k + 1; store64(f + k * 8, 2); k = k + 1; store64(f + k * 8, 3); k = k + 1;
    store64(f + k * 8, 0); k = k + 1; store64(f + k * 8, 3); k = k + 1; store64(f + k * 8, 1); k = k + 1;
    store64(f + k * 8, 4); k = k + 1; store64(f + k * 8, 5); k = k + 1; store64(f + k * 8, 7); k = k + 1;
    store64(f + k * 8, 4); k = k + 1; store64(f + k * 8, 7); k = k + 1; store64(f + k * 8, 6); k = k + 1;
    store64(f + k * 8, 0); k = k + 1; store64(f + k * 8, 1); k = k + 1; store64(f + k * 8, 5); k = k + 1;
    store64(f + k * 8, 0); k = k + 1; store64(f + k * 8, 5); k = k + 1; store64(f + k * 8, 4); k = k + 1;
    store64(f + k * 8, 2); k = k + 1; store64(f + k * 8, 6); k = k + 1; store64(f + k * 8, 7); k = k + 1;
    store64(f + k * 8, 2); k = k + 1; store64(f + k * 8, 7); k = k + 1; store64(f + k * 8, 3); k = k + 1;
    store64(f + k * 8, 0); k = k + 1; store64(f + k * 8, 4); k = k + 1; store64(f + k * 8, 6); k = k + 1;
    store64(f + k * 8, 0); k = k + 1; store64(f + k * 8, 6); k = k + 1; store64(f + k * 8, 2); k = k + 1;
    store64(f + k * 8, 1); k = k + 1; store64(f + k * 8, 3); k = k + 1; store64(f + k * 8, 7); k = k + 1;
    store64(f + k * 8, 1); k = k + 1; store64(f + k * 8, 7); k = k + 1; store64(f + k * 8, 5); k = k + 1;
    let i = 0; while i < 36 { store64(out_t + i * 8, load64(f + i * 8)); i = i + 1; }
    return 1;
}

fn main() {
    // 1. Voxelizer + watertight mesh extraction round-trip on 100 x 40 x 40 mm box.
    let bv = cad_sim_alloc(8 * 24);
    let bt = cad_sim_alloc(12 * 24);
    make_box_for_vox(0, 0, 0, f64_from_i64(100), f64_from_i64(40), f64_from_i64(40), bv, bt);
    let gv = cad_vox_from_triangles(bv, 8, bt, 12, 10, 0);
    m_assert(gv != 0, "vox create");
    let mesh = cad_sim_alloc(32);
    m_assert(cad_vox_extract_mesh(gv, cad_f64_half(), mesh), "vox extract mesh");
    let srec = cad_sim_alloc(200);
    m_assert(cad_mass_tri_solid(load64(mesh), load64(mesh + 8), load64(mesh + 16), load64(mesh + 24), srec), "vox solid closed");
    let v_vox = load64(srec + 0);
    let v_exp = f64_from_i64(160000);
    let v_err = f64_div(cad_f64_abs(f64_sub(v_vox, v_exp)), v_exp);
    m_assert(f64_lt(v_err, cad_f64_frac(5, 100)), "vox volume within 5%");
    let stl = cad_sim_alloc(16);
    m_assert(cad_vox_mesh_to_stl(mesh, stl), "vox stl");
    m_assert(load64(stl + 8) == 84 + 50 * load64(mesh + 24), "stl size exact");
    cad_sim_free(load64(stl), load64(stl + 8));
    cad_vox_free_mesh(mesh);
    cad_vox_free(gv);
    cad_sim_free(bv, 8 * 24); cad_sim_free(bt, 12 * 24);

    // 2. 3D H8 Solid FEA cantilever: 16 x 4 x 4 voxels, h = 10 mm (160 x 40 x 40 mm).
    let nx = 16; let ny = 4; let nz = 4;
    let h = f64_from_i64(10);
    let E = f64_from_i64(68900);
    let nu = cad_f64_frac(33, 100);
    let sy = f64_from_i64(276);
    let g = cad_vox_new(nx, ny, nz, 0, 0, 0, h);
    cad_vox_fill_all(g, cad_f64_one());
    let ndof = (nx + 1) * (ny + 1) * (nz + 1) * 3;
    let fixed = cad_sim_alloc(ndof + 8);
    let F = cad_sim_alloc(ndof * 8);
    let u = cad_sim_alloc(ndof * 8);
    // Fix x=0 face; apply Fz = -1000 N distributed on x=nx face edges.
    let iz = 0;
    while iz <= nz {
        let iy = 0;
        while iy <= ny {
            let n0 = cad_vox_node_idx(g, 0, iy, iz);
            store8(fixed + n0 * 3 + 0, 1);
            store8(fixed + n0 * 3 + 1, 1);
            store8(fixed + n0 * 3 + 2, 1);
            iy = iy + 1;
        }
        iz = iz + 1;
    }
    let n_tip = (ny + 1) * (nz + 1);
    let fz_node = f64_div(f64_from_i64(-1000), f64_from_i64(n_tip));
    iz = 0;
    while iz <= nz {
        let iy = 0;
        while iy <= ny {
            let nt = cad_vox_node_idx(g, nx, iy, iz);
            store64(F + (nt * 3 + 2) * 8, fz_node);
            iy = iy + 1;
        }
        iz = iz + 1;
    }
    let ke = cad_sim_alloc(576 * 8);
    let comp_ptr = cad_sim_alloc(8);
    cad_sfea_build_ke(nu, ke);
    let iters = cad_sfea_solve(g, ke, E, fixed, F, u, 2000, cad_f64_pow10(-6), 1, cad_f64_pow10(-6), comp_ptr);
    m_assert(iters > 0, "solid FEA PCG converged");
    let sum = cad_sim_alloc(48);
    cad_sfea_stress(g, E, nu, sy, u, 0, sum);
    // Compare tip deflection vs Timoshenko: P*L^3/(3EI) + P*L/(5/6 * G * A)
    let L = f64_from_i64(160);
    let b = f64_from_i64(40);
    let A = f64_mul(b, b);
    let I = f64_div(f64_mul(b, cad_f64_pow3(b)), f64_from_i64(12));
    let G = f64_div(E, f64_mul(cad_f64_two(), f64_add(cad_f64_one(), nu)));
    let d_bend = f64_div(f64_mul(f64_from_i64(1000), cad_f64_pow3(L)), f64_mul(f64_from_i64(3), f64_mul(E, I)));
    let d_shear = f64_div(f64_mul(f64_from_i64(1000), L), f64_mul(cad_f64_frac(5, 6), f64_mul(G, A)));
    let d_ref = f64_add(d_bend, d_shear);
    let d_got = load64(sum + 0);
    let ratio = f64_div(d_got, d_ref);
    // Linear H8 with 4 elements through height is slightly stiffer (~0.75-1.05x).
    m_assert(f64_gt(ratio, cad_f64_frac(70, 100)) && f64_lt(ratio, cad_f64_frac(110, 100)), "solid FEA matches Timoshenko");
    m_assert(f64_gt(load64(sum + 8), cad_f64_one()), "solid FEA stress positive");
    cad_sim_free(fixed, ndof + 8); cad_sim_free(F, ndof * 8); cad_sim_free(u, ndof * 8);
    cad_sim_free(ke, 576 * 8); cad_sim_free(comp_ptr, 8); cad_sim_free(sum, 48);
    cad_vox_free(g);

    // 3. 3D SIMP Topology Optimization on 12 x 4 x 6 cantilever (vol_frac = 0.40, 14 iters).
    let tx = 12; let ty = 4; let tz = 6;
    let tg = cad_vox_new(tx, ty, tz, 0, 0, 0, f64_from_i64(10));
    cad_vox_fill_all(tg, cad_f64_frac(4, 10));
    // Keep-in support slab at x=0 and load tip at x=tx-1, bottom edge z=0.
    let lo = cad_sim_alloc(24); let hi = cad_sim_alloc(24);
    store64(lo + 0, 0); store64(lo + 8, 0); store64(lo + 16, 0);
    store64(hi + 0, f64_from_i64(10)); store64(hi + 8, f64_from_i64(40)); store64(hi + 16, f64_from_i64(60));
    cad_vox_tag_box(tg, lo, hi, 3); // keep_in + support
    store64(lo + 0, f64_from_i64(110)); store64(lo + 8, 0); store64(lo + 16, 0);
    store64(hi + 0, f64_from_i64(120)); store64(hi + 8, f64_from_i64(40)); store64(hi + 16, f64_from_i64(10));
    cad_vox_tag_box(tg, lo, hi, 5); // keep_in + load
    let tndof = (tx + 1) * (ty + 1) * (tz + 1) * 3;
    let tfixed = cad_sim_alloc(tndof + 8);
    let tF = cad_sim_alloc(tndof * 8);
    cad_sfea_bcs_from_roles(tg, tfixed, tF, 0, 0, f64_from_i64(-1000));
    let tres = cad_sim_alloc(48);
    m_assert(cad_topo_run(tg, E, nu, tfixed, tF, cad_f64_frac(45, 100), cad_f64_frac(15, 10), 14, tres), "topo run ok");
    m_assert(load64(tres + 0) == 1, "topo converged");
    m_assert(f64_lt(load64(tres + 16), load64(tres + 8)), "topo compliance strictly decreased");
    let vf_err = cad_f64_abs(f64_sub(load64(tres + 32), cad_f64_frac(45, 100)));
    m_assert(f64_lt(vf_err, cad_f64_frac(3, 100)), "topo vol fraction matched");
    let tmesh = cad_sim_alloc(32);
    m_assert(cad_vox_extract_mesh(tg, cad_f64_half(), tmesh), "topo extract mesh");
    m_assert(load64(tmesh + 24) >= 12, "topo mesh non-empty");
    cad_vox_free_mesh(tmesh);
    cad_sim_free(tmesh, 32); cad_sim_free(lo, 24); cad_sim_free(hi, 24);
    cad_sim_free(tfixed, tndof + 8); cad_sim_free(tF, tndof * 8); cad_sim_free(tres, 48);
    cad_sim_free(mesh, 32); cad_sim_free(srec, 200); cad_sim_free(stl, 16);
    cad_vox_free(tg);
    m_print(1, "PASS sim_solid_topo\n");
    return 0;
}
