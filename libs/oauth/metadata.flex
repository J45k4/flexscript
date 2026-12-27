import "../json/nodes.flex";

// Default endpoint layout for public code + S256 clients. Applications
// with custom paths can replace the corresponding JSON fields via j_put.
fn oauth_server_metadata(origin, scopes) {
    let out = j_object();
    j_add(out, "issuer", j_text(origin));
    j_add(out, "authorization_endpoint", j_text(m_cat(origin, "/oauth/authorize")));
    j_add(out, "registration_endpoint", j_text(m_cat(origin, "/oauth/register")));
    j_add(out, "token_endpoint", j_text(m_cat(origin, "/oauth/token")));
    j_add(out, "revocation_endpoint", j_text(m_cat(origin, "/oauth/revoke")));
    j_add(out, "response_types_supported", j_split("code", 32));
    j_add(out, "grant_types_supported", j_split("authorization_code refresh_token", 32));
    j_add(out, "token_endpoint_auth_methods_supported", j_split("none", 32));
    j_add(out, "revocation_endpoint_auth_methods_supported", j_split("none", 32));
    j_add(out, "code_challenge_methods_supported", j_split("S256", 32));
    j_add(out, "authorization_response_iss_parameter_supported", j_boolean(1));
    j_add(out, "scopes_supported", j_split(scopes, 32));
    return out;
}

fn oauth_resource_metadata(origin, resource, scopes) {
    let out = j_object();
    j_add(out, "resource", j_text(resource));
    j_add(out, "authorization_servers", j_split(origin, 32));
    j_add(out, "scopes_supported", j_split(scopes, 32));
    return out;
}
