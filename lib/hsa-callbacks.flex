// Native HSA enumeration needs two SysV callbacks.
fn hsa_prepare_callbacks() {
    hsa_cb_agent = native_callback(hsa_agent_cb);
    hsa_cb_pool = native_callback(hsa_pool_cb);
    return hsa_cb_agent && hsa_cb_pool;
}
