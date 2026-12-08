/* Experimental folded-link shear. Blend the two endpoint transverse projectors
 * with the original middle director. For s=|a+b|^2 below c, w=2s/c-(s/c)^2.
 * w/s is a polynomial and is defined even for exactly opposite directors.
 * Energy is k/2 (|d|^2 - (w/s) H^2 - (1-w)(ha^2+hb^2)/2).
 * The two torques below are its orientation derivatives. */
static double fold_dot(const double x[3], const double y[3]) {
    return x[0] * y[0] + x[1] * y[1] + x[2] * y[2];
}
static void fold_cross(const double x[3], const double y[3], double out[3]) {
    for (int i = 0; i < 3; i++)
        out[i] = x[(i + 1) % 3] * y[(i + 2) % 3] - x[(i + 2) % 3] * y[(i + 1) % 3];
}
static int fold_shear(uint64_t a, uint64_t b, uint64_t ks, uint64_t cs) {
    double axes[2][3], d[3], u[3], omega[3], dv[3], cross[3];
    for (int j = 0; j < 3; j++) {
        axes[0][j] = fp(load64(a + 256 + 8 * j));
        axes[1][j] = fp(load64(b + 256 + 8 * j));
        u[j] = axes[0][j] + axes[1][j];
        d[j] = (double)fp(load64(b + 8 + 8 * j)) - fp(load64(a + 8 + 8 * j));
        omega[j] = .5 * ((double)fp(load64(b + 88 + 8 * j)) + fp(load64(a + 88 + 8 * j)));
        dv[j] = (double)fp(load64(b + 64 + 8 * j)) - fp(load64(a + 64 + 8 * j));
    }
    const double cutoff = .25, s = fold_dot(u, u), ratio = s / cutoff;
    const double mean = (2 - ratio) / cutoff, end = (1 - ratio) * (1 - ratio);
    const double wprime = 2 * (1 - ratio) / cutoff;
    const double ha = fold_dot(d, axes[0]), hb = fold_dot(d, axes[1]), h = ha + hb;
    const double shape = -h * h / (cutoff * cutoff) - wprime * .5 * (ha * ha + hb * hb);
    fold_cross(omega, d, cross);
    for (int j = 0; j < 3; j++)
        dv[j] -= cross[j];
    const double va = fold_dot(dv, axes[0]), vb = fold_dot(dv, axes[1]);
    double damping[3], torque_d[3];
    for (int j = 0; j < 3; j++) {
        damping[j] = fp(cs) * (dv[j] - mean * (va + vb) * u[j] -
                               .5 * end * (va * axes[0][j] + vb * axes[1][j]));
        double force =
            fp(ks) * (d[j] - mean * h * u[j] - .5 * end * (ha * axes[0][j] + hb * axes[1][j])) +
            damping[j];
        uint64_t f = bits((float)force);
        if (!ph_finite(f))
            return 0;
        store64(a + 144 + 8 * j, ph_add(load64(a + 144 + 8 * j), f));
        store64(b + 144 + 8 * j, ph_sub(load64(b + 144 + 8 * j), f));
    }
    fold_cross(d, damping, torque_d);
    for (int side = 0; side < 2; side++) {
        uint64_t body = side ? b : a;
        double dir[3], moment[3], local = mean * h + .5 * end * (side ? hb : ha);
        for (int j = 0; j < 3; j++)
            dir[j] = shape * axes[1 - side][j] + local * d[j];
        fold_cross(axes[side], dir, moment);
        for (int j = 0; j < 3; j++) {
            uint64_t torque = bits((float)(fp(ks) * moment[j] + .5 * torque_d[j]));
            if (!ph_finite(torque))
                return 0;
            store64(body + 168 + 8 * j, ph_add(load64(body + 168 + 8 * j), torque));
        }
    }
    return 1;
}
