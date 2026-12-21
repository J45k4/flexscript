import "cut_math.flex";
// Reflect the service gantry, overhead strips and firelight in the analytic
// surface normal of the tapered shell. The viewing direction is along Z.
fn shell(u,y,z,t,flare){
 let a=cm(cm(u,u),4*u-12288)*1654>>12;
 let len=rootq(a*a+y*y+z*z);
 if len<8{return rgb(7000,6500,6000);}
 let nz=z*4096/len;
 let ry=cm(2*nz,y*4096/len);
 let rx=cm(2*nz,a*4096/len);
 let rz=cm(2*nz,nz)-4096;
 let v=ry+cm(rx,670)+cm(rz,290)+mist(t*2,201)/8-260;
 let wall=tri(rx*3+rz+t*3);
 let sky=ca(v+1450);
 let l=15+line(sky,3)/4+line(v-2900,4)/5+line(rz+3850,12);
 if v< -530 {l=l+170+line(v+3200,2)/4;}
 if wall<370 {l=l/3;}
 l=l+line(wall-380,90)/5;
 let glint=line(v+1870,93)+line(v+1990,110)+line(v-2090,112)/3;
 if tri(rx*19+rz*7+t*8)<240 {glint=glint/6;}
 let rim=4096-cap(nz,4096);
 let edge=cm(rim,cm(rim,rim));
 let light=cm(line(rx-1670,10),line(v+1670,19))*7;
 let hot=cm(550+flare,line(rx-3300,6));
 let g=glint*3/5+light/2+cm(hot,120+line(v,17)*2)/3;
 let strip=line(rz-400+cm(rx,1440),65);
 let base=l/11+edge+line(v-130,69)/21+line(rim-2910,31)/5+strip/5;
 return rgb(base+g,base+cm(g,3250),base+cm(g,2210))+steel(line(v-3300,17)/15);
}
fn droplet(x,y,t,flare,c){
 let u=4096+cm(x,3424);
 if u>0 && u<4096 {
  let r=cm(4026,cm(u,rootq(u*(4096-u))));
  if ca(y)<r {return shell(u,y,rootq(r*r-y*y),t,flare);}
 }
 if x< -2700 {
  let v=cm(line(y,52)+line(y,260)*3,line(x+4860,2));
  return c+rgb(v/2,v/3,v);
 }
 return c;
}
