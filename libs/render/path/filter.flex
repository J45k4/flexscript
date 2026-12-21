import "math.flex";
fn pt_signed(x) {return ((x&65535)^32768)-32768;}
fn pt_delta(a,b) {return film_abs((a&65535)-(b&65535))+film_abs(((a>>16)&65535)-((b>>16)&65535))+film_abs((a>>32)-(b>>32));}
fn pt_luma(c) {return ((c&65535)+((c>>15)&131070)+(c>>32))>>2;}
fn pt_tap(dx) {if !dx {return 6;}if film_abs(dx)==1 {return 4;}return 1;}
// Cross-bilateral à trous. Only the scattered light is reconstructed,
// retaining the original direct texture, metal edges, flame and stars.
// The optional standalone filter also accepts external noisy beauty data.
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let p=gpu_launch_word(6)+index*8;let stride=count*8;
    let depth=load64(p);let c=load64(input+index*8);let mode=gpu_launch_word(7);
    if depth {
        let step=gpu_launch_word(5);let nx=index%w;let ny=index/w;
        let normal=load64(p+stride);let mat=load64(p+stride*2);let id=load64(p+stride*3);
        let span=3;if step==1 && mode {span=5;}
        let sum=0;let r=0;let g=0;let b=0;
        let peak=0;let peakWeight=0;let j=0;
        while j<span*span {
            let dx=j%span-span/2;let dy=j/span-span/2;
            let x=nx+dx*step;let y=ny+dy*step;
            if x>=0 && y>=0 && x<w && y<h {
                let neighbor=(x+y*w)*8;let k=gpu_launch_word(6)+neighbor;
                if load64(k+stride*3)==id && film_abs(depth-load64(k))<32+((depth*step)>>5) {
                    let n=load64(k+stride);
                    let dot=pt_signed(n)*pt_signed(normal)+pt_signed(n>>16)*pt_signed(normal>>16)+pt_signed(n>>32)*pt_signed(normal>>32);
                    let diff=pt_delta(mat,load64(k+stride*2));
                    if dot>241591910 && diff<2700 {
                        let other=load64(input+neighbor);
                        let weight=(dot-241591910)>>17;
                        weight=pt_ratio(weight*1100,1100+diff);
                        if !mode || step>1 {
                            let scale=820+pt_luma(c);if !mode {scale=1800;}
                            weight=pt_ratio(weight*scale,scale+pt_delta(c,other));
                        }
                        weight=weight*pt_tap(dx)*pt_tap(dy);
                        if pt_luma(other)>pt_luma(peak) {peak=other;peakWeight=weight;}
                        sum=sum+weight;
                        r=r+(other&65535)*weight;g=g+((other>>16)&65535)*weight;b=b+(other>>32)*weight;
                    }
                }
            }
            j=j+1;
        }
        if mode && step==1 && peakWeight && 2*peakWeight<sum {
            let others=r+2*g+b-4*pt_luma(peak)*peakWeight;
            if (pt_luma(peak)-480)*(sum-peakWeight)>others {
                sum=sum-peakWeight;
                r=r-(peak&65535)*peakWeight;g=g-((peak>>16)&65535)*peakWeight;b=b-(peak>>32)*peakWeight;
            }
        }
        if sum {c=film_pack(pt_ratio(r,sum),pt_ratio(g,sum),pt_ratio(b,sum));}
    }
    if mode&2 {c=film_sum(c,load64(p+stride*6));}
    store64(output+index*8,c);return 0;
}
fn main(){return 78;}
