// Compare optimized integer predicates to simpler, independent checks.
import "cad/electrical/check.flex";

fn geom_perpendicular() {
    // Here both squared products fit in a word. Exercise fractional
    // tangencies as well as equality under both contact policies.
    let i=1;
    while i<240 {
        let dx=137*i%9973;let dy=79*i%1637;let radius=251*i%4001;
        let square=dx*dx+dy*dy;let target=square*radius*radius;
        let cross=cg_sqrt(target)-1;let j=0;
        while j<4 {
            m_assert(pc_perpendicular(cross,square,radius,1)==(cross*cross<target),"Strict edge separation");
            m_assert(pc_perpendicular(cross,square,radius,0)==(cross*cross<=target),"Inclusive physical contact");
            j=j+1;cross=cross+1;
        }
        i=i+1;
    }
    // A long diagonal would overflow both sides if squared directly.
    let len=1250000;let r=100000;
    m_assert(!pc_perpendicular(len*r,len*len,r,1) && pc_perpendicular(len*r,len*len,r,0),"Exact large-board tangent");
    m_assert(pc_perpendicular(len*r,len*len+1,r,1) && !pc_perpendicular(len*r+1,len*len+1,r,0),"Large-board residual");
}
fn geom_sweep() {
    let a=pc_item("a","track","A",1,cg_v(0,0,0),cg_v(4000,3000,0),100,0);
    let b=pc_item("b","pad","B",1,cg_v(1700,1900,0),cg_v(1700,1900,0),150,0);
    m_assert(!pc_pair_clearance(a,b,250) && pc_pair_clearance(b,a,251)
        && pc_measured_clearance(a,b,251)==250,"Exactly at the clearance limit");
    cg_j_int(b,"ax",1701);cg_j_int(b,"bx",1701);
    m_assert(pc_pair_clearance(a,b,250) && pc_measured_clearance(a,b,250)==249,"Sub-micrometre clearance shortfall");
    let rect=pc_land_axis("p","pad","P",1,1500,1000,1000,500,"rect",0);
    m_assert(pc_conducts(a,rect,100) && pc_conducts(rect,a,100),"Segment crosses a rectangle");
    let tiny=pc_item("p","track","D",1,cg_v(0,0,0),cg_v(100,0,0),50,0);
    let hole=pc_item("v","via","D",3,cg_v(0,0,0),cg_v(0,0,0),450,500);
    m_assert(!pc_conducts(tiny,hole,500),"Track contained in a drill does not conduct");
    cg_j_int(tiny,"bx",200);
    m_assert(pc_conducts(tiny,hole,500),"A track touching the barrel conducts");
}
fn geom_cells() {
    // For every painted row, independently compare the continuous obstacle
    // with each square. A free cell must never violate the geometric gap.
    let n=12;let grid=100;let cells=m_take(n*n);let i=0;
    let box=pc_land_axis("cell","cell","",1,0,0,100,100,"rect",0);
    while i<64 {
        let a=cg_v((i*797)%1601-200,(i*139)%1409-100,0);
        let b=cg_v((i*347)%1783-300,(i*971)%1699-250,0);
        if i%7==0 {store64(b,load64(a));}
        if i%11==0 {store64(b+8,load64(a+8));}
        let shape=pc_item("trace","track","D",1,a,b,100,0);
        let radius=30+(i*283)%333;let k=0;
        while k<n*n {store8(cells+k,1);k=k+1;}
        pcz_obstacle(grid,cells,n,n,shape,radius);
        k=0;
        while k<n*n {
            let x=(k%n)*grid;let y=(k/n)*grid;
            cg_j_int(box,"ax",x);cg_j_int(box,"ay",y);cg_j_int(box,"bx",x+grid);cg_j_int(box,"by",y+grid);
            m_assert(!load8(cells+k) || !pc_box_close(box,shape,radius,1),"Zone fill leaves continuous copper clearance");
            k=k+1;
        }
        i=i+1;
    }
}
fn main(argc,argv) {
    cg_begin();geom_perpendicular();geom_sweep();geom_cells();m_assert(!cg_error,cg_error);return 0;
}
