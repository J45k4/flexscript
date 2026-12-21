// Polar layers of the reactor and an unstable plasma front.
fn core(x,y,t,c){
 let r=rootq(x*x+y*y);
 let fire=smoothq((t-11640)*2);
 let f=smoke(x*4-t*3,y*4+t);
 let charge=145+smoothq(t-7700)/3+fire*2;
 if r<6900 {
  let a=ca(x);let b=ca(y);
  if a<b {a=ca(y);b=ca(x);}
  let angle=b*65536/(a+1);
  let ring=r*6;
  let l=plate(ring,angle+hash(ring>>12,17));
  if r<2820 {l=l/15;}
  if tri(angle/4)<240 {l=l/4;}
  if r>2800 && tri(angle)>390 {l=l+line((ring&4095)-670,31)*2;}
  c=steel(l/2);
 }
 let arc=r-2100-(mist(x*7+t*2,y*7)-2048)/5-(f-2048)/6;
 let v=cm(charge,line(arc,151)*5+line(arc,21)+line(r-2800,94)*9+line(r,11)*5);
 c=c+steel(cm(v,f*2));
 let front=r-cm(fire,14300)-(f-2048);
 let burn=cm(fire,line(front,16)*7+smoothq(1400-front)*3);
 return c+warm(cm(burn,cm(f*2,f*2)));
}
