import "passage.flex";
import "cut_shell.flex";
import "cut_bay.flex";
import "cut_core.flex";

fn section(u,v,t){
 let end=smoothq((t-8000)*3/4);
 let tilt=490-t*9/100;
 let scale=3850-cm(smoothq(t),960)+cm(end,1700);
 let nose=t*39/10;
 let x=cm(u+cm(v,tilt),scale)+1900-cm(smoothq(t),3100)-cm(end,2500);
 let y=cm(v-cm(u,tilt),scale)+mist(t*2,928)/4-500;
 let p=x+nose;
 let c=bay(p,y,t);
 let coreX=(p-49100)*17/10;
 if ca(coreX)<17000 && ca(y)<12000 {c=core(coreX,y,t,c);}
 let k=cap((p-1100)/9400,4);
 let dx=p-5800-9400*k;
 let age=(nose-5800-9400*k)*10/39;
 if ca(dx)<4660 {c=breachPlate(dx,y,k,age,c);}
 let shock=cm(line(age,9),line(dx,3));
 let flare=line((nose-5800)-9400*cap((nose-1100)/9400,4),2);
 c=droplet(x,y,t,flare+smoothq(t-8400),c);
 c=c+warm(cm(shock,390+line(y,116)*3));
 let source=cap((nose-3700)/9400,4)*9400+5800;
 let elapsed=(nose-source)*10/39;
 if elapsed> -350 {c=fragments(p-source,y,elapsed,source,c);}
 if source>5800 && elapsed<600 {c=fragments(p-source+9400,y,elapsed+2410,source-9400,c);}
 let flash=smoothq((t-13160)*5)*5;
 return c+rgb(flash,flash*3/4,flash/2);
}
fn kernel(index,input,output,count){
 if index>=count {return 0;}
 let w=gpu_launch_word(0);let h=gpu_launch_word(1);
 let u=((index%w)*2+1-w)*5000/h;
 let v=((index/w)*2+1-h)*5000/h;
 let c=0;
 if gpu_launch_word(3)==2 {c=passage(u,v,gpu_launch_word(2)-34000);}
 else {c=section(u,v,gpu_launch_word(2)-34000);}
 store64(output+index*8,outputq(c));
 return 0;
}
fn main(){return 78;}
