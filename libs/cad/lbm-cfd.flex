// 3D D3Q19 Lattice-Boltzmann CFD with Smagorinsky LES turbulence,
// half-way bounce-back solid boundaries, and momentum-exchange drag/lift.
import "voxel.flex";
import "aero-metrics.flex";

// State struct (160 bytes):
//   +0   nx, +8 ny, +16 nz, +24 n_cells
//   +32  solid_u8 (n_cells bytes: 1=solid obstacle)
//   +40  f_a (19*n_cells*8 f64)
//   +48  f_b (19*n_cells*8 f64)
//   +56  u_inlet (f64 lattice units, default 0.06)
//   +64  nu_lb (f64 lattice kinematic viscosity)
//   +72  cs_smag (f64 Smagorinsky constant, default 0.14)
//   +80  wall_mode (i64: 0=slip_tunnel, 1=no_slip_channel, 2=moving_ground)
//   +88  fx_body (f64 optional body force for channel flow)
//   +96  af_vox (f64 projected solid cells in YZ plane)
//   +104 ex_ptr (19 i64), +112 ey_ptr, +120 ez_ptr, +128 opp_ptr, +136 w_ptr (19 f64)
//   +144 obs_x0 (i64), +152 obs_x1 (i64)

fn cad_lbm_tables_init(st) {
    let ex = cad_sim_alloc(19 * 8);
    let ey = cad_sim_alloc(19 * 8);
    let ez = cad_sim_alloc(19 * 8);
    let op = cad_sim_alloc(19 * 8);
    let w = cad_sim_alloc(19 * 8);
    if !ex || !ey || !ez || !op || !w { return 0; }
    let w0 = cad_f64_frac(1, 3);
    let ws = cad_f64_frac(1, 18);
    let wd = cad_f64_frac(1, 36);
    // 0: rest
    store64(ex + 0, 0); store64(ey + 0, 0); store64(ez + 0, 0); store64(op + 0, 0); store64(w + 0, w0);
    // 1..6: face neighbors
    store64(ex + 8, 1); store64(ey + 8, 0); store64(ez + 8, 0); store64(op + 8, 2); store64(w + 8, ws);
    store64(ex + 16, -1); store64(ey + 16, 0); store64(ez + 16, 0); store64(op + 16, 1); store64(w + 16, ws);
    store64(ex + 24, 0); store64(ey + 24, 1); store64(ez + 24, 0); store64(op + 24, 4); store64(w + 24, ws);
    store64(ex + 32, 0); store64(ey + 32, -1); store64(ez + 32, 0); store64(op + 32, 3); store64(w + 32, ws);
    store64(ex + 40, 0); store64(ey + 40, 0); store64(ez + 40, 1); store64(op + 40, 6); store64(w + 40, ws);
    store64(ex + 48, 0); store64(ey + 48, 0); store64(ez + 48, -1); store64(op + 48, 5); store64(w + 48, ws);
    // 7..18: edge diagonals
    store64(ex + 56, 1); store64(ey + 56, 1); store64(ez + 56, 0); store64(op + 56, 8); store64(w + 56, wd);
    store64(ex + 64, -1); store64(ey + 64, -1); store64(ez + 64, 0); store64(op + 64, 7); store64(w + 64, wd);
    store64(ex + 72, 1); store64(ey + 72, -1); store64(ez + 72, 0); store64(op + 72, 10); store64(w + 72, wd);
    store64(ex + 80, -1); store64(ey + 80, 1); store64(ez + 80, 0); store64(op + 80, 9); store64(w + 80, wd);
    store64(ex + 88, 1); store64(ey + 88, 0); store64(ez + 88, 1); store64(op + 88, 12); store64(w + 88, wd);
    store64(ex + 96, -1); store64(ey + 96, 0); store64(ez + 96, -1); store64(op + 96, 11); store64(w + 96, wd);
    store64(ex + 104, 1); store64(ey + 104, 0); store64(ez + 104, -1); store64(op + 104, 14); store64(w + 104, wd);
    store64(ex + 112, -1); store64(ey + 112, 0); store64(ez + 112, 1); store64(op + 112, 13); store64(w + 112, wd);
    store64(ex + 120, 0); store64(ey + 120, 1); store64(ez + 120, 1); store64(op + 120, 16); store64(w + 120, wd);
    store64(ex + 128, 0); store64(ey + 128, -1); store64(ez + 128, -1); store64(op + 128, 15); store64(w + 128, wd);
    store64(ex + 136, 0); store64(ey + 136, 1); store64(ez + 136, -1); store64(op + 136, 18); store64(w + 136, wd);
    store64(ex + 144, 0); store64(ey + 144, -1); store64(ez + 144, 1); store64(op + 144, 17); store64(w + 144, wd);
    store64(st + 104, ex); store64(st + 112, ey); store64(st + 120, ez);
    store64(st + 128, op); store64(st + 136, w);
    return 1;
}

fn cad_lbm_feq(wi, rho, ux, uy, uz, eix, eiy, eiz) {
    let eu = f64_add(f64_add(f64_mul(eix, ux), f64_mul(eiy, uy)), f64_mul(eiz, uz));
    let u2 = f64_add(f64_add(f64_mul(ux, ux), f64_mul(uy, uy)), f64_mul(uz, uz));
    let t1 = f64_mul(f64_from_i64(3), eu);
    let t2 = f64_mul(cad_f64_frac(9, 2), f64_mul(eu, eu));
    let t3 = f64_mul(cad_f64_frac(3, 2), u2);
    return f64_mul(f64_mul(wi, rho), f64_sub(f64_add(f64_add(cad_f64_one(), t1), t2), t3));
}

fn cad_lbm_init_eq(st, rho0, ux0, uy0, uz0) {
    let n = load64(st + 24);
    let fa = load64(st + 40);
    let fb = load64(st + 48);
    let ex = load64(st + 104); let ey = load64(st + 112); let ez = load64(st + 120);
    let w = load64(st + 136);
    let feq = cad_sim_alloc(19 * 8);
    let q = 0;
    while q < 19 {
        store64(feq + q * 8, cad_lbm_feq(load64(w + q * 8), rho0, ux0, uy0, uz0,
            f64_from_i64(load64(ex + q * 8)), f64_from_i64(load64(ey + q * 8)), f64_from_i64(load64(ez + q * 8))));
        q = q + 1;
    }
    let i = 0;
    while i < n {
        let base = i * 19;
        q = 0;
        while q < 19 {
            let v = load64(feq + q * 8);
            store64(fa + (base + q) * 8, v);
            store64(fb + (base + q) * 8, v);
            q = q + 1;
        }
        i = i + 1;
    }
    cad_sim_free(feq, 19 * 8);
    return 1;
}

fn cad_lbm_new(nx, ny, nz, u_inlet, nu_lb, wall_mode) {
    if nx < 6 || ny < 4 || nz < 4 { return 0; }
    let n = nx * ny * nz;
    let st = cad_sim_alloc(160);
    let solid = cad_sim_alloc(n + 8);
    let fa = cad_sim_alloc(n * 19 * 8);
    let fb = cad_sim_alloc(n * 19 * 8);
    if !st || !solid || !fa || !fb {
        cad_sim_free(solid, n + 8); cad_sim_free(fa, n * 19 * 8);
        cad_sim_free(fb, n * 19 * 8); cad_sim_free(st, 160);
        return 0;
    }
    store64(st + 0, nx); store64(st + 8, ny); store64(st + 16, nz); store64(st + 24, n);
    store64(st + 32, solid); store64(st + 40, fa); store64(st + 48, fb);
    store64(st + 56, u_inlet); store64(st + 64, nu_lb);
    store64(st + 72, cad_f64_frac(14, 100)); // Cs = 0.14
    store64(st + 80, wall_mode);
    store64(st + 88, 0);
    store64(st + 96, 0);
    store64(st + 144, nx / 3); store64(st + 152, nx / 2);
    cad_lbm_tables_init(st);
    cad_lbm_init_eq(st, cad_f64_one(), u_inlet, 0, 0);
    return st;
}

fn cad_lbm_free(st) {
    if !st { return 0; }
    let n = load64(st + 24);
    cad_sim_free(load64(st + 32), n + 8);
    cad_sim_free(load64(st + 40), n * 19 * 8);
    cad_sim_free(load64(st + 48), n * 19 * 8);
    cad_sim_free(load64(st + 104), 19 * 8);
    cad_sim_free(load64(st + 112), 19 * 8);
    cad_sim_free(load64(st + 120), 19 * 8);
    cad_sim_free(load64(st + 128), 19 * 8);
    cad_sim_free(load64(st + 136), 19 * 8);
    cad_sim_free(st, 160);
    return 0;
}

fn cad_lbm_recompute_af(st) {
    let nx = load64(st + 0); let ny = load64(st + 8); let nz = load64(st + 16);
    let solid = load64(st + 32);
    let af = 0; let xmin = nx; let xmax = 0;
    let iz = 0;
    while iz < nz {
        let iy = 0;
        while iy < ny {
            let hit = 0;
            let ix = 0;
            while ix < nx {
                if load8(solid + (iz * ny + iy) * nx + ix) {
                    hit = 1;
                    if ix < xmin { xmin = ix; }
                    if ix > xmax { xmax = ix; }
                }
                ix = ix + 1;
            }
            if hit { af = af + 1; }
            iy = iy + 1;
        }
        iz = iz + 1;
    }
    store64(st + 96, f64_from_i64(af));
    if xmin <= xmax { store64(st + 144, xmin); store64(st + 152, xmax); }
    return af;
}

// Build virtual wind tunnel around a closed triangle mesh.
fn cad_lbm_from_mesh(verts_f64, nverts, tris_i64, ntris, nx, ny, nz, speed_ms, nu_air) {
    let bb = cad_sim_alloc(48);
    if !cad_vox_mesh_bounds(verts_f64, nverts, bb) { cad_sim_free(bb, 48); return 0; }
    let dx = f64_sub(load64(bb + 24), load64(bb + 0));
    let dy = f64_sub(load64(bb + 32), load64(bb + 8));
    let dz = f64_sub(load64(bb + 40), load64(bb + 16));
    let cx = f64_mul(f64_add(load64(bb + 0), load64(bb + 24)), cad_f64_half());
    let cy = f64_mul(f64_add(load64(bb + 8), load64(bb + 32)), cad_f64_half());
    // Reserve upstream 0.25*nx, body ~0.30*nx, downstream 0.45*nx; sides/top clear.
    let hx = f64_div(dx, f64_mul(f64_from_i64(nx), cad_f64_frac(30, 100)));
    let hy = f64_div(dy, f64_mul(f64_from_i64(ny), cad_f64_frac(45, 100)));
    let hz = f64_div(dz, f64_mul(f64_from_i64(nz), cad_f64_frac(50, 100)));
    let h = cad_f64_max(hx, cad_f64_max(hy, hz));
    if !f64_gt(h, 0) { cad_sim_free(bb, 48); return 0; }
    let ox = f64_sub(cx, f64_mul(f64_from_i64(nx), f64_mul(h, cad_f64_frac(40, 100))));
    let oy = f64_sub(cy, f64_mul(f64_from_i64(ny), f64_mul(h, cad_f64_half())));
    // Keep 1 cell ground clearance under obstacle bottom.
    let oz = f64_sub(load64(bb + 16), h);
    let vg = cad_vox_new(nx, ny, nz, ox, oy, oz, h);
    if !vg { cad_sim_free(bb, 48); return 0; }
    cad_vox_fill_from_mesh(vg, verts_f64, nverts, tris_i64, ntris);
    let u_lb = cad_f64_frac(6, 100);
    let L_m = f64_mul(dx, cad_f64_pow10(-3));
    let Re = f64_div(f64_mul(speed_ms, L_m), cad_f64_max(nu_air, cad_f64_pow10(-9)));
    let L_vox = f64_div(dx, h);
    let nu_lb = cad_f64_clamp(f64_div(f64_mul(u_lb, L_vox), cad_f64_max(Re, cad_f64_one())),
                              cad_f64_frac(5, 1000), cad_f64_frac(15, 100));
    let st = cad_lbm_new(nx, ny, nz, u_lb, nu_lb, 0);
    let n = nx * ny * nz;
    let occ = load64(vg + 56);
    let solid = load64(st + 32);
    let i = 0;
    while i < n { store8(solid + i, load8(occ + i)); i = i + 1; }
    cad_vox_free(vg);
    cad_sim_free(bb, 48);
    cad_lbm_recompute_af(st);
    return st;
}

// Execute one collide + stream + bounce-back + BC step. Accumulates [Fx, Fy, Fz] lattice force on solid.
fn cad_lbm_step(st, out_forces3) {
    let nx = load64(st + 0); let ny = load64(st + 8); let nz = load64(st + 16);
    let solid = load64(st + 32);
    let fa = load64(st + 40); let fb = load64(st + 48);
    let ex = load64(st + 104); let ey = load64(st + 112); let ez = load64(st + 120);
    let op = load64(st + 128); let w = load64(st + 136);
    let u_in = load64(st + 56);
    let tau0 = f64_add(f64_mul(f64_from_i64(3), load64(st + 64)), cad_f64_half());
    let cs = load64(st + 72);
    let smag_coef = f64_mul(f64_mul(f64_from_i64(18), f64_sqrt(cad_f64_two())), f64_mul(cs, cs));
    let wall_mode = load64(st + 80);
    let fx_body = load64(st + 88);
    let use_body = f64_gt(cad_f64_abs(fx_body), 0);
    let Fx = 0; let Fy = 0; let Fz = 0;
    let fpop = cad_sim_alloc(19 * 8);
    let feq = cad_sim_alloc(19 * 8);
    let tau_lo = cad_f64_frac(51, 100);
    let tau_hi = f64_from_i64(20);
    let three = f64_from_i64(3);
    let two = cad_f64_two();
    let half = cad_f64_half();

    let iz = 0;
    while iz < nz {
        let iy = 0;
        while iy < ny {
            let ix = 0;
            while ix < nx {
                let id = (iz * ny + iy) * nx + ix;
                if !load8(solid + id) {
                    let base = id * 19;
                    let rho = 0; let mx = 0; let my = 0; let mz = 0;
                    let q = 0;
                    while q < 19 {
                        let fv = load64(fa + (base + q) * 8);
                        store64(fpop + q * 8, fv);
                        rho = f64_add(rho, fv);
                        let dx = load64(ex + q * 8);
                        let dy = load64(ey + q * 8);
                        let dz = load64(ez + q * 8);
                        if dx == 1 { mx = f64_add(mx, fv); } else if dx == -1 { mx = f64_sub(mx, fv); }
                        if dy == 1 { my = f64_add(my, fv); } else if dy == -1 { my = f64_sub(my, fv); }
                        if dz == 1 { mz = f64_add(mz, fv); } else if dz == -1 { mz = f64_sub(mz, fv); }
                        q = q + 1;
                    }
                    if !f64_gt(rho, cad_f64_frac(1, 10)) { rho = cad_f64_one(); }
                    let inv_rho = f64_div(cad_f64_one(), rho);
                    let ux = f64_mul(mx, inv_rho);
                    let uy = f64_mul(my, inv_rho);
                    let uz = f64_mul(mz, inv_rho);
                    // Clamp velocity magnitude to keep Ma safe.
                    let umag = f64_sqrt(f64_add(f64_add(f64_mul(ux, ux), f64_mul(uy, uy)), f64_mul(uz, uz)));
                    let umax = cad_f64_frac(25, 100);
                    if f64_gt(umag, umax) {
                        let sc = f64_div(umax, umag);
                        ux = f64_mul(ux, sc); uy = f64_mul(uy, sc); uz = f64_mul(uz, sc);
                    }
                    // Equilibrium + Smagorinsky non-equilibrium stress tensor norm.
                    let qxx = 0; let qyy = 0; let qzz = 0;
                    let qxy = 0; let qxz = 0; let qyz = 0;
                    q = 0;
                    while q < 19 {
                        let eix = f64_from_i64(load64(ex + q * 8));
                        let eiy = f64_from_i64(load64(ey + q * 8));
                        let eiz = f64_from_i64(load64(ez + q * 8));
                        let fq = cad_lbm_feq(load64(w + q * 8), rho, ux, uy, uz, eix, eiy, eiz);
                        store64(feq + q * 8, fq);
                        let ne = f64_sub(load64(fpop + q * 8), fq);
                        qxx = f64_add(qxx, f64_mul(f64_mul(eix, eix), ne));
                        qyy = f64_add(qyy, f64_mul(f64_mul(eiy, eiy), ne));
                        qzz = f64_add(qzz, f64_mul(f64_mul(eiz, eiz), ne));
                        qxy = f64_add(qxy, f64_mul(f64_mul(eix, eiy), ne));
                        qxz = f64_add(qxz, f64_mul(f64_mul(eix, eiz), ne));
                        qyz = f64_add(qyz, f64_mul(f64_mul(eiy, eiz), ne));
                        q = q + 1;
                    }
                    let Q2 = f64_add(f64_add(f64_mul(qxx, qxx), f64_add(f64_mul(qyy, qyy), f64_mul(qzz, qzz))),
                                     f64_mul(two, f64_add(f64_mul(qxy, qxy), f64_add(f64_mul(qxz, qxz), f64_mul(qyz, qyz)))));
                    let tau_eff = tau0;
                    if f64_gt(cs, 0) && f64_gt(Q2, 0) {
                        let disc = f64_add(f64_mul(tau0, tau0), f64_mul(f64_mul(smag_coef, f64_sqrt(Q2)), inv_rho));
                        tau_eff = f64_mul(half, f64_add(tau0, f64_sqrt(disc)));
                    }
                    tau_eff = cad_f64_clamp(tau_eff, tau_lo, tau_hi);
                    let omega = f64_div(cad_f64_one(), tau_eff);

                    // Collide + stream.
                    q = 0;
                    while q < 19 {
                        let f_post = f64_sub(load64(fpop + q * 8), f64_mul(omega, f64_sub(load64(fpop + q * 8), load64(feq + q * 8))));
                        let dx = load64(ex + q * 8);
                        let dy = load64(ey + q * 8);
                        let dz = load64(ez + q * 8);
                        if use_body && dx != 0 {
                            f_post = f64_add(f_post, f64_mul(f64_mul(three, load64(w + q * 8)), f64_mul(f64_from_i64(dx), fx_body)));
                        }
                        let jx = ix + dx; let jy = iy + dy; let jz = iz + dz;
                        let oq = load64(op + q * 8);
                        if wall_mode == 1 && (jx < 0 || jx >= nx) {
                            // Periodic X for analytical Poiseuille channel flow.
                            if jx < 0 { jx = nx - 1; } else { jx = 0; }
                        }
                        if jx >= 0 && jx < nx && jy >= 0 && jy < ny && jz >= 0 && jz < nz {
                            let nid = (jz * ny + jy) * nx + jx;
                            if load8(solid + nid) {
                                // Half-way bounce-back + momentum exchange force on solid.
                                store64(fb + (base + oq) * 8, f_post);
                                let f2 = f64_mul(two, f_post);
                                if dx == 1 { Fx = f64_add(Fx, f2); } else if dx == -1 { Fx = f64_sub(Fx, f2); }
                                if dy == 1 { Fy = f64_add(Fy, f2); } else if dy == -1 { Fy = f64_sub(Fy, f2); }
                                if dz == 1 { Fz = f64_add(Fz, f2); } else if dz == -1 { Fz = f64_sub(Fz, f2); }
                            } else {
                                store64(fb + (nid * 19 + q) * 8, f_post);
                            }
                        } else if wall_mode == 1 {
                            // No-slip channel walls (bounce back at y/z boundaries).
                            store64(fb + (base + oq) * 8, f_post);
                        } else {
                            // Tunnel outer boundary: exact specular free-slip reflection on Y/Z walls.
                            // Reflect only the velocity components pointing outside the domain.
                            let rdx = dx; let rdy = dy; let rdz = dz;
                            if jy < 0 || jy >= ny { rdy = -dy; }
                            if jz < 0 || jz >= nz { rdz = -dz; }
                            let tx = jx; if tx < 0 || tx >= nx { tx = ix; }
                            let ty = jy; if ty < 0 { ty = 0; } else if ty >= ny { ty = ny - 1; }
                            let tz = jz; if tz < 0 { tz = 0; } else if tz >= nz { tz = nz - 1; }
                            let tid = (tz * ny + ty) * nx + tx;
                            if load8(solid + tid) || jx < 0 || jx >= nx {
                                store64(fb + (base + oq) * 8, f_post);
                            } else {
                                // Find matching reflected direction index rq.
                                let rq = oq;
                                let m = 1;
                                while m < 19 {
                                    if load64(ex + m * 8) == rdx && load64(ey + m * 8) == rdy && load64(ez + m * 8) == rdz {
                                        rq = m;
                                        m = 19;
                                    } else {
                                        m = m + 1;
                                    }
                                }
                                store64(fb + (tid * 19 + rq) * 8, f_post);
                            }
                        }
                        q = q + 1;
                    }
                }
                ix = ix + 1;
            }
            iy = iy + 1;
        }
        iz = iz + 1;
    }

    if wall_mode != 1 {
        // Inlet x=0: equilibrium fixed velocity (u_in, 0, 0).
        let inlet_eq = cad_sim_alloc(19 * 8);
        let q = 0;
        while q < 19 {
            store64(inlet_eq + q * 8, cad_lbm_feq(load64(w + q * 8), cad_f64_one(), u_in, 0, 0,
                f64_from_i64(load64(ex + q * 8)), f64_from_i64(load64(ey + q * 8)), f64_from_i64(load64(ez + q * 8))));
            q = q + 1;
        }
        iz = 0;
        while iz < nz {
            let iy = 0;
            while iy < ny {
                let id_in = (iz * ny + iy) * nx;
                let id_out = id_in + (nx - 1);
                let id_out_m1 = id_out - 1;
                q = 0;
                while q < 19 {
                    if !load8(solid + id_in) { store64(fb + (id_in * 19 + q) * 8, load64(inlet_eq + q * 8)); }
                    if !load8(solid + id_out) { store64(fb + (id_out * 19 + q) * 8, load64(fb + (id_out_m1 * 19 + q) * 8)); }
                    q = q + 1;
                }
                iy = iy + 1;
            }
            iz = iz + 1;
        }
        cad_sim_free(inlet_eq, 19 * 8);
    }
    cad_sim_free(fpop, 19 * 8);
    cad_sim_free(feq, 19 * 8);
    // Swap double buffers.
    store64(st + 40, fb);
    store64(st + 48, fa);
    if out_forces3 {
        store64(out_forces3 + 0, Fx);
        store64(out_forces3 + 8, Fy);
        store64(out_forces3 + 16, Fz);
    }
    return 1;
}

// Measure velocity magnitude at (ix, iy, iz) -> out_u3 [ux, uy, uz], returns rho.
fn cad_lbm_sample(st, ix, iy, iz, out_u3) {
    let nx = load64(st + 0); let ny = load64(st + 8);
    let fa = load64(st + 40);
    let ex = load64(st + 104); let ey = load64(st + 112); let ez = load64(st + 120);
    let base = ((iz * ny + iy) * nx + ix) * 19;
    let rho = 0; let mx = 0; let my = 0; let mz = 0;
    let q = 0;
    while q < 19 {
        let fv = load64(fa + (base + q) * 8);
        rho = f64_add(rho, fv);
        let dx = load64(ex + q * 8); let dy = load64(ey + q * 8); let dz = load64(ez + q * 8);
        if dx == 1 { mx = f64_add(mx, fv); } else if dx == -1 { mx = f64_sub(mx, fv); }
        if dy == 1 { my = f64_add(my, fv); } else if dy == -1 { my = f64_sub(my, fv); }
        if dz == 1 { mz = f64_add(mz, fv); } else if dz == -1 { mz = f64_sub(mz, fv); }
        q = q + 1;
    }
    if out_u3 && f64_gt(rho, 0) {
        let inv = f64_div(cad_f64_one(), rho);
        store64(out_u3 + 0, f64_mul(mx, inv));
        store64(out_u3 + 8, f64_mul(my, inv));
        store64(out_u3 + 16, f64_mul(mz, inv));
    }
    return rho;
}

// Compute total fluid mass (sum of rho over all fluid cells).
fn cad_lbm_total_mass(st) {
    let n = load64(st + 24);
    let solid = load64(st + 32);
    let fa = load64(st + 40);
    let sum = 0;
    let i = 0;
    while i < n {
        if !load8(solid + i) {
            let base = i * 19;
            let q = 0;
            while q < 19 { sum = f64_add(sum, load64(fa + (base + q) * 8)); q = q + 1; }
        }
        i = i + 1;
    }
    return sum;
}

// Run simulation and compute Cd, Cl, drag/lift (N), mass drift, wake deficit.
// out_res (64 bytes): [Cd, Cl, drag_N, lift_N, mass_err_rel, wake_deficit, mean_fx_lb, converged(i64)]
fn cad_lbm_run(st, steps, avg_window, frontal_area_m2, speed_ms, rho_air, out_res) {
    let z = 0;
    while z < 64 { store64(out_res + z, 0); z = z + 8; }
    if steps < 1 { return 0; }
    if avg_window < 1 || avg_window > steps { avg_window = steps / 3; if avg_window < 1 { avg_window = 1; } }
    let m0 = cad_lbm_total_mass(st);
    let f3 = cad_sim_alloc(24);
    let fx_sum = 0; let fz_sum = 0; let cnt = 0;
    let start_avg = steps - avg_window;
    let s = 0;
    let finite_ok = 1;
    while s < steps && finite_ok {
        cad_lbm_step(st, f3);
        let fx = load64(f3); let fz = load64(f3 + 16);
        if !f64_is_finite(fx) || !f64_is_finite(fz) { finite_ok = 0; }
        else if s >= start_avg {
            fx_sum = f64_add(fx_sum, fx);
            fz_sum = f64_add(fz_sum, fz);
            cnt = cnt + 1;
        }
        s = s + 1;
    }
    let m1 = cad_lbm_total_mass(st);
    cad_sim_free(f3, 24);
    if !finite_ok || cnt == 0 { return 0; }
    let fx_avg = f64_div(fx_sum, f64_from_i64(cnt));
    let fz_avg = f64_div(fz_sum, f64_from_i64(cnt));
    let u_in = load64(st + 56);
    let af_vox = load64(st + 96);
    let q_lb = f64_mul(cad_f64_half(), f64_mul(u_in, f64_mul(u_in, af_vox)));
    let cd = 0; let cl = 0;
    if f64_gt(q_lb, 0) {
        cd = f64_div(fx_avg, q_lb);
        cl = f64_div(fz_avg, q_lb);
    }
    let q_phys = f64_mul(cad_f64_half(), f64_mul(rho_air, f64_mul(speed_ms, f64_mul(speed_ms, frontal_area_m2))));
    let drag_N = f64_mul(cd, q_phys);
    let lift_N = f64_mul(cl, q_phys);
    let mass_err = 0;
    if f64_gt(m0, 0) { mass_err = f64_div(cad_f64_abs(f64_sub(m1, m0)), m0); }
    // Sample wake deficit 2 cells downstream of obstacle center.
    let nx = load64(st + 0); let ny = load64(st + 8); let nz = load64(st + 16);
    let wx = load64(st + 152) + 2;
    if wx >= nx - 1 { wx = nx - 2; }
    let u3 = cad_sim_alloc(24);
    cad_lbm_sample(st, wx, ny / 2, nz / 2, u3);
    let wake_def = f64_div(f64_sub(u_in, load64(u3)), cad_f64_max(u_in, cad_f64_pow10(-9)));
    cad_sim_free(u3, 24);
    store64(out_res + 0, cd);
    store64(out_res + 8, cl);
    store64(out_res + 16, drag_N);
    store64(out_res + 24, lift_N);
    store64(out_res + 32, mass_err);
    store64(out_res + 40, wake_def);
    store64(out_res + 48, fx_avg);
    store64(out_res + 56, 1);
    return 1;
}
