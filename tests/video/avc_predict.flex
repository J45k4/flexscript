// Scalar oracle for the packed prediction paths used by both codec directions.
import "../../scripts/lib/host.flex";
import "../../libs/video/avc_predict.flex";

// H.264 section 8.3, progressive 8-bit 4:2:0 intra prediction.
// Reference index zero is the northwest corner. Positive indices run
// along the top and negative ones down the left. Transpose for modes 6/8.
fn ref_ref(p,s,k,transpose,tr) {
    if transpose {k=-k;}
    if k==0 {return load8(p-s-1);}
    if k<0 {if k< -4 {k=-4;}return load8(p-1+(-k-1)*s);}
    if k>8 {k=8;}
    if k>4 && !tr {k=4;}
    return load8(p-s+k-1);
}
fn ref_angular(p,s,mode,x,y,tr) {
    let swap=mode==6 || mode==8;
    if swap {let t=x;x=y;y=t;}
    let k=0;let half=0;
    if mode==3 {k=x+y+2;}
    else if mode==4 {k=x-y;}
    else if mode<=6 {
        let z=2*x-y;
        if z<0 {k=z+1;}
        else {k=(z+1)/2;half=!(z&1);}
    }else {
        k=x+y/2+1;half=!(y&1);
        if !half {k=k+1;}
    }
    let b=ref_ref(p,s,k,swap,tr);let c=ref_ref(p,s,k+1,swap,tr);
    if half {return (b+c+1)/2;}
    return (ref_ref(p,s,k-1,swap,tr)+2*b+c+2)/4;
}
fn ref_dc(p,s,n,left,top) {
    if !left && !top {return 128;}
    let sum=0;let i=0;
    while i<n {
        if top {sum=sum+load8(p-s+i);}
        if left {sum=sum+load8(p-1+i*s);}
        i=i+1;
    }
    if left && top {n=n*2;}
    return (sum+n/2)/n;
}
fn ref_pred4(p,s,mode,left,top,tl,tr) {
    if mode<0 || mode>8 {return 0;}
    if (mode==0 || mode==3 || mode==7) && !top {return 0;}
    if (mode==1 || mode==8) && !left {return 0;}
    if mode>=4 && mode<=6 && !(top && left && tl) {return 0;}
    let dc=0;if mode==2 {dc=ref_dc(p,s,4,left,top);}
    let y=0;
    while y<4 {
        let x=0;
        while x<4 {
            let v=dc;
            if mode==0 {v=load8(p-s+x);}
            else if mode==1 {v=load8(p+y*s-1);}
            else if mode>2 {v=ref_angular(p,s,mode,x,y,tr);}
            store8(p+y*s+x,v);x=x+1;
        }
        y=y+1;
    }
    return 1;
}

fn main() {
    let p=h_take(96);let q=h_take(96);let seed=191;let t=0;
    while t<512 {
        let i=0;
        while i<96 {
            seed=(seed*1664525+1013904223)&4294967295;
            store8(p+i,seed>>24);i=i+1;
        }
        let edges=0;
        while edges<16 {
            let mode=0;
            while mode<9 {
                let left=edges&1;let top=(edges>>1)&1;let tl=(edges>>2)&1;let tr=edges>>3;
                bytes_copy(q,p,96);
                let a=ref_pred4(q+17,16,mode,left,top,tl,tr);
                let b=avc_pred4(p+17,16,mode,left,top,tl,tr);
                h_assert(a==b && h_bytes(p,q,96),"packed 4x4 predictor mismatch");
                mode=mode+1;
            }
            edges=edges+1;
        }
        t=t+1;
    }
    return 0;
}
