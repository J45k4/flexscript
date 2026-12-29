// Alternate native entry point for the SDK host's vector JSON representation.
import "../host.flex";
import "client.flex";
import "auth.flex";
import "host-json.flex";

fn cx_mark() {return h_mark();}
fn cx_reset(mark) {return h_reset(mark);}
fn cx_clear_cache(mark) {
    let b=h_blocks;
    while b!=mark {cx_zero(b+16,load64(b+8)-16);b=load64(b);}
    return h_reset(mark);
}
// The host writer allows 128 MiB. The transport applies its smaller wire
// limit to the encoded bytes, before copying or dispatching the request.
fn cx_encodable(body) {return agj_kind(body)==4;}
