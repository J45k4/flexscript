import "agent/host.flex";
import "checks.flex";

fn test_responses_roundtrip() {return ac_collie();}
fn test_multiple_tools() {return ac_batch();}
fn test_chat_completions() {return ac_kennel();}
fn test_host_projection() {return ac_projection();}
