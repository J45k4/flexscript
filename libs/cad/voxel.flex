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

// Exact squared distance from point (px,py,pz) to triangle (a,b,c) (Ericson Voronoi test).
fn cad_vox_pt_tri_dist2(px, py, pz, ax, ay, az, bx, by, bz, cx, cy, cz) {
    let abx = f64_sub(bx, ax); let aby = f64_sub(by, ay); let abz = f64_sub(bz, az);
    let acx = f64_sub(cx, ax); let acy = f64_sub(cy, ay); let acz = f64_sub(cz, az);
    let apx = f64_sub(px, ax); let apy = f64_sub(py, ay); let apz = f64_sub(pz, az);
    let d1 = f64_add(f64_add(f64_mul(abx, apx), f64_mul(aby, apy)), f64_mul(abz, apz));
    let d2 = f64_add(f64_add(f64_mul(acx, apx), f64_mul(acy, apy)), f64_mul(acz, apz));
    if !f64_gt(d1, 0) && !f64_gt(d2, 0) {
        return f64_add(f64_add(f64_mul(apx, apx), f64_mul(apy, apy)), f64_mul(apz, apz));
    }
    let bpx = f64_sub(px, bx); let bpy = f64_sub(py, by); let bpz = f64_sub(pz, bz);
    let d3 = f64_add(f64_add(f64_mul(abx, bpx), f64_mul(aby, bpy)), f64_mul(abz, bpz));
    let d4 = f64_add(f64_add(f64_mul(acx, bpx), f64_mul(acy, bpy)), f64_mul(acz, bpz));
    if !f64_lt(d3, 0) && !f64_gt(d4, d3) {
        return f64_add(f64_add(f64_mul(bpx, bpx), f64_mul(bpy, bpy)), f64_mul(bpz, bpz));
    }
    let vc = f64_sub(f64_mul(d1, d4), f64_mul(d3, d2));
    if !f64_gt(vc, 0) && !f64_lt(d1, 0) && !f64_gt(d3, 0) {
        let den = f64_sub(d1, d3);
        let v = 0; if f64_gt(den, 0) { v = f64_div(d1, den); }
        let dx = f64_sub(apx, f64_mul(v, abx));
        let dy = f64_sub(apy, f64_mul(v, aby));
        let dz = f64_sub(apz, f64_mul(v, abz));
        return f64_add(f64_add(f64_mul(dx, dx), f64_mul(dy, dy)), f64_mul(dz, dz));
    }
    let cpx = f64_sub(px, cx); let cpy = f64_sub(py, cy); let cpz = f64_sub(pz, cz);
    let d5 = f64_add(f64_add(f64_mul(abx, cpx), f64_mul(aby, cpy)), f64_mul(abz, cpz));
    let d6 = f64_add(f64_add(f64_mul(acx, cpx), f64_mul(acy, cpy)), f64_mul(acz, cpz));
    if !f64_lt(d6, 0) && !f64_gt(d5, d6) {
        return f64_add(f64_add(f64_mul(cpx, cpx), f64_mul(cpy, cpy)), f64_mul(cpz, cpz));
    }
    let vb = f64_sub(f64_mul(d5, d2), f64_mul(d1, d6));
    if !f64_gt(vb, 0) && !f64_lt(d2, 0) && !f64_gt(d6, 0) {
        let den = f64_sub(d2, d6);
        let w = 0; if f64_gt(den, 0) { w = f64_div(d2, den); }
        let dx = f64_sub(apx, f64_mul(w, acx));
        let dy = f64_sub(apy, f64_mul(w, acy));
        let dz = f64_sub(apz, f64_mul(w, acz));
        return f64_add(f64_add(f64_mul(dx, dx), f64_mul(dy, dy)), f64_mul(dz, dz));
    }
    let va = f64_sub(f64_mul(d3, d6), f64_mul(d5, d4));
    let d43 = f64_sub(d4, d3);
    let d56 = f64_sub(d5, d6);
    if !f64_gt(va, 0) && !f64_lt(d43, 0) && !f64_lt(d56, 0) {
        let den = f64_add(d43, d56);
        let w = 0; if f64_gt(den, 0) { w = f64_div(d43, den); }
        let dx = f64_sub(bpx, f64_mul(w, f64_sub(cx, bx)));
        let dy = f64_sub(bpy, f64_mul(w, f64_sub(cy, by)));
        let dz = f64_sub(bpz, f64_mul(w, f64_sub(cz, bz)));
        return f64_add(f64_add(f64_mul(dx, dx), f64_mul(dy, dy)), f64_mul(dz, dz));
    }
    let denom = f64_add(f64_add(va, vb), vc);
    if !f64_gt(denom, 0) {
        return f64_add(f64_add(f64_mul(apx, apx), f64_mul(apy, apy)), f64_mul(apz, apz));
    }
    let inv = f64_div(cad_f64_one(), denom);
    let v = f64_mul(vb, inv);
    let w = f64_mul(vc, inv);
    let dx = f64_sub(apx, f64_add(f64_mul(v, abx), f64_mul(w, acx)));
    let dy = f64_sub(apy, f64_add(f64_mul(v, aby), f64_mul(w, acy)));
    let dz = f64_sub(apz, f64_add(f64_mul(v, abz), f64_mul(w, acz)));
    return f64_add(f64_add(f64_mul(dx, dx), f64_mul(dy, dy)), f64_mul(dz, dz));
}

// Conservative triangle surface voxelization + 3D 6-connected exterior BFS flood-fill.
// Seals hollow multi-part assemblies cleanly while keeping exterior recesses/channels open.
// Writes occupancy directly into caller-allocated occ_u8 (nx*ny*nz bytes).
fn cad_vox_surface_fill_u8(nx, ny, nz, ox, oy, oz, h, occ, verts_f64, nverts, tris_i64, ntris) {
    let n = nx * ny * nz;
    if n <= 0 || !occ || !verts_f64 || !tris_i64 || ntris < 1 { return 0; }
    let z = 0;
    while z + 8 <= n { store64(occ + z, 0); z = z + 8; }
    while z < n { store8(occ + z, 0); z = z + 1; }

    let r = f64_mul(h, cad_f64_frac(65, 100)); // > 1/sqrt(3) => leak-proof 6-connected shell
    let r2 = f64_mul(r, r);
    let inv_h = f64_div(cad_f64_one(), h);
    let half = cad_f64_half();
    let solid_count = 0;
    let t = 0;
    while t < ntris {
        let ia = load64(tris_i64 + (t * 3 + 0) * 8);
        let ib = load64(tris_i64 + (t * 3 + 1) * 8);
        let ic = load64(tris_i64 + (t * 3 + 2) * 8);
        if ia >= 0 && ia < nverts && ib >= 0 && ib < nverts && ic >= 0 && ic < nverts {
            let pa = verts_f64 + ia * 24;
            let pb = verts_f64 + ib * 24;
            let pc = verts_f64 + ic * 24;
            let ax = load64(pa); let ay = load64(pa + 8); let az = load64(pa + 16);
            let bx = load64(pb); let by = load64(pb + 8); let bz = load64(pb + 16);
            let cx = load64(pc); let cy = load64(pc + 8); let cz = load64(pc + 16);
            let x0 = f64_sub(cad_f64_min(ax, cad_f64_min(bx, cx)), r);
            let x1 = f64_add(cad_f64_max(ax, cad_f64_max(bx, cx)), r);
            let y0 = f64_sub(cad_f64_min(ay, cad_f64_min(by, cy)), r);
            let y1 = f64_add(cad_f64_max(ay, cad_f64_max(by, cy)), r);
            let z0 = f64_sub(cad_f64_min(az, cad_f64_min(bz, cz)), r);
            let z1 = f64_add(cad_f64_max(az, cad_f64_max(bz, cz)), r);
            let ix0 = f64_to_i64_trunc(f64_mul(f64_sub(x0, ox), inv_h));
            let ix1 = f64_to_i64_trunc(f64_mul(f64_sub(x1, ox), inv_h));
            let iy0 = f64_to_i64_trunc(f64_mul(f64_sub(y0, oy), inv_h));
            let iy1 = f64_to_i64_trunc(f64_mul(f64_sub(y1, oy), inv_h));
            let iz0 = f64_to_i64_trunc(f64_mul(f64_sub(z0, oz), inv_h));
            let iz1 = f64_to_i64_trunc(f64_mul(f64_sub(z1, oz), inv_h));
            if ix0 < 0 { ix0 = 0; } if ix1 >= nx { ix1 = nx - 1; }
            if iy0 < 0 { iy0 = 0; } if iy1 >= ny { iy1 = ny - 1; }
            if iz0 < 0 { iz0 = 0; } if iz1 >= nz { iz1 = nz - 1; }
            // Fast triangle plane distance reject for large triangles
            let ux = f64_sub(bx, ax); let uy = f64_sub(by, ay); let uz = f64_sub(bz, az);
            let vx = f64_sub(cx, ax); let vy = f64_sub(cy, ay); let vz = f64_sub(cz, az);
            let pnx = f64_sub(f64_mul(uy, vz), f64_mul(uz, vy));
            let pny = f64_sub(f64_mul(uz, vx), f64_mul(ux, vz));
            let pnz = f64_sub(f64_mul(ux, vy), f64_mul(uy, vx));
            let pnl = f64_sqrt(f64_add(f64_add(f64_mul(pnx, pnx), f64_mul(pny, pny)), f64_mul(pnz, pnz)));
            let use_plane = f64_gt(pnl, 0);
            if use_plane {
                let inv_pnl = f64_div(cad_f64_one(), pnl);
                pnx = f64_mul(pnx, inv_pnl); pny = f64_mul(pny, inv_pnl); pnz = f64_mul(pnz, inv_pnl);
            }
            let iz = iz0;
            while iz <= iz1 {
                let pz = f64_add(oz, f64_mul(f64_add(f64_from_i64(iz), half), h));
                let zrow = iz * ny;
                let iy = iy0;
                while iy <= iy1 {
                    let py = f64_add(oy, f64_mul(f64_add(f64_from_i64(iy), half), h));
                    let yrow = (zrow + iy) * nx;
                    let ix = ix0;
                    while ix <= ix1 {
                        let id = yrow + ix;
                        if !load8(occ + id) {
                            let px = f64_add(ox, f64_mul(f64_add(f64_from_i64(ix), half), h));
                            let near = 1;
                            if use_plane {
                                let pd = f64_add(f64_add(f64_mul(f64_sub(px, ax), pnx), f64_mul(f64_sub(py, ay), pny)), f64_mul(f64_sub(pz, az), pnz));
                                if f64_gt(cad_f64_abs(pd), r) { near = 0; }
                            }
                            if near {
                                let d2 = cad_vox_pt_tri_dist2(px, py, pz, ax, ay, az, bx, by, bz, cx, cy, cz);
                                if !f64_gt(d2, r2) {
                                    store8(occ + id, 1);
                                    solid_count = solid_count + 1;
                                }
                            }
                        }
                        ix = ix + 1;
                    }
                    iy = iy + 1;
                }
                iz = iz + 1;
            }
        }
        t = t + 1;
    }

    // Build a 1-voxel 6-connected dilated mask `closed` so pinholes / cooling-vane slots
    // / seams up to ~3*h cannot leak exterior air into hollow cabins or chassis cavities,
    // while keeping the final exterior surface strictly equal to exact `occ`.
    let closed = cad_sim_alloc(n + 8);
    let xy = nx * ny;
    if closed {
        let iz = 0;
        while iz < nz {
            let iy = 0;
            while iy < ny {
                let row = iz * xy + iy * nx;
                let ix = 0;
                while ix < nx {
                    let id = row + ix;
                    let hit = load8(occ + id);
                    if !hit && ix > 0 && load8(occ + id - 1) { hit = 1; }
                    if !hit && ix + 1 < nx && load8(occ + id + 1) { hit = 1; }
                    if !hit && iy > 0 && load8(occ + id - nx) { hit = 1; }
                    if !hit && iy + 1 < ny && load8(occ + id + nx) { hit = 1; }
                    if !hit && iz > 0 && load8(occ + id - xy) { hit = 1; }
                    if !hit && iz + 1 < nz && load8(occ + id + xy) { hit = 1; }
                    if hit { store8(closed + id, 1); }
                    ix = ix + 1;
                }
                iy = iy + 1;
            }
            iz = iz + 1;
        }
    }
    let mask = occ;
    if closed { mask = closed; }

    // 3D 6-connected exterior BFS from all 6 outer domain faces.
    let visited = cad_sim_alloc(n + 8);
    let queue = cad_sim_alloc(n * 4 + 8);
    if visited && queue {
        let qhead = 0; let qtail = 0;
        // Seed Z=0 and Z=nz-1 faces
        let iy = 0;
        while iy < ny {
            let ix = 0;
            while ix < nx {
                let id0 = iy * nx + ix;
                if !load8(mask + id0) && !load8(visited + id0) {
                    store8(visited + id0, 1); gpu_store_u32(queue + (qtail << 2), id0); qtail = qtail + 1;
                }
                let id1 = (nz - 1) * xy + id0;
                if !load8(mask + id1) && !load8(visited + id1) {
                    store8(visited + id1, 1); gpu_store_u32(queue + (qtail << 2), id1); qtail = qtail + 1;
                }
                ix = ix + 1;
            }
            iy = iy + 1;
        }
        // Seed Y=0 and Y=ny-1 faces
        let iz = 1;
        while iz < nz - 1 {
            let ix = 0;
            while ix < nx {
                let id0 = iz * xy + ix;
                if !load8(mask + id0) && !load8(visited + id0) {
                    store8(visited + id0, 1); gpu_store_u32(queue + (qtail << 2), id0); qtail = qtail + 1;
                }
                let id1 = id0 + (ny - 1) * nx;
                if !load8(mask + id1) && !load8(visited + id1) {
                    store8(visited + id1, 1); gpu_store_u32(queue + (qtail << 2), id1); qtail = qtail + 1;
                }
                ix = ix + 1;
            }
            iz = iz + 1;
        }
        // Seed X=0 and X=nx-1 faces
        iz = 1;
        while iz < nz - 1 {
            iy = 1;
            while iy < ny - 1 {
                let id0 = iz * xy + iy * nx;
                if !load8(mask + id0) && !load8(visited + id0) {
                    store8(visited + id0, 1); gpu_store_u32(queue + (qtail << 2), id0); qtail = qtail + 1;
                }
                let id1 = id0 + (nx - 1);
                if !load8(mask + id1) && !load8(visited + id1) {
                    store8(visited + id1, 1); gpu_store_u32(queue + (qtail << 2), id1); qtail = qtail + 1;
                }
                iy = iy + 1;
            }
            iz = iz + 1;
        }
        while qhead < qtail {
            let cur = gpu_load_u32(queue + (qhead << 2));
            qhead = qhead + 1;
            let cz = cur / xy;
            let rem = cur - cz * xy;
            let cy = rem / nx;
            let cx = rem - cy * nx;
            if cx > 0 {
                let nid = cur - 1;
                if !load8(mask + nid) && !load8(visited + nid) { store8(visited + nid, 1); gpu_store_u32(queue + (qtail << 2), nid); qtail = qtail + 1; }
            }
            if cx + 1 < nx {
                let nid = cur + 1;
                if !load8(mask + nid) && !load8(visited + nid) { store8(visited + nid, 1); gpu_store_u32(queue + (qtail << 2), nid); qtail = qtail + 1; }
            }
            if cy > 0 {
                let nid = cur - nx;
                if !load8(mask + nid) && !load8(visited + nid) { store8(visited + nid, 1); gpu_store_u32(queue + (qtail << 2), nid); qtail = qtail + 1; }
            }
            if cy + 1 < ny {
                let nid = cur + nx;
                if !load8(mask + nid) && !load8(visited + nid) { store8(visited + nid, 1); gpu_store_u32(queue + (qtail << 2), nid); qtail = qtail + 1; }
            }
            if cz > 0 {
                let nid = cur - xy;
                if !load8(mask + nid) && !load8(visited + nid) { store8(visited + nid, 1); gpu_store_u32(queue + (qtail << 2), nid); qtail = qtail + 1; }
            }
            if cz + 1 < nz {
                let nid = cur + xy;
                if !load8(mask + nid) && !load8(visited + nid) { store8(visited + nid, 1); gpu_store_u32(queue + (qtail << 2), nid); qtail = qtail + 1; }
            }
        }
        // Seal every cell not reached from exterior on `closed` — wait: exclude the outer
        // 1-voxel dilation halo around solid cells so exterior silhouette equals exact `occ`.
        let i = 0;
        while i < n {
            if !load8(occ + i) && !load8(visited + i) {
                // Only fill if it wasn't just a 1-voxel halo adjacent to visited exterior air
                let cz = i / xy; let rem = i - cz * xy; let cy = rem / nx; let cx = rem - cy * nx;
                let adj_ext = 0;
                if cx > 0 && load8(visited + i - 1) { adj_ext = 1; }
                if cx + 1 < nx && load8(visited + i + 1) { adj_ext = 1; }
                if cy > 0 && load8(visited + i - nx) { adj_ext = 1; }
                if cy + 1 < ny && load8(visited + i + nx) { adj_ext = 1; }
                if cz > 0 && load8(visited + i - xy) { adj_ext = 1; }
                if cz + 1 < nz && load8(visited + i + xy) { adj_ext = 1; }
                if !adj_ext {
                    store8(occ + i, 1);
                    solid_count = solid_count + 1;
                }
            }
            i = i + 1;
        }
    }
    cad_sim_free(closed, n + 8);
    cad_sim_free(visited, n + 8);
    cad_sim_free(queue, n * 4 + 8);
    return solid_count;
}

fn cad_vox_surface_fill_from_mesh(g, verts_f64, nverts, tris_i64, ntris) {
    let sc = cad_vox_surface_fill_u8(load64(g + 0), load64(g + 8), load64(g + 16),
        load64(g + 24), load64(g + 32), load64(g + 40), load64(g + 48), load64(g + 56),
        verts_f64, nverts, tris_i64, ntris);
    let n = load64(g + 80);
    let occ = load64(g + 56);
    let rho = load64(g + 72);
    let one = cad_f64_one();
    let i = 0;
    while i < n {
        if load8(occ + i) { store64(rho + i * 8, one); }
        i = i + 1;
    }
    return sc;
}

// Parity voxelizer accelerated via per-triangle XY AABB column hit linked lists.
// Writes occupancy directly into caller-allocated occ_u8 (nx*ny*nz bytes).
fn cad_vox_fill_u8_parity(nx, ny, nz, ox, oy, oz, h, occ, verts_f64, nverts, tris_i64, ntris) {
    let n = nx * ny * nz;
    if n <= 0 || !occ || !verts_f64 || !tris_i64 || ntris < 1 { return 0; }
    let z = 0;
    while z + 8 <= n { store64(occ + z, 0); z = z + 8; }
    while z < n { store8(occ + z, 0); z = z + 1; }
    let cols = nx * ny;
    let heads = cad_sim_alloc(cols * 8);
    let node_cap = 16384;
    let node_cnt = 0;
    let nodes = cad_sim_alloc(node_cap * 16);
    if !heads || !nodes {
        cad_sim_free(heads, cols * 8); cad_sim_free(nodes, node_cap * 16);
        return 0;
    }
    let inv_h = f64_div(cad_f64_one(), h);
    let half = cad_f64_half();
    let jx = f64_mul(h, cad_f64_frac(137, 100000000));
    let jy = f64_mul(h, cad_f64_frac(293, 100000000));
    let eps = cad_f64_pow10(-12);
    let one = cad_f64_one();
    let t = 0;
    while t < ntris {
        let ia = load64(tris_i64 + (t * 3 + 0) * 8);
        let ib = load64(tris_i64 + (t * 3 + 1) * 8);
        let ic = load64(tris_i64 + (t * 3 + 2) * 8);
        let pa = verts_f64 + ia * 24;
        let pb = verts_f64 + ib * 24;
        let pc = verts_f64 + ic * 24;
        let ax = load64(pa); let ay = load64(pa + 8); let az = load64(pa + 16);
        let bx = load64(pb); let by = load64(pb + 8); let bz = load64(pb + 16);
        let cxp = load64(pc); let cyp = load64(pc + 8); let czp = load64(pc + 16);
        let den = f64_sub(f64_mul(f64_sub(by, cyp), f64_sub(ax, cxp)),
                          f64_mul(f64_sub(bx, cxp), f64_sub(ay, cyp)));
        if f64_gt(cad_f64_abs(den), eps) {
            let x0 = cad_f64_min(ax, cad_f64_min(bx, cxp));
            let x1 = cad_f64_max(ax, cad_f64_max(bx, cxp));
            let y0 = cad_f64_min(ay, cad_f64_min(by, cyp));
            let y1 = cad_f64_max(ay, cad_f64_max(by, cyp));
            let ix0 = f64_to_i64_trunc(f64_mul(f64_sub(x0, ox), inv_h)) - 1;
            let ix1 = f64_to_i64_trunc(f64_mul(f64_sub(x1, ox), inv_h)) + 1;
            let iy0 = f64_to_i64_trunc(f64_mul(f64_sub(y0, oy), inv_h)) - 1;
            let iy1 = f64_to_i64_trunc(f64_mul(f64_sub(y1, oy), inv_h)) + 1;
            if ix0 < 0 { ix0 = 0; } if ix1 >= nx { ix1 = nx - 1; }
            if iy0 < 0 { iy0 = 0; } if iy1 >= ny { iy1 = ny - 1; }
            let inv_den = f64_div(one, den);
            let iy = iy0;
            while iy <= iy1 {
                let cy = f64_add(f64_add(oy, f64_mul(f64_add(f64_from_i64(iy), half), h)), jy);
                let ix = ix0;
                while ix <= ix1 {
                    let cx = f64_add(f64_add(ox, f64_mul(f64_add(f64_from_i64(ix), half), h)), jx);
                    let w0 = f64_mul(f64_sub(f64_mul(f64_sub(by, cyp), f64_sub(cx, cxp)),
                                             f64_mul(f64_sub(bx, cxp), f64_sub(cy, cyp))), inv_den);
                    let w1 = f64_mul(f64_sub(f64_mul(f64_sub(cyp, ay), f64_sub(cx, cxp)),
                                             f64_mul(f64_sub(cxp, ax), f64_sub(cy, cyp))), inv_den);
                    let w2 = f64_sub(f64_sub(one, w0), w1);
                    if !f64_lt(w0, 0) && !f64_lt(w1, 0) && !f64_lt(w2, 0) {
                        if node_cnt >= node_cap {
                            let ncap = node_cap * 2;
                            let nn = cad_sim_alloc(ncap * 16);
                            if !nn {
                                cad_sim_free(heads, cols * 8); cad_sim_free(nodes, node_cap * 16);
                                return 0;
                            }
                            let cp = 0;
                            while cp < node_cap * 16 { store64(nn + cp, load64(nodes + cp)); cp = cp + 8; }
                            cad_sim_free(nodes, node_cap * 16);
                            nodes = nn; node_cap = ncap;
                        }
                        let zh = f64_add(f64_add(f64_mul(w0, az), f64_mul(w1, bz)), f64_mul(w2, czp));
                        let col = iy * nx + ix;
                        let nid = node_cnt; node_cnt = node_cnt + 1;
                        store64(nodes + nid * 16 + 0, zh);
                        store64(nodes + nid * 16 + 8, load64(heads + col * 8));
                        store64(heads + col * 8, nid + 1);
                    }
                    ix = ix + 1;
                }
                iy = iy + 1;
            }
        }
        t = t + 1;
    }
    let max_hits = 512;
    let hits = cad_sim_alloc(max_hits * 8);
    let solid_count = 0;
    let xy = nx * ny;
    let iy = 0;
    while iy < ny {
        let ix = 0;
        while ix < nx {
            let col = iy * nx + ix;
            let cur = load64(heads + col * 8);
            let nh = 0;
            while cur > 0 && nh < max_hits {
                let nid = cur - 1;
                store64(hits + nh * 8, load64(nodes + nid * 16 + 0));
                nh = nh + 1;
                cur = load64(nodes + nid * 16 + 8);
            }
            if nh >= 2 {
                cad_vox_sort_f64(hits, nh);
                let p = 0;
                while p + 1 < nh {
                    let z_lo = load64(hits + p * 8);
                    let z_hi = load64(hits + (p + 1) * 8);
                    let iz0 = f64_to_i64_trunc(f64_mul(f64_sub(z_lo, oz), inv_h));
                    let iz1 = f64_to_i64_trunc(f64_mul(f64_sub(z_hi, oz), inv_h));
                    if iz0 < 0 { iz0 = 0; } if iz1 >= nz { iz1 = nz - 1; }
                    let iz = iz0;
                    while iz <= iz1 {
                        let cz = f64_add(oz, f64_mul(f64_add(f64_from_i64(iz), half), h));
                        if f64_ge(cz, z_lo) && f64_le(cz, z_hi) {
                            let id = iz * xy + col;
                            if !load8(occ + id) { store8(occ + id, 1); solid_count = solid_count + 1; }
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
    cad_sim_free(nodes, node_cap * 16);
    cad_sim_free(heads, cols * 8);
    return solid_count;
}

// Voxelize a closed triangle mesh onto an isotropic cube grid fitting the mesh AABB.
fn cad_vox_fill_from_mesh(g, verts_f64, nverts, tris_i64, ntris) {
    let sc = cad_vox_fill_u8_parity(load64(g + 0), load64(g + 8), load64(g + 16),
        load64(g + 24), load64(g + 32), load64(g + 40), load64(g + 48), load64(g + 56),
        verts_f64, nverts, tris_i64, ntris);
    let n = load64(g + 80);
    let occ = load64(g + 56);
    let rho = load64(g + 72);
    let one = cad_f64_one();
    let i = 0;
    while i < n {
        if load8(occ + i) { store64(rho + i * 8, one); }
        i = i + 1;
    }
    return sc;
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
