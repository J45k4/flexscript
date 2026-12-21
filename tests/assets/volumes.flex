// File and array round trips for scalar FloatGrid archives. Confirm the
// reader never uses the density mask to address a different channel.
import "../../libs/assets/vdb-read.flex";
import "check.flex";

fn read_lattice() {
    let n=29*13*19;let bytes=n*8;let src=h_zero(h_take(3*bytes),3*bytes);
    let dst=h_take(bytes);let small=h_take(24);ax_xyz(small,0,657,137438953471);
    let fields=h_take(4*72);
    asset_vdb_grid(fields,"density",src,29,13,19,-7,-13,4091,65536);
    asset_vdb_grid(fields+72,"heat",src+bytes,29,13,19,-7,-13,4091,65536);
    asset_vdb_grid(fields+144,"fuel",src+2*bytes,29,13,19,-7,-13,4091,65536);
    asset_vdb_grid(fields+216,"glow",small,3,1,1,2147483645,-2147483648,0,397);
    let i=0;
    while i<n {
        if i%7 {store64(src+i*8,i*41+1);}
        if !(i%47) {store64(src+bytes+i*8,1048560-i*13);}
        i=i+1;
    }
    let file=output("roundtrip.vdb");
    check(asset_vdb_write_grids(file,fields,4),"multi-root and mixed scales");
    let r=asset_vdb_reader(file);
    check(r && asset_vdb_count(r)==4 && ax_same(asset_vdb_name(r,1),"heat") &&
        !asset_vdb_name(r,-1) && !asset_vdb_name(r,4),"directory bounds");
    check(asset_vdb_voxel(r,"glow")==397 && asset_vdb_voxel(r,"fuel")==65536 &&
        !asset_vdb_voxel(r,"none") && !asset_vdb_samples(r,"none") && asset_vdb_active(r,"none")== -1,
        "Q16 scale and absent grids");
    check(asset_vdb_active(r,"fuel")==0 && asset_vdb_samples(r,"fuel"),"empty field");
    i=0;while i<3 {
        let grid=fields+i*72;store64(grid+8,dst);store64(dst,65536);
        check(asset_vdb_read(r,grid) && h_bytes(src+bytes*i,dst,bytes),"X-fastest dense values");
        i=i+1;
    }
    let sparse=asset_vdb_samples(r,"glow");
    check(sparse && sparse==asset_vdb_samples(r,"glow") && asset_vdb_active(r,"glow")==2 &&
        xyz_is(sparse,2147483646,-2147483648,0) && load64(sparse+24)==657 &&
        xyz_is(sparse+32,2147483647,-2147483648,0) && load64(sparse+56)==137438953471,
        "signed limits and sparse channel caching");
    store64(dst,1234567);store64(fields+16,28);
    check(!asset_vdb_read(r,fields) && load64(dst)==1234567,"no silently cropped sites");
    store64(fields+16,29);store64(fields+64,32768);
    check(!asset_vdb_read(r,fields) && load64(dst)==1234567,"scale mismatch preserves output");
    store64(fields+16,0);
    check(!asset_vdb_read(r,fields) && !asset_vdb_read(0,0) && !asset_vdb_samples(0,"fuel") &&
        !asset_vdb_reader("") && !asset_vdb_count(0) && !asset_vdb_drop(0),"empty arguments");
    asset_vdb_drop(r);return 1;
}

fn invalid_tree(file,p,n) {
    h_save_bytes(file,p,n,420);
    let r=asset_vdb_reader(file);
    let rejected=!r || (!asset_vdb_samples(r,"density") && !asset_vdb_samples(r,"density"));
    asset_vdb_drop(r);return rejected;
}
fn damaged_lattice() {
    let file=output("reject-grid.vdb");let data=h_zero(h_take(128),128);store64(data+24,65536);
    check(asset_vdb_write_dense(file,data,16,1,1,0,0,0,65536),"single active site");
    let p=h_read(file);let n=h_file_size;let blocks=load64(p+108);
    let root=blocks-64-1025-8193-12;
    check(root>200 && blocks+69==n,"one compact branch");
    check(invalid_tree(file,p,n-1) && invalid_tree(file,p,64),"truncation");
    let offsets=h_take(24);ax_copy(offsets,p+100,24);
    let i=0;while i<24 {
        store64(p+100+i,-1);check(invalid_tree(file,p,n),"negative grid offset");
        ax_copy(p+100,offsets,24);i=i+8;
    }
    store64(p+108,blocks-1);check(invalid_tree(file,p,n),"inconsistent topology extent");ax_copy(p+100,offsets,24);
    store8(p+124,1);check(invalid_tree(file,p,n),"unsupported compression");store8(p+124,2);
    store8(p+root,7);check(invalid_tree(file,p,n),"unaligned origin");store8(p+root,0);
    store8(p+root+12+4096,1);check(invalid_tree(file,p,n),"nonzero background tile");store8(p+root+12+4096,0);
    store8(p+root+12,0);check(invalid_tree(file,p,n),"empty root");store8(p+root+12,1);
    store8(p+blocks+64,1);check(invalid_tree(file,p,n),"leaf metadata");store8(p+blocks+64,0);
    let byte=load8(p+blocks);store8(p+blocks,byte^1);
    check(invalid_tree(file,p,n),"different block and leaf masks");
    store8(p+blocks-64,byte^1);check(invalid_tree(file,p,n),"too many active values");
    store8(p+blocks,byte);store8(p+blocks-64,byte);
    gpu_store_u32(p+n-4,0x7fc00000);check(invalid_tree(file,p,n),"NaN site");
    gpu_store_u32(p+n-4,0xbf800000);check(invalid_tree(file,p,n),"negative density");
    gpu_store_u32(p+n-4,0);check(invalid_tree(file,p,n),"active zero");
    gpu_store_u32(p+n-4,0x3f800000);check(!invalid_tree(file,p,n),"restored fixture");
    // Make the second grid's name collide with the first.
    let fields=h_take(32);ax_xyz(fields,"heat",data,"fuel");store64(fields+24,data);
    check(asset_vdb_write_fields(file,fields,2,16,1,1,0,0,0,65536),"two names");
    p=h_read(file);n=h_file_size;let next=load64(p+113);
    h_assert(next>0 && next<n-8 && ax_word32(p+next)==4,"second descriptor");
    ax_copy(p+next+4,"heat",4);h_save_bytes(file,p,n,420);
    check(!asset_vdb_reader(file),"reject repeated names");
    return 1;
}
fn main() {read_lattice();damaged_lattice();return checked("OpenVDB playback");}
