// Four-neighbor s-t cut with implicit terminals. One node is 16 bytes
// (signed excess, 32-bit height, four 8-bit residual capacities). Its
// neighbors are left, right, up, down. The BFS/FIFO queue uses 4 bytes
// per node. A positive excess favors background, a deficit foreground.
fn im_seg_step(dir,row) {
    if dir==0 {return -16;}
    if dir==1 {return 16;}
    if dir==2 {return -row;}
    return row;
}

// Each pair starts with equal capacities in both directions. Immediately
// cancel any opposite terminal costs across it. The two residuals always
// sum to twice the weight, at most 192.
fn im_seg_edge(p,q,dir,diff) {
    let weight=1+95*1200/(1200+diff);
    let a=load64(p);let b=load64(q);let flow=0;
    if a>0 && b<0 {
        flow=weight;
        if a<flow {flow=a;}
        if -b<flow {flow= -b;}
    }else if a<0 && b>0 {
        flow= -weight;
        if a>flow {flow=a;}
        if -b>flow {flow= -b;}
    }
    if flow {store64(p,a-flow);store64(q,b+flow);}
    store8(p+12+dir,weight-flow);
    store8(q+12+(dir^1),weight+flow);
    return 0;
}

fn im_seg_graph(nodes,i,model,labels,x,y,w,h,bias) {
    let iw=image_width(i);let ih=image_height(i);
    let stride=image_stride(i);let alpha=image_has_alpha(i);
    let marks=0;let pitch=0;
    if labels {marks=image_pixels(labels);pitch=image_stride(labels);}
    let node=nodes;
    let row=y;
    while row<y+h {
        let p=image_pixels(i)+row*stride+x*4;
        let col=x;
        while col<x+w {
            let v=im_seg_color(p,alpha);
            let label= -1;
            if marks {label=im_seg_label(marks+row*pitch+col*4);}
            // A hard stroke costs more to violate than all four incident
            // edges together. Fully transparent pixels default to background.
            let cost=512;
            if label==1 {cost= -512;}
            else if label<0 && v {
                let texture=im_seg_texture(p,v,col,row,iw,ih,stride,alpha);
                cost=bias+256-load8(model+im_seg_rgb(v))-load8(model+texture);
            }
            store64(node,cost);store64(node+8,0);
            if col>x {im_seg_edge(node,node-16,0,im_seg_diff(v,im_seg_color(p-4,alpha)));}
            if row>y {im_seg_edge(node,node-w*16,2,im_seg_diff(v,im_seg_color(p-stride,alpha)));}
            node=node+16;p=p+4;col=col+1;
        }
        row=row+1;
    }
    return 0;
}

// Reverse residual BFS from all remaining foreground deficits. Height n
// means unreachable. Collect reachable supplies in increasing height order
// by compacting the BFS queue in place.
fn im_seg_relabel(nodes,queue,row,n) {
    let end=nodes+n*16;
    let p=nodes;let count=0;
    while p<end {
        if load64(p)<0 {
            bytes_store32(p+8,0);
            bytes_store32(queue+count*4,p-nodes);
            count=count+1;
        }else {bytes_store32(p+8,n);}
        p=p+16;
    }
    let at=0;let active=0;
    while at<count {
        p=nodes+bytes_load32(queue+at*4);
        if load64(p)>0 {bytes_store32(queue+active*4,p-nodes);active=active+1;}
        let next=bytes_load32(p+8)+1;
        let dir=0;
        while dir<4 {
            let q=p+im_seg_step(dir,row);
            // No edge crosses the left/right row ends.
            if q>=nodes && q<end && bytes_load32(q+8)==n && load8(q+12+(dir^1)) {
                bytes_store32(q+8,next);
                bytes_store32(queue+count*4,q-nodes);
                count=count+1;
            }
            dir=dir+1;
        }
        at=at+1;
    }
    return active;
}

// FIFO push-relabel. Supplies disconnected from all deficits can remain
// in place. The final reverse BFS selects the minimum foreground side of
// a minimum cut, so ties consistently resolve to background.
fn im_seg_cut(nodes,w,h) {
    let n=w*h;let row=w*16;let queue=nodes+n*16;
    while 1 {
        let active=im_seg_relabel(nodes,queue,row,n);
        if !active {return 0;}
        let head=0;let tail=active;
        let budget=3*n;
        while active && budget>0 {
            let p=nodes+bytes_load32(queue+head*4);
            head=head+1;if head==n {head=0;}
            active=active-1;
            let excess=load64(p);let height=bytes_load32(p+8);
            while excess>0 && height<n {
                let next=n;
                let dir=0;
                while dir<4 && excess>0 {
                    let cap=load8(p+12+dir);
                    if cap {
                        let q=p+im_seg_step(dir,row);
                        let other=bytes_load32(q+8);
                        if height==other+1 {
                            let push=cap;
                            if excess<push {push=excess;}
                            store8(p+12+dir,cap-push);
                            let reverse=q+12+(dir^1);
                            store8(reverse,load8(reverse)+push);
                            let old=load64(q);
                            store64(q,old+push);
                            if old<=0 && old+push>0 {
                                bytes_store32(queue+tail*4,q-nodes);
                                tail=tail+1;if tail==n {tail=0;}
                                active=active+1;
                            }
                            excess=excess-push;
                        }else if other+1<next {next=other+1;}
                    }
                    dir=dir+1;
                }
                if excess {height=next;bytes_store32(p+8,height);}
                budget=budget-1;
            }
            store64(p,excess);
        }
    }
    return 0;
}
