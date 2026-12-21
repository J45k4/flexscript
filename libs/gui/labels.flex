// Scalar helpers for short, bounded labels. No window or font dependencies.
fn label_min(a,b){if a<b{return a;}return b;}
fn label_max(a,b){if a>b{return a;}return b;}
fn label_abs(a){if a<0{return -a;}return a;}
fn label_clamp(n,low,high){return label_min(high,label_max(low,n));}
fn label_round(n,d){if n<0{return -((-n+d/2)/d);}return (n+d/2)/d;}
fn label_len(p){let n=0;while load8(p+n){n=n+1;}return n;}
fn label_copy_text(out,text,capacity){
    let n=0;while n+1<capacity && load8(text+n){store8(out+n,load8(text+n));n=n+1;}
    store8(out+n,0);return n;
}
fn label_dec(out,value,digits){
    let at=0;if value<0{store8(out,45);at=1;value=-value;}
    let n=value;let places=1;while n>=10{n=n/10;places=places+1;}
    places=label_max(places,digits);let i=places;
    while i>0{i=i-1;store8(out+at+i,48+value%10);value=value/10;}
    store8(out+at+places,0);return at+places;
}
