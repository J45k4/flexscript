// Extruded raceways with intermittent clamps, screws and louvered inserts.
fn plate(s,v){
 let h=hash(s>>12,17);
 let q=v+3*h+cm(v,h)/2;
 let u=s&4095;let b=q&4095;
 let id=hash(s>>12,q>>12);
 let l=80+cm(id,id)/3;
 if h<1660 {
  let pipe=(s*3)&4095;
  l=45+line(pipe-1200,12)/2+line(pipe-3180,16)/5;
  if tri(q)>1660 {l=l/5+line(tri(q)-1730,51)/2;}
 }else{
  if tri(q)>1930 || tri(s)>1870 {l=25;}
  if tri(q)<1170 && tri(s)<1360 && id<1890 {l=25+line(tri(q*13),7)/11;}
  l=l+line(u-230,51)/2+line(b-169,90)/3;
  if ca(tri(s)-1480)+ca(tri(q)-1580)<145 {l=1360;}
 }
 return cm(l,2500+mist(s*15,v*3)/2);
}
fn bay(x,y,t){
 let b=x-cm(t,4730);
 let rib=tri(b/2);
 let cable=y+mist(b*3,2291)/4;
 let l=plate(y*12,b*3)/28;
 if tri(y+rib/2)>1770 {l=plate((y+rib/2)*26,b*2)/7;}
 if rib<365 {l=plate(b*24,y*3)/5+line(rib-290,150)/4;}
 if tri(cable)<195 {l=plate(cable*27,b*2)/5;}
 let haze=cm(mist(b,y),line(y+2200,3))/27;
 return steel(9+cm(l,1250+mist(b*2,y*2)/2)+haze);
}
fn breachPlate(x,y,k,age,c){
 let ay=ca(y);
 let crack=mist(x*21,y*4+k*7361)+mist(x*77,y*77)/3;
 let opening=smoothq((age+350)*5);
 let rim=ay-cm(opening,1180+crack/4);
 let fold=cm(opening,line(rim,8));
 let dx=x-cm(fold,1280+crack/6)+y/40;
 let panel=1120+hash(k,8)/8-ca(dx);
 let heat=0;
 if panel>0 && rim>0 {
  let q=dx*14+k*36917;let v=y*3+fold/2;
  let l=plate(q,v);
  if k&1 {
   let brace=tri(v+ca(dx)*2);
   if brace<390 {l=plate(brace*12,q);}
   l=l+line(dx,427)*2;
  }
  if panel<240 {l=plate(q/3,v/2)+line(panel-210,394)+line(panel,260);}
  l=cm(l,510+line(dx+570,13)+fold*2);
  c=steel(l);
  if k==4 {c=warm(l)+steel(line(ca(dx)-380,330)*2);}
  heat=cm(cm(opening,line(rim,53)),line(age,4))*(4+crack/780);
  c=c+warm(cm(cm(900+crack,line(ay,6)),line(age,7)));
 }
 if age> -350 && age<3300 && ay<4300 {
  let f=smoke(x*6-age*8+k*3901,y*6-age*2);
  let plume=cm(cm(f*2,f*2),cm(f*2,f*2));
  let g=cm(cm(line(ay-1320,11),line(x-800,5)),line(age,6));
  heat=heat+cm(cm(cm(plume,g),opening),smoothq((4650-ca(x))*3))*3;
 }
 return c+warm(heat)+rgb(heat*heat/58000,heat*heat/65000,heat*heat/81000);
}

// Inverse advection through independent layers of ejecta. Within each
// layer, only the fragment in the current spatial cell can cover the ray.
fn fragments(x,y,age,seed,c){
 let i=0;
 while i<12 {
  let h=hash(i,55+seed);
  let speed=2+(h>>9);
  let dx=x-((age*speed)>>1);
  let dy=ca(y)-((age*(1+(hash(i,103+seed)>>10)))>>1);
  let s=dx+137*i;let v=dy+811*i;
  let j=(s>>11)+i*31+seed;
  if y<0 {j=j+932;}
  let a=hash(j,v>>11);
  let b=hash(v>>11,j);
  let u=(s&2047)-302-(a*3>>3);
  let w=(v&2047)-302-(b*3>>3);
  if ca(u)+ca(w)<700 {
   let src=ca(dx-u)+ca(dy-w);
   let life=cm(smoothq((-age+3000)*3),smoothq((age+350)*9));
   let power=cm(life,smoothq(5850-src));
   if a<3170 {
    let d=ca(w-cm(u,700+b/3));
    let heat=cm(power,cm(line(d,1150),line(u,118)))*4;
    c=c+rgb(heat,cm(heat,650+b/3),heat/10);
   }else{
    let spin=tri(age*(2+(a&3))+b*12)-1024;
    let size=57+cm(b,b)/12;
    let face=w+((u*spin)>>10);
    let bevel=cm(size,power)-ca(u)-ca(face)*3;
    let cut=cm(size,power)/3+u+face;
    if cut<bevel {bevel=cut;}
    if a&1 {bevel=bevel-face;}
    if bevel>0 {
     let glow=cm(line(age,10),line(bevel,211)*3);
     let l=15+line(spin,80)+line(bevel,127)/5+line(face,350)/7;
     if face>0 {l=l/5;}
     c=steel(l)+warm(glow);
    }
   }
  }
  i=i+1;
 }
 return c;
}
