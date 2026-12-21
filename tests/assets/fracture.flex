import "../../libs/assets/geometry.flex";
import "check.flex";

global fracture_state=921;
fn sample_site() {
    fracture_state=(fracture_state*1103515245+12345)&2147483647;
    return (fracture_state>>14)-65536;
}
fn pieces(box,sites,count) {
    let i=0;let volume=0;
    while i<count {
        let a=asset_voronoi_cell(box,sites,count,i,2);
        h_assert(a && asset_count(a) && asset_is_closed(a),"nonempty closed Voronoi piece");
        let v=asset_volume_q16(a);h_assert(v>0,"outward Voronoi cell");
        volume=volume+v;asset_free(a);i=i+1;
    }
    return volume;
}
fn main() {
    let src=asset_box(131072,131072,131072);let mat=asset_create(0,1);
    let box=asset_join(src,mat);asset_free(src);asset_free(mat);
    let open=asset_clip(box,65536,0,0,0);
    check(asset_count(open)==14 && !asset_is_closed(open),"open plane cut");
    let i=0;let found=0;while i<asset_count(open) {
        let j=0;while j<3 {
            let p=asset_triangle(open,i)+24*j;h_assert(load64(p)<=0,"retained half-space");
            let uv=asset_uv(open,i,j);
            if !load64(p) && (load64(uv)==32768 || load64(uv+8)==32768) {found=1;}
            j=j+1;
        }
        i=i+1;
    }
    check(found && !asset_clip_solid(open,0,65536,0,0,2),"interpolated UV and open input rejection");asset_free(open);
    let closed=asset_clip_solid(box,65536,0,0,0,2);
    check(asset_is_closed(closed) && asset_volume_q16(closed)==262144,"closed half box");
    i=0;let caps=0;while i<asset_count(closed) {
        if load64(asset_triangle(closed,i)+72)==2 {
            caps=caps+1;h_assert(xyz_is(asset_normal(closed,i,0),65536,0,0) && asset_attributes(closed,i)==3,"cap attributes");
        }
        i=i+1;
    }
    check(caps>0,"cap material");asset_free(closed);
    closed=asset_clip_solid(box,65536,65536,0,0,2);
    check(asset_is_closed(closed) && asset_volume_q16(closed)==262144,"cut along existing edges");asset_free(closed);
    closed=asset_clip_solid(box,65536,0,0,-65536,2);
    check(closed && !asset_count(closed),"empty solid is distinct from failure");asset_free(closed);
    check(!asset_clip(box,0,0,0,0) && !asset_clip_solid(box,1,1,1,0,3),"invalid planes and cap IDs");
    let sites=h_take(24*36);ax_xyz(sites,-32768,-32768,0);ax_xyz(sites+24,32768,-32768,0);
    ax_xyz(sites+48,-32768,32768,0);ax_xyz(sites+72,32768,32768,0);
    check(pieces(box,sites,4)==524288,"axis-aligned four-way fracture preserves volume");
    ax_copy(sites+24,sites,24);
    check(!asset_voronoi_cell(box,sites,4,0,2) && !asset_voronoi_cell(box,sites,4,4,2),"duplicate sites and index guard");
    let round=0;
    while round<80 {
        let n=3+round%8;i=0;
        while i<n {ax_xyz(sites+24*i,sample_site(),sample_site(),sample_site());i=i+1;}
        check(near(pieces(box,sites,n),524288,8),"oblique cells preserve combined volume");
        round=round+1;
    }
    asset_free(box);return checked("Clipping and Voronoi fracture");
}
