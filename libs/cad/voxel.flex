// 3D isotropic voxelizer (Z-column raycast parity), region tagging, and
// watertight surface mesh extraction + binary STL writer.
import "linalg.flex";

// Voxel grid struct (96 bytes):
//   +0   nx, +8 ny, +16 nz (i64)
//   +24  ox, +32 oy, +40 oz (f64 mm, corner of voxel (0,0,0))
//   +48  h_mm (f64, isotropic cube edge length)
//   +56  occ_u8 (N bytes: 0=void, 1=design domain solid)
//   +64  role_u8 (N bytes: bit 0=keep_in, bit 1=support, bit 2=load)
//   +72  rho_f64 (N*8 f64: density [0..1] or scalar field)
//   +80  n_cells (nx*ny*nz)
//   +88  reserved

fn cad_vox_idx(g, ix, iy, iz) {
    let nx = load64(g + 0);
    let ny = load64(g + 8);
    return (iz * ny + iy) * nx + ix;
}

fn cad_vox_node_idx(g, ix, iy, iz) {
    let nx1 = load64(g + 0) + 1;
    let ny1 = load64(g + 8) + 1;
    return (iz * ny1 + iy) * nx1 + ix;
}

fn cad_vox_new(nx, ny, nz, ox, oy, oz, h_mm) {
    if nx < 1 || ny < 1 || nz < 1 || !f64_gt(h_mm, 0) { return 0; }
    let n = nx * ny * nz;
    let g = cad_sim_alloc(96);
    let occ = cad_sim_alloc(n + 8);
    let role = cad_sim_alloc(n + 8);
    let rho = cad_sim_alloc(n * 8);
    if !g || !occ || !role || !rho {
        cad_sim_free(occ, n + 8);
        cad_sim_free(role, n + 8);
        cad_sim_free(rho, n * 8);
        cad_sim_free(g, 96);
        return 0;
    }
    store64(g + 0, nx); store64(g + 8, ny); store64(g + 16, nz);
    store64(g + 24, ox); store64(g + 32, oy); store64(g + 40, oz);
    store64(g + 48, h_mm);
    store64(g + 56, occ); store64(g + 64, role); store64(g + 72, rho);
    store64(g + 80, n);
    return g;
}

fn cad_vox_free(g) {
    if !g { return 0; }
    let n = load64(g + 80);
    cad_sim_free(load64(g + 56), n + 8);
    cad_sim_free(load64(g + 64), n + 8);
    cad_sim_free(load64(g + 72), n * 8);
    cad_sim_free(g, 96);
    return 0;
}

fn cad_vox_fill_all(g, val_rho) {
    let n = load64(g + 80);
    let occ = load64(g + 56);
    let rho = load64(g + 72);
    let i = 0;
    while i < n {
        store8(occ + i, 1);
        store64(rho + i * 8, val_rho);
        i = i + 1;
    }
    return n;
}

// Compute triangle mesh AABB in f64 mm. out_bb = [minx, miny, minz, maxx, maxy, maxz].
fn cad_vox_mesh_bounds(verts_f64, nverts, out_bb) {
    if !verts_f64 || nverts < 1 { return 0; }
    let minx = load64(verts_f64); let miny = load64(verts_f64 + 8); let minz = load64(verts_f64 + 16);
    let maxx = minx; let maxy = miny; let maxz = minz;
    let i = 1;
    while i < nverts {
        let p = verts_f64 + i * 24;
        let x = load64(p); let y = load64(p + 8); let z = load64(p + 16);
        if f64_lt(x, minx) { minx = x; } if f64_gt(x, maxx) { maxx = x; }
        if f64_lt(y, miny) { miny = y; } if f64_gt(y, maxy) { maxy = y; }
        if f64_lt(z, minz) { minz = z; } if f64_gt(z, maxz) { maxz = z; }
        i = i + 1;
    }
    store64(out_bb + 0, minx); store64(out_bb + 8, miny); store64(out_bb + 16, minz);
    store64(out_bb + 24, maxx); store64(out_bb + 32, maxy); store64(out_bb + 40, maxz);
    return 1;
}

// Sort small f64 array ascending (insertion sort).
fn cad_vox_sort_f64(arr, count) {
    let i = 1;
    while i < count {
        let key = load64(arr + i * 8);
        let j = i - 1;
        let moving = 1;
        while j >= 0 && moving {
            if f64_gt(load64(arr + j * 8), key) {
                store64(arr + (j + 1) * 8, load64(arr + j * 8));
                j = j - 1;
            } else {
                moving = 0;
            }
        }
        store64(arr + (j + 1) * 8, key);
        i = i + 1;
    }
    return 1;
}

// Voxelize a closed triangle mesh onto an isotropic cube grid fitting the mesh AABB.
// target_max_res applies to the longest mesh axis (or uses explicit nx,ny,nz if pad_cells == -1).
fn cad_vox_fill_from_mesh(g, verts_f64, nverts, tris_i64, ntris) {
    let nx = load64(g + 0); let ny = load64(g + 8); let nz = load64(g + 16);
    let ox = load64(g + 24); let oy = load64(g + 32); let oz = load64(g + 40);
    let h = load64(g + 48);
    let occ = load64(g + 56);
    let rho = load64(g + 72);
    // Precompute per-triangle XY AABBs for fast rejection.
    let tri_bb = cad_sim_alloc(ntris * 32);
    if !tri_bb { return 0; }
    let t = 0;
    while t < ntris {
        let ia = load64(tris_i64 + (t * 3 + 0) * 8);
        let ib = load64(tris_i64 + (t * 3 + 1) * 8);
        let ic = load64(tris_i64 + (t * 3 + 2) * 8);
        let pa = verts_f64 + ia * 24;
        let pb = verts_f64 + ib * 24;
        let pc = verts_f64 + ic * 24;
        let x0 = cad_f64_min(load64(pa), cad_f64_min(load64(pb), load64(pc)));
        let x1 = cad_f64_max(load64(pa), cad_f64_max(load64(pb), load64(pc)));
        let y0 = cad_f64_min(load64(pa + 8), cad_f64_min(load64(pb + 8), load64(pc + 8)));
        let y1 = cad_f64_max(load64(pa + 8), cad_f64_max(load64(pb + 8), load64(pc + 8)));
        store64(tri_bb + t * 32 + 0, x0);
        store64(tri_bb + t * 32 + 8, x1);
        store64(tri_bb + t * 32 + 16, y0);
        store64(tri_bb + t * 32 + 24, y1);
        t = t + 1;
    }
    let max_hits = 256;
    let hits = cad_sim_alloc(max_hits * 8);
    let half = cad_f64_half();
    let jx = f64_mul(h, cad_f64_frac(137, 100000000));
    let jy = f64_mul(h, cad_f64_frac(293, 100000000));
    let eps = cad_f64_pow10(-12);
    let solid_count = 0;
    let one = cad_f64_one();
    let iy = 0;
    while iy < ny {
        let cy = f64_add(f64_add(oy, f64_mul(f64_add(f64_from_i64(iy), half), h)), jy);
        let ix = 0;
        while ix < nx {
            let cx = f64_add(f64_add(ox, f64_mul(f64_add(f64_from_i64(ix), half), h)), jx);
            let nh = 0;
            t = 0;
            while t < ntris && nh < max_hits {
                let bb = tri_bb + t * 32;
                if f64_ge(cx, load64(bb + 0)) && f64_le(cx, load64(bb + 8))
                    && f64_ge(cy, load64(bb + 16)) && f64_le(cy, load64(bb + 24)) {
                    let pa = verts_f64 + load64(tris_i64 + (t * 3 + 0) * 8) * 24;
                    let pb = verts_f64 + load64(tris_i64 + (t * 3 + 1) * 8) * 24;
                    let pc = verts_f64 + load64(tris_i64 + (t * 3 + 2) * 8) * 24;
                    let ax = load64(pa); let ay = load64(pa + 8); let az = load64(pa + 16);
                    let bx = load64(pb); let by = load64(pb + 8); let bz = load64(pb + 16);
                    let cxp = load64(pc); let cyp = load64(pc + 8); let czp = load64(pc + 16);
                    let den = f64_sub(f64_mul(f64_sub(by, cyp), f64_sub(ax, cxp)),
                                      f64_mul(f64_sub(bx, cxp), f64_sub(ay, cyp)));
                    if f64_gt(cad_f64_abs(den), eps) {
                        let w0 = f64_div(f64_sub(f64_mul(f64_sub(by, cyp), f64_sub(cx, cxp)),
                                                 f64_mul(f64_sub(bx, cxp), f64_sub(cy, cyp))), den);
                        let w1 = f64_div(f64_sub(f64_mul(f64_sub(cyp, ay), f64_sub(cx, cxp)),
                                                 f64_mul(f64_sub(cxp, ax), f64_sub(cy, cyp))), den);
                        let w2 = f64_sub(f64_sub(one, w0), w1);
                        if !f64_lt(w0, 0) && !f64_lt(w1, 0) && !f64_lt(w2, 0) {
                            let zh = f64_add(f64_add(f64_mul(w0, az), f64_mul(w1, bz)), f64_mul(w2, czp));
                            store64(hits + nh * 8, zh);
                            nh = nh + 1;
                        }
                    }
                }
                t = t + 1;
            }
            if nh >= 2 {
                cad_vox_sort_f64(hits, nh);
                let p = 0;
                while p + 1 < nh {
                    let z_lo = load64(hits + p * 8);
                    let z_hi = load64(hits + (p + 1) * 8);
                    let iz = 0;
                    while iz < nz {
                        let cz = f64_add(oz, f64_mul(f64_add(f64_from_i64(iz), half), h));
                        if f64_ge(cz, z_lo) && f64_le(cz, z_hi) {
                            let id = cad_vox_idx(g, ix, iy, iz);
                            if !load8(occ + id) {
                                store8(occ + id, 1);
                                store64(rho + id * 8, one);
                                solid_count = solid_count + 1;
                            }
                        }
                        iz = iz + 1;
                    }
                    p = p + 2;
                }
            }
            ix = ix + 1;
        }
        iy = iy + 1;
    }
    cad_sim_free(hits, max_hits * 8);
    cad_sim_free(tri_bb, ntris * 32);
    return solid_count;
}

// Create isotropic voxel grid fitted to mesh AABB with `max_res` cells along longest axis.
fn cad_vox_from_triangles(verts_f64, nverts, tris_i64, ntris, max_res, pad_cells) {
    if max_res < 2 || !verts_f64 || !tris_i64 || nverts < 3 || ntris < 4 { return 0; }
    let bb = cad_sim_alloc(48);
    cad_vox_mesh_bounds(verts_f64, nverts, bb);
    let dx = f64_sub(load64(bb + 24), load64(bb + 0));
    let dy = f64_sub(load64(bb + 32), load64(bb + 8));
    let dz = f64_sub(load64(bb + 40), load64(bb + 16));
    let dmax = cad_f64_max(dx, cad_f64_max(dy, dz));
    if !f64_gt(dmax, 0) { cad_sim_free(bb, 48); return 0; }
    let h = f64_div(dmax, f64_from_i64(max_res));
    let nx = f64_to_i64_round(f64_div(dx, h)); if nx < 1 { nx = 1; }
    let ny = f64_to_i64_round(f64_div(dy, h)); if ny < 1 { ny = 1; }
    let nz = f64_to_i64_round(f64_div(dz, h)); if nz < 1 { nz = 1; }
    // Ensure full coverage with slight margin if rounded down.
    while f64_lt(f64_mul(f64_from_i64(nx), h), dx) { nx = nx + 1; }
    while f64_lt(f64_mul(f64_from_i64(ny), h), dy) { ny = ny + 1; }
    while f64_lt(f64_mul(f64_from_i64(nz), h), dz) { nz = nz + 1; }
    nx = nx + 2 * pad_cells;
    ny = ny + 2 * pad_cells;
    nz = nz + 2 * pad_cells;
    let pad_mm = f64_mul(f64_from_i64(pad_cells), h);
    let ox = f64_sub(load64(bb + 0), pad_mm);
    let oy = f64_sub(load64(bb + 8), pad_mm);
    let oz = f64_sub(load64(bb + 16), pad_mm);
    cad_sim_free(bb, 48);
    let g = cad_vox_new(nx, ny, nz, ox, oy, oz, h);
    if !g { return 0; }
    cad_vox_fill_from_mesh(g, verts_f64, nverts, tris_i64, ntris);
    return g;
}

// Tag voxels whose center lies inside [min3, max3] with role_bit (1=keep_in, 2=support, 4=load).
fn cad_vox_tag_box(g, min3, max3, role_bit) {
    let nx = load64(g + 0); let ny = load64(g + 8); let nz = load64(g + 16);
    let ox = load64(g + 24); let oy = load64(g + 32); let oz = load64(g + 40);
    let h = load64(g + 48); let half = cad_f64_half();
    let role = load64(g + 64); let occ = load64(g + 56); let rho = load64(g + 72);
    let count = 0;
    let iz = 0;
    while iz < nz {
        let cz = f64_add(oz, f64_mul(f64_add(f64_from_i64(iz), half), h));
        if f64_ge(cz, load64(min3 + 16)) && f64_le(cz, load64(max3 + 16)) {
            let iy = 0;
            while iy < ny {
                let cy = f64_add(oy, f64_mul(f64_add(f64_from_i64(iy), half), h));
                if f64_ge(cy, load64(min3 + 8)) && f64_le(cy, load64(max3 + 8)) {
                    let ix = 0;
                    while ix < nx {
                        let cx = f64_add(ox, f64_mul(f64_add(f64_from_i64(ix), half), h));
                        if f64_ge(cx, load64(min3)) && f64_le(cx, load64(max3)) {
                            let id = cad_vox_idx(g, ix, iy, iz);
                            store8(role + id, load8(role + id) | role_bit);
                            if role_bit & 1 {
                                store8(occ + id, 1);
                                store64(rho + id * 8, cad_f64_one());
                            }
                            count = count + 1;
                        }
                        ix = ix + 1;
                    }
                }
                iy = iy + 1;
            }
        }
        iz = iz + 1;
    }
    return count;
}

fn cad_vox_is_solid(g, ix, iy, iz, iso) {
    let nx = load64(g + 0); let ny = load64(g + 8); let nz = load64(g + 16);
    if ix < 0 || iy < 0 || iz < 0 || ix >= nx || iy >= ny || iz >= nz { return 0; }
    let id = cad_vox_idx(g, ix, iy, iz);
    if !load8(load64(g + 56) + id) { return 0; }
    return f64_ge(load64(load64(g + 72) + id * 8), iso);
}

fn cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix, iy, iz) {
    let ni = cad_vox_node_idx(g, ix, iy, iz);
    let existing = load64(vmap + ni * 8);
    if existing >= 0 { return existing; }
    let id = load64(nv_ptr);
    let h = load64(g + 48);
    store64(verts + id * 24 + 0, f64_add(load64(g + 24), f64_mul(f64_from_i64(ix), h)));
    store64(verts + id * 24 + 8, f64_add(load64(g + 32), f64_mul(f64_from_i64(iy), h)));
    store64(verts + id * 24 + 16, f64_add(load64(g + 40), f64_mul(f64_from_i64(iz), h)));
    store64(vmap + ni * 8, id);
    store64(nv_ptr, id + 1);
    return id;
}

fn cad_vox_emit_quad(tris, nt_ptr, a, b, c, d) {
    let nt = load64(nt_ptr);
    store64(tris + (nt * 3 + 0) * 8, a);
    store64(tris + (nt * 3 + 1) * 8, b);
    store64(tris + (nt * 3 + 2) * 8, c);
    nt = nt + 1;
    store64(tris + (nt * 3 + 0) * 8, a);
    store64(tris + (nt * 3 + 1) * 8, c);
    store64(tris + (nt * 3 + 2) * 8, d);
    store64(nt_ptr, nt + 1);
    return 1;
}

// Extract watertight outward-wound indexed triangle mesh from voxels with occ==1 && rho>=iso.
// out_mesh (32 bytes): [verts_f64_ptr, nverts, tris_i64_ptr, ntris]
fn cad_vox_extract_mesh(g, iso, out_mesh) {
    let nx = load64(g + 0); let ny = load64(g + 8); let nz = load64(g + 16);
    let nn = (nx + 1) * (ny + 1) * (nz + 1);
    let vmap = cad_sim_alloc(nn * 8);
    if !vmap { return 0; }
    let i = 0;
    while i < nn { store64(vmap + i * 8, -1); i = i + 1; }
    // Count exposed faces first so buffers are exact.
    let nfaces = 0;
    let iz = 0;
    while iz < nz {
        let iy = 0;
        while iy < ny {
            let ix = 0;
            while ix < nx {
                if cad_vox_is_solid(g, ix, iy, iz, iso) {
                    if !cad_vox_is_solid(g, ix - 1, iy, iz, iso) { nfaces = nfaces + 1; }
                    if !cad_vox_is_solid(g, ix + 1, iy, iz, iso) { nfaces = nfaces + 1; }
                    if !cad_vox_is_solid(g, ix, iy - 1, iz, iso) { nfaces = nfaces + 1; }
                    if !cad_vox_is_solid(g, ix, iy + 1, iz, iso) { nfaces = nfaces + 1; }
                    if !cad_vox_is_solid(g, ix, iy, iz - 1, iso) { nfaces = nfaces + 1; }
                    if !cad_vox_is_solid(g, ix, iy, iz + 1, iso) { nfaces = nfaces + 1; }
                }
                ix = ix + 1;
            }
            iy = iy + 1;
        }
        iz = iz + 1;
    }
    if nfaces < 6 {
        cad_sim_free(vmap, nn * 8);
        return 0;
    }
    let max_v = nn;
    let ntris = nfaces * 2;
    let verts = cad_sim_alloc(max_v * 24);
    let tris = cad_sim_alloc(ntris * 24);
    let nv_ptr = cad_sim_alloc(8);
    let nt_ptr = cad_sim_alloc(8);
    if !verts || !tris || !nv_ptr || !nt_ptr {
        cad_sim_free(vmap, nn * 8);
        cad_sim_free(verts, max_v * 24);
        cad_sim_free(tris, ntris * 24);
        cad_sim_free(nv_ptr, 8);
        cad_sim_free(nt_ptr, 8);
        return 0;
    }
    iz = 0;
    while iz < nz {
        let iy = 0;
        while iy < ny {
            let ix = 0;
            while ix < nx {
                if cad_vox_is_solid(g, ix, iy, iz, iso) {
                    if !cad_vox_is_solid(g, ix - 1, iy, iz, iso) {
                        let a = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix, iy, iz);
                        let b = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix, iy, iz + 1);
                        let c = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix, iy + 1, iz + 1);
                        let d = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix, iy + 1, iz);
                        cad_vox_emit_quad(tris, nt_ptr, a, b, c, d);
                    }
                    if !cad_vox_is_solid(g, ix + 1, iy, iz, iso) {
                        let a = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix + 1, iy, iz);
                        let b = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix + 1, iy + 1, iz);
                        let c = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix + 1, iy + 1, iz + 1);
                        let d = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix + 1, iy, iz + 1);
                        cad_vox_emit_quad(tris, nt_ptr, a, b, c, d);
                    }
                    if !cad_vox_is_solid(g, ix, iy - 1, iz, iso) {
                        let a = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix, iy, iz);
                        let b = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix + 1, iy, iz);
                        let c = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix + 1, iy, iz + 1);
                        let d = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix, iy, iz + 1);
                        cad_vox_emit_quad(tris, nt_ptr, a, b, c, d);
                    }
                    if !cad_vox_is_solid(g, ix, iy + 1, iz, iso) {
                        let a = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix, iy + 1, iz);
                        let b = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix, iy + 1, iz + 1);
                        let c = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix + 1, iy + 1, iz + 1);
                        let d = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix + 1, iy + 1, iz);
                        cad_vox_emit_quad(tris, nt_ptr, a, b, c, d);
                    }
                    if !cad_vox_is_solid(g, ix, iy, iz - 1, iso) {
                        let a = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix, iy, iz);
                        let b = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix, iy + 1, iz);
                        let c = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix + 1, iy + 1, iz);
                        let d = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix + 1, iy, iz);
                        cad_vox_emit_quad(tris, nt_ptr, a, b, c, d);
                    }
                    if !cad_vox_is_solid(g, ix, iy, iz + 1, iso) {
                        let a = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix, iy, iz + 1);
                        let b = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix + 1, iy, iz + 1);
                        let c = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix + 1, iy + 1, iz + 1);
                        let d = cad_vox_emit_vert(g, vmap, verts, nv_ptr, ix, iy + 1, iz + 1);
                        cad_vox_emit_quad(tris, nt_ptr, a, b, c, d);
                    }
                }
                ix = ix + 1;
            }
            iy = iy + 1;
        }
        iz = iz + 1;
    }
    let nv = load64(nv_ptr);
    let nt = load64(nt_ptr);
    // Shrink-copy vertex array so caller can free using nv*24 cleanly.
    let v_exact = cad_sim_alloc(nv * 24);
    if v_exact {
        let k = 0;
        while k < nv * 3 { store64(v_exact + k * 8, load64(verts + k * 8)); k = k + 1; }
        cad_sim_free(verts, max_v * 24);
        verts = v_exact;
    }
    cad_sim_free(vmap, nn * 8);
    cad_sim_free(nv_ptr, 8);
    cad_sim_free(nt_ptr, 8);
    store64(out_mesh + 0, verts);
    store64(out_mesh + 8, nv);
    store64(out_mesh + 16, tris);
    store64(out_mesh + 24, nt);
    return 1;
}

fn cad_vox_free_mesh(m) {
    if !m { return 0; }
    cad_sim_free(load64(m + 0), load64(m + 8) * 24);
    cad_sim_free(load64(m + 16), load64(m + 24) * 24);
    store64(m + 0, 0); store64(m + 8, 0); store64(m + 16, 0); store64(m + 24, 0);
    return 0;
}

// Write IEEE binary32 little-endian from f64 word (using portable bit pack via gpu_f32_pack).
fn cad_vox_put_f32_le(dst, v_f64) {
    let bits = gpu_f32_pack(v_f64);
    store8(dst + 0, bits & 255);
    store8(dst + 1, (bits >> 8) & 255);
    store8(dst + 2, (bits >> 16) & 255);
    store8(dst + 3, (bits >> 24) & 255);
    return 0;
}

// Serialize extracted mesh to binary STL buffer. out_desc = [ptr, byte_len].
fn cad_vox_mesh_to_stl(mesh, out_desc) {
    let verts = load64(mesh + 0);
    let tris = load64(mesh + 16);
    let nt = load64(mesh + 24);
    let bytes = 84 + nt * 50;
    let buf = cad_sim_alloc(bytes);
    if !buf { return 0; }
    store8(buf + 80, nt & 255);
    store8(buf + 81, (nt >> 8) & 255);
    store8(buf + 82, (nt >> 16) & 255);
    store8(buf + 83, (nt >> 24) & 255);
    let t = 0;
    while t < nt {
        let p = buf + 84 + t * 50;
        let pa = verts + load64(tris + (t * 3 + 0) * 8) * 24;
        let pb = verts + load64(tris + (t * 3 + 1) * 8) * 24;
        let pc = verts + load64(tris + (t * 3 + 2) * 8) * 24;
        let ux = f64_sub(load64(pb), load64(pa));
        let uy = f64_sub(load64(pb + 8), load64(pa + 8));
        let uz = f64_sub(load64(pb + 16), load64(pa + 16));
        let vx = f64_sub(load64(pc), load64(pa));
        let vy = f64_sub(load64(pc + 8), load64(pa + 8));
        let vz = f64_sub(load64(pc + 16), load64(pa + 16));
        let nx = f64_sub(f64_mul(uy, vz), f64_mul(uz, vy));
        let ny = f64_sub(f64_mul(uz, vx), f64_mul(ux, vz));
        let nz = f64_sub(f64_mul(ux, vy), f64_mul(uy, vx));
        let nl = f64_sqrt(f64_add(f64_add(f64_mul(nx, nx), f64_mul(ny, ny)), f64_mul(nz, nz)));
        if f64_gt(nl, 0) { nx = f64_div(nx, nl); ny = f64_div(ny, nl); nz = f64_div(nz, nl); }
        cad_vox_put_f32_le(p + 0, nx); cad_vox_put_f32_le(p + 4, ny); cad_vox_put_f32_le(p + 8, nz);
        cad_vox_put_f32_le(p + 12, load64(pa)); cad_vox_put_f32_le(p + 16, load64(pa + 8)); cad_vox_put_f32_le(p + 20, load64(pa + 16));
        cad_vox_put_f32_le(p + 24, load64(pb)); cad_vox_put_f32_le(p + 28, load64(pb + 8)); cad_vox_put_f32_le(p + 32, load64(pb + 16));
        cad_vox_put_f32_le(p + 36, load64(pc)); cad_vox_put_f32_le(p + 40, load64(pc + 8)); cad_vox_put_f32_le(p + 44, load64(pc + 16));
        t = t + 1;
    }
    store64(out_desc + 0, buf);
    store64(out_desc + 8, bytes);
    return 1;
}
