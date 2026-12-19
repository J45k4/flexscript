// Portable f64 linear algebra, memory helpers, sparse CSR + PCG, and 3x3 symmetric eigensolver.
// Uses hardware x86_64 f64 lowerings via lib/gpu.flex and stays WASM/VM compatible.
import "../../lib/gpu.flex";
import "../../lib/f64-math.flex";
import "math.flex";

// Scalar IEEE binary64 helpers and verified constants.
fn cad_f64_zero() { return 0; }
fn cad_f64_one() { return 4607182418800017408; }        // 1.0
fn cad_f64_half() { return 4602678819172646912; }       // 0.5
fn cad_f64_two() { return 4611686018427387904; }        // 2.0
fn cad_f64_pi() { return 0x400921fb54442d18; }          // 3.141592653589793
fn cad_f64_neg(x) { return x ^ (-9223372036854775807 - 1); }
fn cad_f64_abs(x) { return f64_magnitude(x); }
fn cad_f64_min(a, b) { if f64_lt(a, b) { return a; } return b; }
fn cad_f64_max(a, b) { if f64_gt(a, b) { return a; } return b; }
fn cad_f64_clamp(x, lo, hi) {
    if f64_lt(x, lo) { return lo; }
    if f64_gt(x, hi) { return hi; }
    return x;
}
fn cad_f64_frac(a, b) { return f64_div(f64_from_i64(a), f64_from_i64(b)); }
fn cad_f64_pow3(x) { return f64_mul(f64_mul(x, x), x); }

// Portable pow10 for decimal parsing (handles bounded integer exponents).
fn cad_f64_pow10(exp) {
    let neg = 0;
    if exp < 0 { neg = 1; exp = -exp; }
    let r = cad_f64_one();
    let base = f64_from_i64(10);
    while exp > 0 {
        if exp & 1 { r = f64_mul(r, base); }
        base = f64_mul(base, base);
        exp = exp >> 1;
    }
    if neg { return f64_div(cad_f64_one(), r); }
    return r;
}

// Parse optional sign, decimal integer/fraction, and e/E exponent into binary64.
fn cad_f64_parse_str(s) {
    if !s { return 0; }
    let i = 0;
    while load8(s + i) == 32 || load8(s + i) == 9 { i = i + 1; }
    let neg = 0;
    let c = load8(s + i);
    if c == 45 { neg = 1; i = i + 1; }
    else if c == 43 { i = i + 1; }
    let val = 0;
    let ten = f64_from_i64(10);
    let digits = 0;
    c = load8(s + i);
    while c >= 48 && c <= 57 {
        val = f64_add(f64_mul(val, ten), f64_from_i64(c - 48));
        digits = digits + 1;
        i = i + 1;
        c = load8(s + i);
    }
    let frac_exp = 0;
    if c == 46 {
        i = i + 1;
        c = load8(s + i);
        while c >= 48 && c <= 57 {
            val = f64_add(f64_mul(val, ten), f64_from_i64(c - 48));
            frac_exp = frac_exp - 1;
            digits = digits + 1;
            i = i + 1;
            c = load8(s + i);
        }
    }
    if !digits { return 0; }
    let exp = 0;
    if c == 101 || c == 69 {
        i = i + 1;
        let eneg = 0;
        c = load8(s + i);
        if c == 45 { eneg = 1; i = i + 1; }
        else if c == 43 { i = i + 1; }
        c = load8(s + i);
        while c >= 48 && c <= 57 {
            if exp < 308 { exp = exp * 10 + (c - 48); }
            i = i + 1;
            c = load8(s + i);
        }
        if eneg { exp = -exp; }
    }
    let total_exp = exp + frac_exp;
    if total_exp > 300 { total_exp = 300; }
    if total_exp < -300 { total_exp = -300; }
    if total_exp != 0 { val = f64_mul(val, cad_f64_pow10(total_exp)); }
    if neg { val = cad_f64_neg(val); }
    return val;
}

// Allocate zeroed heap buffer rounded up to 8-byte words.
fn cad_sim_alloc(bytes) {
    if bytes <= 0 { return 0; }
    let n = (bytes + 7) & (-8);
    let p = alloc(n);
    if p <= 0 { return 0; }
    let i = 0;
    while i < n {
        store64(p + i, 0);
        i = i + 8;
    }
    return p;
}

fn cad_sim_free(ptr, bytes) {
    if ptr > 0 && bytes > 0 {
        let n = (bytes + 7) & (-8);
        syscall(11, ptr, n, 0, 0, 0, 0);
    }
    return 0;
}

// Dense f64 vector and matrix utilities (row-major).
fn cad_la_zero(a, n) {
    let i = 0;
    while i < n { store64(a + i * 8, 0); i = i + 1; }
    return a;
}

fn cad_la_copy(dst, src, n) {
    let i = 0;
    while i < n { store64(dst + i * 8, load64(src + i * 8)); i = i + 1; }
    return dst;
}

fn cad_la_dot(a, b, n) {
    let s = 0;
    let i = 0;
    while i < n {
        s = f64_add(s, f64_mul(load64(a + i * 8), load64(b + i * 8)));
        i = i + 1;
    }
    return s;
}

fn cad_la_norm2(a, n) {
    return f64_sqrt(cad_la_dot(a, a, n));
}

fn cad_la_axpy(y, alpha, x, n) {
    let i = 0;
    while i < n {
        let p = y + i * 8;
        store64(p, f64_add(load64(p), f64_mul(alpha, load64(x + i * 8))));
        i = i + 1;
    }
    return y;
}

fn cad_la_matvec(A, x, y, m, n) {
    let i = 0;
    while i < m {
        let s = 0;
        let row = A + i * n * 8;
        let j = 0;
        while j < n {
            s = f64_add(s, f64_mul(load64(row + j * 8), load64(x + j * 8)));
            j = j + 1;
        }
        store64(y + i * 8, s);
        i = i + 1;
    }
    return y;
}

fn cad_la_matmul(A, B, C, m, k, n) {
    let i = 0;
    while i < m {
        let j = 0;
        while j < n {
            let s = 0;
            let t = 0;
            while t < k {
                s = f64_add(s, f64_mul(load64(A + (i * k + t) * 8), load64(B + (t * n + j) * 8)));
                t = t + 1;
            }
            store64(C + (i * n + j) * 8, s);
            j = j + 1;
        }
        i = i + 1;
    }
    return C;
}

// Compute C = B^T * A * B for square n x n matrices using heap scratch.
fn cad_la_bt_a_b(B, A, C, n) {
    let bytes = n * n * 8;
    let tmp = cad_sim_alloc(bytes);
    if !tmp { return 0; }
    // tmp = A * B
    cad_la_matmul(A, B, tmp, n, n, n);
    // C = B^T * tmp
    let i = 0;
    while i < n {
        let j = 0;
        while j < n {
            let s = 0;
            let t = 0;
            while t < n {
                s = f64_add(s, f64_mul(load64(B + (t * n + i) * 8), load64(tmp + (t * n + j) * 8)));
                t = t + 1;
            }
            store64(C + (i * n + j) * 8, s);
            j = j + 1;
        }
        i = i + 1;
    }
    cad_sim_free(tmp, bytes);
    return C;
}

// Dense Cholesky SPD solver: solves A * x = b without mutating A or b.
// Returns 1 on success, 0 if not positive definite or non-finite.
fn cad_la_cholesky_solve(A, b, x, n) {
    if n <= 0 { return 0; }
    let bytes = n * n * 8;
    let L = cad_sim_alloc(bytes);
    let y = cad_sim_alloc(n * 8);
    if !L || !y {
        cad_sim_free(L, bytes);
        cad_sim_free(y, n * 8);
        return 0;
    }
    let eps = cad_f64_pow10(-18);
    let i = 0;
    let ok = 1;
    while i < n && ok {
        let j = 0;
        while j <= i && ok {
            let s = load64(A + (i * n + j) * 8);
            let k = 0;
            while k < j {
                s = f64_sub(s, f64_mul(load64(L + (i * n + k) * 8), load64(L + (j * n + k) * 8)));
                k = k + 1;
            }
            if i == j {
                if !f64_is_finite(s) || !f64_gt(s, eps) { ok = 0; }
                else { store64(L + (i * n + j) * 8, f64_sqrt(s)); }
            } else {
                let d = load64(L + (j * n + j) * 8);
                let v = f64_div(s, d);
                if !f64_is_finite(v) { ok = 0; }
                else { store64(L + (i * n + j) * 8, v); }
            }
            j = j + 1;
        }
        i = i + 1;
    }
    if ok {
        // Forward substitution: L * y = b
        i = 0;
        while i < n && ok {
            let s = load64(b + i * 8);
            let k = 0;
            while k < i {
                s = f64_sub(s, f64_mul(load64(L + (i * n + k) * 8), load64(y + k * 8)));
                k = k + 1;
            }
            let v = f64_div(s, load64(L + (i * n + i) * 8));
            if !f64_is_finite(v) { ok = 0; }
            else { store64(y + i * 8, v); }
            i = i + 1;
        }
    }
    if ok {
        // Back substitution: L^T * x = y
        i = n;
        while i > 0 && ok {
            i = i - 1;
            let s = load64(y + i * 8);
            let k = i + 1;
            while k < n {
                s = f64_sub(s, f64_mul(load64(L + (k * n + i) * 8), load64(x + k * 8)));
                k = k + 1;
            }
            let v = f64_div(s, load64(L + (i * n + i) * 8));
            if !f64_is_finite(v) { ok = 0; }
            else { store64(x + i * 8, v); }
        }
    }
    cad_sim_free(L, bytes);
    cad_sim_free(y, n * 8);
    return ok;
}

// Dense LU solver with partial pivoting. Does not mutate A or b.
fn cad_la_lu_solve(A, b, x, n) {
    if n <= 0 { return 0; }
    let stride = n + 1;
    let bytes = n * stride * 8;
    let M = cad_sim_alloc(bytes);
    if !M { return 0; }
    let i = 0;
    while i < n {
        let j = 0;
        while j < n {
            store64(M + (i * stride + j) * 8, load64(A + (i * n + j) * 8));
            j = j + 1;
        }
        store64(M + (i * stride + n) * 8, load64(b + i * 8));
        i = i + 1;
    }
    let eps = cad_f64_pow10(-24);
    let ok = 1;
    let col = 0;
    while col < n && ok {
        let best = col;
        let best_mag = cad_f64_abs(load64(M + (col * stride + col) * 8));
        i = col + 1;
        while i < n {
            let mag = cad_f64_abs(load64(M + (i * stride + col) * 8));
            if f64_gt(mag, best_mag) { best_mag = mag; best = i; }
            i = i + 1;
        }
        if !f64_is_finite(best_mag) || !f64_gt(best_mag, eps) { ok = 0; }
        else {
            if best != col {
                let k = col;
                while k <= n {
                    let pa = M + (col * stride + k) * 8;
                    let pb = M + (best * stride + k) * 8;
                    let t = load64(pa); store64(pa, load64(pb)); store64(pb, t);
                    k = k + 1;
                }
            }
            let piv = load64(M + (col * stride + col) * 8);
            i = col + 1;
            while i < n {
                let factor = f64_div(load64(M + (i * stride + col) * 8), piv);
                if cad_f64_abs(factor) != 0 {
                    store64(M + (i * stride + col) * 8, 0);
                    let k = col + 1;
                    while k <= n {
                        let pt = M + (i * stride + k) * 8;
                        store64(pt, f64_sub(load64(pt), f64_mul(factor, load64(M + (col * stride + k) * 8))));
                        k = k + 1;
                    }
                }
                i = i + 1;
            }
        }
        col = col + 1;
    }
    if ok {
        i = n;
        while i > 0 && ok {
            i = i - 1;
            let s = load64(M + (i * stride + n) * 8);
            let k = i + 1;
            while k < n {
                s = f64_sub(s, f64_mul(load64(M + (i * stride + k) * 8), load64(x + k * 8)));
                k = k + 1;
            }
            let v = f64_div(s, load64(M + (i * stride + i) * 8));
            if !f64_is_finite(v) { ok = 0; }
            else { store64(x + i * 8, v); }
        }
    }
    cad_sim_free(M, bytes);
    return ok;
}

// Sparse COO builder: [count, cap, rows_ptr, cols_ptr, vals_ptr] (40 bytes).
fn cad_coo_new(cap) {
    if cap < 16 { cap = 16; }
    let c = cad_sim_alloc(40);
    if !c { return 0; }
    let rows = cad_sim_alloc(cap * 8);
    let cols = cad_sim_alloc(cap * 8);
    let vals = cad_sim_alloc(cap * 8);
    if !rows || !cols || !vals {
        cad_sim_free(rows, cap * 8);
        cad_sim_free(cols, cap * 8);
        cad_sim_free(vals, cap * 8);
        cad_sim_free(c, 40);
        return 0;
    }
    store64(c, 0);
    store64(c + 8, cap);
    store64(c + 16, rows);
    store64(c + 24, cols);
    store64(c + 32, vals);
    return c;
}

fn cad_coo_free(c) {
    if !c { return 0; }
    let cap = load64(c + 8);
    cad_sim_free(load64(c + 16), cap * 8);
    cad_sim_free(load64(c + 24), cap * 8);
    cad_sim_free(load64(c + 32), cap * 8);
    cad_sim_free(c, 40);
    return 0;
}

fn cad_coo_add(c, row, col, val) {
    if !c || val == 0 { return 1; }
    let n = load64(c);
    let cap = load64(c + 8);
    if n >= cap {
        let ncap = cap * 2;
        let nrows = cad_sim_alloc(ncap * 8);
        let ncols = cad_sim_alloc(ncap * 8);
        let nvals = cad_sim_alloc(ncap * 8);
        if !nrows || !ncols || !nvals {
            cad_sim_free(nrows, ncap * 8);
            cad_sim_free(ncols, ncap * 8);
            cad_sim_free(nvals, ncap * 8);
            return 0;
        }
        let orows = load64(c + 16);
        let ocols = load64(c + 24);
        let ovals = load64(c + 32);
        let i = 0;
        while i < n {
            store64(nrows + i * 8, load64(orows + i * 8));
            store64(ncols + i * 8, load64(ocols + i * 8));
            store64(nvals + i * 8, load64(ovals + i * 8));
            i = i + 1;
        }
        cad_sim_free(orows, cap * 8);
        cad_sim_free(ocols, cap * 8);
        cad_sim_free(ovals, cap * 8);
        store64(c + 8, ncap);
        store64(c + 16, nrows);
        store64(c + 24, ncols);
        store64(c + 32, nvals);
    }
    store64(load64(c + 16) + n * 8, row);
    store64(load64(c + 24) + n * 8, col);
    store64(load64(c + 32) + n * 8, val);
    store64(c, n + 1);
    return 1;
}

// CSR struct: [n, nnz, row_ptr, col_idx, values, diag] (48 bytes).
fn cad_csr_free(csr) {
    if !csr { return 0; }
    let n = load64(csr);
    let nnz = load64(csr + 8);
    cad_sim_free(load64(csr + 16), (n + 1) * 8);
    cad_sim_free(load64(csr + 24), nnz * 8);
    cad_sim_free(load64(csr + 32), nnz * 8);
    cad_sim_free(load64(csr + 40), n * 8);
    cad_sim_free(csr, 48);
    return 0;
}

// Convert COO triplets to CSR, sorting within each row and summing duplicates.
fn cad_coo_to_csr(coo, n) {
    if !coo || n <= 0 { return 0; }
    let count = load64(coo);
    let rows = load64(coo + 16);
    let cols = load64(coo + 24);
    let vals = load64(coo + 32);
    let row_cnt = cad_sim_alloc((n + 1) * 8);
    let cur = cad_sim_alloc((n + 1) * 8);
    let scols = cad_sim_alloc(count * 8);
    let svals = cad_sim_alloc(count * 8);
    if !row_cnt || !cur || (count > 0 && (!scols || !svals)) {
        cad_sim_free(row_cnt, (n + 1) * 8);
        cad_sim_free(cur, (n + 1) * 8);
        cad_sim_free(scols, count * 8);
        cad_sim_free(svals, count * 8);
        return 0;
    }
    let i = 0;
    while i < count {
        let r = load64(rows + i * 8);
        if r >= 0 && r < n {
            store64(row_cnt + (r + 1) * 8, load64(row_cnt + (r + 1) * 8) + 1);
        }
        i = i + 1;
    }
    i = 0;
    while i < n {
        let total = load64(row_cnt + i * 8) + load64(row_cnt + (i + 1) * 8);
        store64(row_cnt + (i + 1) * 8, total);
        store64(cur + i * 8, load64(row_cnt + i * 8));
        i = i + 1;
    }
    i = 0;
    while i < count {
        let r = load64(rows + i * 8);
        if r >= 0 && r < n {
            let pos = load64(cur + r * 8);
            store64(scols + pos * 8, load64(cols + i * 8));
            store64(svals + pos * 8, load64(vals + i * 8));
            store64(cur + r * 8, pos + 1);
        }
        i = i + 1;
    }
    // Insertion sort columns inside each row (rows are typically sparse: 6-80 entries).
    let r = 0;
    let unique = 0;
    while r < n {
        let start = load64(row_cnt + r * 8);
        let end = load64(row_cnt + (r + 1) * 8);
        let p = start + 1;
        while p < end {
            let kc = load64(scols + p * 8);
            let kv = load64(svals + p * 8);
            let q = p - 1;
            let moving = 1;
            while q >= start && moving {
                if load64(scols + q * 8) > kc {
                    store64(scols + (q + 1) * 8, load64(scols + q * 8));
                    store64(svals + (q + 1) * 8, load64(svals + q * 8));
                    q = q - 1;
                } else {
                    moving = 0;
                }
            }
            store64(scols + (q + 1) * 8, kc);
            store64(svals + (q + 1) * 8, kv);
            p = p + 1;
        }
        // Count unique columns per row.
        p = start;
        let prev = -1;
        while p < end {
            let col = load64(scols + p * 8);
            if p == start || col != prev {
                unique = unique + 1;
                prev = col;
            }
            p = p + 1;
        }
        r = r + 1;
    }
    if unique < 1 { unique = 1; }
    let row_ptr = cad_sim_alloc((n + 1) * 8);
    let col_idx = cad_sim_alloc(unique * 8);
    let values = cad_sim_alloc(unique * 8);
    let diag = cad_sim_alloc(n * 8);
    let csr = cad_sim_alloc(48);
    if !row_ptr || !col_idx || !values || !diag || !csr {
        cad_sim_free(row_cnt, (n + 1) * 8);
        cad_sim_free(cur, (n + 1) * 8);
        cad_sim_free(scols, count * 8);
        cad_sim_free(svals, count * 8);
        cad_sim_free(row_ptr, (n + 1) * 8);
        cad_sim_free(col_idx, unique * 8);
        cad_sim_free(values, unique * 8);
        cad_sim_free(diag, n * 8);
        cad_sim_free(csr, 48);
        return 0;
    }
    let out_pos = 0;
    r = 0;
    while r < n {
        store64(row_ptr + r * 8, out_pos);
        let start = load64(row_cnt + r * 8);
        let end = load64(row_cnt + (r + 1) * 8);
        let p = start;
        while p < end {
            let col = load64(scols + p * 8);
            let sum = load64(svals + p * 8);
            p = p + 1;
            while p < end && load64(scols + p * 8) == col {
                sum = f64_add(sum, load64(svals + p * 8));
                p = p + 1;
            }
            store64(col_idx + out_pos * 8, col);
            store64(values + out_pos * 8, sum);
            if col == r { store64(diag + r * 8, sum); }
            out_pos = out_pos + 1;
        }
        r = r + 1;
    }
    store64(row_ptr + n * 8, out_pos);
    cad_sim_free(row_cnt, (n + 1) * 8);
    cad_sim_free(cur, (n + 1) * 8);
    cad_sim_free(scols, count * 8);
    cad_sim_free(svals, count * 8);
    store64(csr, n);
    store64(csr + 8, unique);
    store64(csr + 16, row_ptr);
    store64(csr + 24, col_idx);
    store64(csr + 32, values);
    store64(csr + 40, diag);
    return csr;
}

fn cad_csr_matvec(csr, x, y) {
    let n = load64(csr);
    let row_ptr = load64(csr + 16);
    let col_idx = load64(csr + 24);
    let values = load64(csr + 32);
    let r = 0;
    while r < n {
        let s = 0;
        let p = load64(row_ptr + r * 8);
        let end = load64(row_ptr + (r + 1) * 8);
        while p < end {
            s = f64_add(s, f64_mul(load64(values + p * 8), load64(x + load64(col_idx + p * 8) * 8)));
            p = p + 1;
        }
        store64(y + r * 8, s);
        r = r + 1;
    }
    return y;
}

// Jacobi-preconditioned Conjugate Gradient for symmetric positive-definite CSR system.
// Returns iteration count (>0) on convergence, 0 on failure/non-convergence.
fn cad_la_csr_pcg(csr, b, x, max_iter, tol) {
    let n = load64(csr);
    let diag = load64(csr + 40);
    if n <= 0 { return 0; }
    let r = cad_sim_alloc(n * 8);
    let z = cad_sim_alloc(n * 8);
    let p = cad_sim_alloc(n * 8);
    let Ap = cad_sim_alloc(n * 8);
    if !r || !z || !p || !Ap {
        cad_sim_free(r, n * 8);
        cad_sim_free(z, n * 8);
        cad_sim_free(p, n * 8);
        cad_sim_free(Ap, n * 8);
        return 0;
    }
    let bnorm = cad_la_norm2(b, n);
    if !f64_gt(bnorm, 0) {
        cad_la_zero(x, n);
        cad_sim_free(r, n * 8);
        cad_sim_free(z, n * 8);
        cad_sim_free(p, n * 8);
        cad_sim_free(Ap, n * 8);
        return 1;
    }
    // r = b - A * x
    cad_csr_matvec(csr, x, Ap);
    let i = 0;
    while i < n {
        store64(r + i * 8, f64_sub(load64(b + i * 8), load64(Ap + i * 8)));
        let d = load64(diag + i * 8);
        if !f64_gt(cad_f64_abs(d), cad_f64_pow10(-24)) { d = cad_f64_one(); }
        store64(z + i * 8, f64_div(load64(r + i * 8), d));
        store64(p + i * 8, load64(z + i * 8));
        i = i + 1;
    }
    let target = f64_mul(tol, bnorm);
    let rz_old = cad_la_dot(r, z, n);
    let rnorm = cad_la_norm2(r, n);
    if f64_le(rnorm, target) {
        cad_sim_free(r, n * 8);
        cad_sim_free(z, n * 8);
        cad_sim_free(p, n * 8);
        cad_sim_free(Ap, n * 8);
        return 1;
    }
    let it = 0;
    let converged = 0;
    while it < max_iter && !converged {
        cad_csr_matvec(csr, p, Ap);
        let pAp = cad_la_dot(p, Ap, n);
        if !f64_is_finite(pAp) || !f64_gt(cad_f64_abs(pAp), cad_f64_pow10(-30)) {
            it = max_iter;
        } else {
            let alpha = f64_div(rz_old, pAp);
            cad_la_axpy(x, alpha, p, n);
            cad_la_axpy(r, cad_f64_neg(alpha), Ap, n);
            rnorm = cad_la_norm2(r, n);
            it = it + 1;
            if !f64_is_finite(rnorm) {
                it = max_iter;
            } else if f64_le(rnorm, target) {
                converged = 1;
            } else {
                i = 0;
                while i < n {
                    let d = load64(diag + i * 8);
                    if !f64_gt(cad_f64_abs(d), cad_f64_pow10(-24)) { d = cad_f64_one(); }
                    store64(z + i * 8, f64_div(load64(r + i * 8), d));
                    i = i + 1;
                }
                let rz_new = cad_la_dot(r, z, n);
                let beta = f64_div(rz_new, rz_old);
                i = 0;
                while i < n {
                    store64(p + i * 8, f64_add(load64(z + i * 8), f64_mul(beta, load64(p + i * 8))));
                    i = i + 1;
                }
                rz_old = rz_new;
            }
        }
    }
    cad_sim_free(r, n * 8);
    cad_sim_free(z, n * 8);
    cad_sim_free(p, n * 8);
    cad_sim_free(Ap, n * 8);
    if converged { return it; }
    return 0;
}

// Symmetric 3x3 Jacobi eigensolver.
// m6 = [m00, m11, m22, m01, m02, m12]
// Outputs sorted eigenvalues evals3[0] <= evals3[1] <= evals3[2] and
// orthonormal column eigenvectors in row-major 3x3 evecs9.
fn cad_la_sym3_eigen(m6, evals3, evecs9) {
    let A = cad_sim_alloc(72);
    if !A { return 0; }
    store64(A + 0, load64(m6 + 0));
    store64(A + 32, load64(m6 + 8));
    store64(A + 64, load64(m6 + 16));
    store64(A + 8, load64(m6 + 24));
    store64(A + 24, load64(m6 + 24));
    store64(A + 16, load64(m6 + 32));
    store64(A + 48, load64(m6 + 32));
    store64(A + 40, load64(m6 + 40));
    store64(A + 56, load64(m6 + 40));
    // Identity eigenvector matrix.
    let i = 0;
    while i < 9 { store64(evecs9 + i * 8, 0); i = i + 1; }
    store64(evecs9 + 0, cad_f64_one());
    store64(evecs9 + 32, cad_f64_one());
    store64(evecs9 + 64, cad_f64_one());
    let scale = f64_add(
        f64_add(cad_f64_abs(load64(A + 0)), cad_f64_abs(load64(A + 32))),
        cad_f64_abs(load64(A + 64))
    );
    let tol = f64_mul(scale, cad_f64_pow10(-12));
    if !f64_gt(tol, 0) { tol = cad_f64_pow10(-24); }
    let sweep = 0;
    let done = 0;
    while sweep < 50 && !done {
        // Largest off-diagonal element among (0,1), (0,2), (1,2).
        let p = 0; let q = 1;
        let max_off = cad_f64_abs(load64(A + 8));
        let v02 = cad_f64_abs(load64(A + 16));
        if f64_gt(v02, max_off) { max_off = v02; p = 0; q = 2; }
        let v12 = cad_f64_abs(load64(A + 40));
        if f64_gt(v12, max_off) { max_off = v12; p = 1; q = 2; }
        if f64_le(max_off, tol) {
            done = 1;
        } else {
            let app = load64(A + (p * 3 + p) * 8);
            let aqq = load64(A + (q * 3 + q) * 8);
            let apq = load64(A + (p * 3 + q) * 8);
            let phi = f64_mul(cad_f64_half(), f64_atan2(f64_mul(cad_f64_two(), apq), f64_sub(aqq, app)));
            let c = f64_cos(phi);
            let s = f64_sin(phi);
            // Update off-diagonal rows/cols k != p, q.
            let k = 0;
            while k < 3 {
                if k != p && k != q {
                    let akp = load64(A + (k * 3 + p) * 8);
                    let akq = load64(A + (k * 3 + q) * 8);
                    let nkp = f64_sub(f64_mul(c, akp), f64_mul(s, akq));
                    let nkq = f64_add(f64_mul(s, akp), f64_mul(c, akq));
                    store64(A + (k * 3 + p) * 8, nkp);
                    store64(A + (p * 3 + k) * 8, nkp);
                    store64(A + (k * 3 + q) * 8, nkq);
                    store64(A + (q * 3 + k) * 8, nkq);
                }
                k = k + 1;
            }
            let cc = f64_mul(c, c);
            let ss = f64_mul(s, s);
            let cs2 = f64_mul(cad_f64_two(), f64_mul(c, s));
            let npp = f64_sub(f64_add(f64_mul(cc, app), f64_mul(ss, aqq)), f64_mul(cs2, apq));
            let nqq = f64_add(f64_add(f64_mul(ss, app), f64_mul(cc, aqq)), f64_mul(cs2, apq));
            store64(A + (p * 3 + p) * 8, npp);
            store64(A + (q * 3 + q) * 8, nqq);
            store64(A + (p * 3 + q) * 8, 0);
            store64(A + (q * 3 + p) * 8, 0);
            // Accumulate eigenvectors: V <- V * J
            k = 0;
            while k < 3 {
                let vkp = load64(evecs9 + (k * 3 + p) * 8);
                let vkq = load64(evecs9 + (k * 3 + q) * 8);
                store64(evecs9 + (k * 3 + p) * 8, f64_sub(f64_mul(c, vkp), f64_mul(s, vkq)));
                store64(evecs9 + (k * 3 + q) * 8, f64_add(f64_mul(s, vkp), f64_mul(c, vkq)));
                k = k + 1;
            }
        }
        sweep = sweep + 1;
    }
    store64(evals3 + 0, load64(A + 0));
    store64(evals3 + 8, load64(A + 32));
    store64(evals3 + 16, load64(A + 64));
    cad_sim_free(A, 72);
    // Sort ascending (3-element bubble sort) keeping columns aligned.
    let a = 0;
    while a < 2 {
        let b = a + 1;
        while b < 3 {
            if f64_lt(load64(evals3 + b * 8), load64(evals3 + a * 8)) {
                let te = load64(evals3 + a * 8);
                store64(evals3 + a * 8, load64(evals3 + b * 8));
                store64(evals3 + b * 8, te);
                let r = 0;
                while r < 3 {
                    let pa = evecs9 + (r * 3 + a) * 8;
                    let pb = evecs9 + (r * 3 + b) * 8;
                    let tv = load64(pa); store64(pa, load64(pb)); store64(pb, tv);
                    r = r + 1;
                }
            }
            b = b + 1;
        }
        a = a + 1;
    }
    return 1;
}
