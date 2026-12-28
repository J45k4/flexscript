import "native-proofs.flex";

// Use the same sources and interpreter for both native architectures.
fn tn_expression_names() {
    let names=h_args("add","difference","less","branch","affine","bitmap");
    h_add(names,"locals");h_add(names,"select");h_add(names,"logical");h_add(names,"literals");
    h_add(names,"nested");h_add(names,"scale");h_add(names,"eq");h_add(names,"ordered");
    h_add(names,"product");h_add(names,"divide");h_add(names,"remainder");h_add(names,"thresholds");
    h_add(names,"long-branch");h_add(names,"quotient");h_add(names,"residue");
    return names;
}
fn tn_oracle(driver) {
    return h_replace(h_replace(driver,"native_callback(subject)","0"),"ffi_call(callback,","subject(");
}
fn tn_vector(source,oracle) {
    t_program(h_cat3(source,"\n",oracle));
    let vm=h_ok(h_args(t_compiler,"run","--interpret","--restricted","--ir-opt=none",t_fixture));
    t_assert(h_size(load64(vm+16))==4096,"expected 512 full words from the source interpreter");
    return h_out(vm);
}
fn tn_arm_driver(oracle) {
    let arm=h_replace(oracle,"syscall(1,1,output","syscall(64,1,output");
    t_assert(!h_equal(arm,oracle),"missing write syscall in the driver");
    return arm;
}
fn tn_verify_image(file,status) {
    return tn_verify_options(file,status,"--budget=800000000");
}
