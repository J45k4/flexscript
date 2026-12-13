// Device-independent GPU page residency. Keys name immutable geometry pages;
// tickets distinguish successive uses of a physical slot. Devices report upload
// completion, while Flex owns admission, pinning and least-recently-used eviction.
// Bucket heads and links contain physical slot+1, so key zero needs no sentinel
// and virtual address growth never allocates one entry per possible page.
global gp_records=0;global gp_lookup=0;global gp_next=0;global gp_capacity=2048;
global gp_loss_epoch=0;
global gp_epoch=0;global gp_serial=0;global gp_evictions=0;global gp_uploads=0;
// References outlive frame epochs. Immutable uploads and resident cuts retain
// a physical ticket until their last GPU use, including while other consumers
// advance the common pool. Ticket checks prevent release after slot reuse.
global gp_refs=0;
// A failed admission proves every slot unavailable until a frame advances,
// a key leaves the pool, or its final retained reference is released. Existing
// keys still resolve and pin normally before this negative admission cache.
fn gp_admission() {return gp_records+2048*48;}
fn gp_search_steps() {if !gp_records {return 0;}return load64(gp_admission()+16);}
fn gp_full_hits() {if !gp_records {return 0;}return load64(gp_admission()+24);}

fn gp_retained(slot) {return gp_records && gp_refs && slot>=0 && slot<gp_capacity && load64(gp_refs+slot*16)==gp_ticket(slot) && load64(gp_refs+slot*16+8)>0;}
fn gp_retain(slot,ticket) {
 if !gp_records || slot<0 || slot>=gp_capacity || !load64(gp_records+slot*48+8) || gp_ticket(slot)!=ticket {return 0;}
 if !gp_refs {gp_refs=alloc(2048*16);}let r=gp_refs+slot*16;if load64(r)!=ticket {store64(r,ticket);store64(r+8,0);}let count=load64(r+8);if count>=65536 {return 0;}store64(r+8,count+1);return 1;
}
fn gp_release(slot,ticket) {
 if !gp_refs || slot<0 || slot>=gp_capacity || load64(gp_refs+slot*16)!=ticket || !gp_retained(slot) {return 0;}let p=gp_refs+slot*16+8;store64(p,load64(p)-1);if !load64(p) {store64(gp_admission(),-1);}return 1;
}
fn gp_reference_count(slot,ticket) {if !gp_records || slot<0 || slot>=gp_capacity || gp_ticket(slot)!=ticket || !gp_retained(slot) {return 0;}return load64(gp_refs+slot*16+8);}
fn gp_reference_forget(slot) {if gp_refs {if load64(gp_refs+slot*16+8) {store64(gp_admission(),-1);}store64(gp_refs+slot*16,0);store64(gp_refs+slot*16+8,0);}return 0;}
fn gp_init() {if !gp_records {gp_records=alloc(2048*48+32);store64(gp_admission(),-1);gp_lookup=alloc(4096*8);gp_next=alloc(2048*8);}return 0;}
fn gp_index_bytes() {if !gp_lookup {return 0;}return (4096+2048)*8;}
fn gp_bucket(key) {return ((key^(key>>11)^(key>>23))*2654435761)&4095;}
fn gp_link(slot) {let head=gp_lookup+gp_bucket(load64(gp_records+slot*48))*8;store64(gp_next+slot*8,load64(head));store64(head,slot+1);return 0;}
fn gp_unlink(slot) {
 let link=gp_lookup+gp_bucket(load64(gp_records+slot*48))*8;let item=load64(link);
 while item {if item==slot+1 {gp_loss_epoch=gp_loss_epoch+1;store64(link,load64(gp_next+slot*8));store64(gp_next+slot*8,0);return 0;}link=gp_next+(item-1)*8;item=load64(link);}
 return 0;
}
fn gp_limit(which) {if which==0 {return gp_capacity;}return 128;}
fn gp_config(capacity) {if capacity<1 || capacity>2048 || gp_records {return 0;}gp_capacity=capacity;return 1;}
fn gp_begin() {gp_init();gp_epoch=gp_epoch+1;return 0;}
fn gp_find(key) {if !gp_lookup || key<0 {return -1;}let item=load64(gp_lookup+gp_bucket(key)*8);while item {let slot=item-1;let r=gp_records+slot*48;if load64(r+8) && load64(r)==key {return slot;}item=load64(gp_next+slot*8);}return -1;}
fn gp_pin(key) {let slot=gp_find(key);if slot>=0 {let r=gp_records+slot*48;store64(r+24,gp_epoch);store64(r+32,gp_epoch);}return slot;}
fn gp_ready(key) {let slot=gp_find(key);if slot>=0 && load64(gp_records+slot*48+8)==2 {return slot;}return -1;}
fn gp_admit(key,count) {
 if key<0 || count<1 || count>128 {return -1;}gp_init();let slot=gp_find(key);if slot>=0 {gp_pin(key);return slot;}
 let admission=gp_admission();if load64(admission)==gp_epoch && load64(admission+8)==gp_loss_epoch {store64(admission+24,load64(admission+24)+1);return -1;}
 let best=-1;let oldest=9223372036854775807;let i=0;while i<gp_capacity {let r=gp_records+i*48;
  store64(admission+16,load64(admission+16)+1);
  if !load64(r+8) {best=i;i=gp_capacity;}else {if !gp_retained(i) && load64(r+24)!=gp_epoch && load64(r+32)<oldest {best=i;oldest=load64(r+32);}i=i+1;}
 }
 if best<0 {store64(admission,gp_epoch);store64(admission+8,gp_loss_epoch);return -1;}let r=gp_records+best*48;if load64(r+8) {gp_unlink(best);gp_evictions=gp_evictions+1;}
 gp_reference_forget(best);gp_serial=gp_serial+1;store64(r,key);store64(r+8,1);store64(r+16,gp_serial);store64(r+24,gp_epoch);store64(r+32,gp_epoch);store64(r+40,count);gp_link(best);return best;
}
fn gp_ticket(slot) {if !gp_records || slot<0 || slot>=gp_capacity {return 0;}return load64(gp_records+slot*48+16);}
fn gp_valid(slot,ticket) {if !gp_records || slot<0 || slot>=gp_capacity {return 0;}let r=gp_records+slot*48;return load64(r+8)==1 && load64(r+16)==ticket;}
fn gp_cancel(slot,ticket) {if !gp_valid(slot,ticket) {return 0;}let r=gp_records+slot*48;gp_unlink(slot);gp_reference_forget(slot);store64(r+8,0);return 1;}
fn gp_complete(slot,ticket) {if !gp_valid(slot,ticket) {return 0;}store64(gp_records+slot*48+8,2);gp_uploads=gp_uploads+1;return 1;}
fn gp_forget_group(owner,stride) {if !gp_lookup || owner<0 || stride<1 {return 0;}let slot=0;while slot<gp_capacity {let r=gp_records+slot*48;if load64(r+8) && load64(r)/stride==owner {gp_unlink(slot);gp_reference_forget(slot);store64(r+8,0);}slot=slot+1;}return 0;}
fn gp_stat(which) {if which==0 {return gp_evictions;}if which==1 {return gp_uploads;}let count=0;if !gp_records {return 0;}let i=0;while i<gp_capacity {if load64(gp_records+i*48+8) {count=count+1;}i=i+1;}return count;}
