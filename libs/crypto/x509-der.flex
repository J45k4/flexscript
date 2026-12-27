// Internal X.509 DER primitives. [p,limit) is a caller-owned readable span.
// The parser never advances a pointer by an unchecked, attacker-supplied size.
import "common.flex";

// Only low tag numbers and definite, minimal lengths up to 3 octets are
// needed by this profile. Check small relative sizes before any pointer add.
fn x509_extent(remaining,width,n) {
    if width+n>remaining {return 0;}
    if (width==3 && n<128) || (width==4 && n<256) || (width==5 && n<65536) {return 0;}
    return width+n;
}

fn x509_size(p,n,tag) {
    if n<2 || tag==0 || (tag&31)==31 || load8(p)!=tag {return 0;}
    let b=load8(p+1);
    if b<128 {return x509_extent(n,2,b);}
    if b==129 && n>=3 {return x509_extent(n,3,load8(p+2));}
    if b==130 && n>=4 {
        return x509_extent(n,4,load8(p+2)*256+load8(p+3));
    }
    if b==131 && n>=5 {
        return x509_extent(n,5,load8(p+2)*65536+load8(p+3)*256+load8(p+4));
    }
    return 0;
}

// Return the exclusive end of the TLV, or zero.
fn x509_end(p,limit,tag) {
    if p<=0 || limit<p {return 0;}
    let size=x509_size(p,limit-p,tag);
    if !size {return 0;}
    return p+size;
}

// Call only after x509_end on the same immutable object has succeeded.
fn x509_header(p) {
    let b=load8(p+1);
    if b<128 {return 2;}
    return 2+(b&127);
}
fn x509_body(p) {return p+x509_header(p);}

// INTEGER contents. Unsigned values may have a leading 00 only to keep the
// next octet's sign bit clear. Zero is legal for pathLen but not for serials.
fn x509_uint(p,n,allow_zero) {
    if n<1 || load8(p)>=128 {return 0;}
    if load8(p) {return 1;}
    if n==1 {return allow_zero;}
    return load8(p+1)>=128;
}

// Each base-128 subidentifier must terminate and use its shortest encoding.
fn x509_oid(p,end) {
    if p>=end || end-p>128 {return 0;}
    let start=1;
    while p<end {
        let b=load8(p);
        if start && b==128 {return 0;}
        start=b<128;
        p=p+1;
    }
    return start;
}

// Match the complete canonical AlgorithmIdentifier contents, including
// the OID tags and lengths. Ed25519 and ecdsa-with-SHA256 have absent
// parameters. id-ecPublicKey requires precisely the named curve prime256v1.
fn x509_algorithm(p,end,public_key) {
    let n=end-p;
    if n==5 && load8(p)==6 && cr_load32be(p+1)==0x032b6570 {return 0x0807;}
    if public_key {
        if n==19 && load8(p)==6 && cr_load64be(p+1)==0x072a8648ce3d0201 &&
           load8(p+9)==6 && load8(p+10)==8 && cr_load64be(p+11)==0x2a8648ce3d030107 {return 0x0403;}
    }else if n==10 && load8(p)==6 && load8(p+1)==8 && cr_load64be(p+2)==0x2a8648ce3d040302 {return 0x0403;}
    return 0;
}

// Decode positive ECDSA INTEGERs into a caller-owned 64-byte r || s buffer.
// A null buffer requests a syntax check. The curve verifier checks the order.
fn x509_scalar(p,end,out) {
    let n=end-p;
    if !x509_uint(p,n,0) {return 0;}
    if !load8(p) {p=p+1;n=n-1;}
    if n>32 {return 0;}
    if out {cr_fill(out,0,32-n);cr_copy(out+32-n,p,n);}
    return 1;
}

fn x509_ecdsa(p,n,out) {
    if n<8 || n>72 || x509_end(p,p+n,48)!=p+n {return 0;}
    let r=x509_body(p);
    let s=x509_end(r,p+n,2);
    if !s || x509_end(s,p+n,2)!=p+n {return 0;}
    let tail=0;
    if out {tail=out+32;}
    return x509_scalar(x509_body(r),s,out) && x509_scalar(x509_body(s),p+n,tail);
}

// RFC 5280 times use seconds and Z. UTCTime covers 1950 through 2049,
// GeneralizedTime starts in 2050. No local time zone or clock dependencies.
fn x509_decimal_pair(p) {
    let a=load8(p)-48;
    let b=load8(p+1)-48;
    if a<0 || a>9 || b<0 || b>9 {return -1;}
    return a*10+b;
}

fn x509_month_days(year,month) {
    if month==2 {return 28+(year%4==0 && (year%100!=0 || year%400==0));}
    if month==4 || month==6 || month==9 || month==11 {return 30;}
    return 31;
}

fn x509_days_before(year) {
    let y=year-1;
    return 365*y+y/4-y/100+y/400;
}

// INT64_MIN cannot be a time in the supported calendar.
fn x509_time(tag,p,n) {
    if (tag!=23 || n!=13) && (tag!=24 || n!=15) {return 0x8000000000000000;}
    if load8(p+n-1)!=90 {return 0x8000000000000000;}
    let year=x509_decimal_pair(p);
    if year<0 {return 0x8000000000000000;}
    if tag==23 {
        if year>=50 {year=1900+year;}else {year=2000+year;}
    }else {
        p=p+2;
        let low=x509_decimal_pair(p);
        year=year*100+low;
        if low<0 || year<2050 {return 0x8000000000000000;}
    }
    let month=x509_decimal_pair(p+2);
    let day=x509_decimal_pair(p+4);
    let hour=x509_decimal_pair(p+6);
    let minute=x509_decimal_pair(p+8);
    let second=x509_decimal_pair(p+10);
    if month<1 || month>12 || day<1 || day>x509_month_days(year,month) ||
       hour<0 || hour>23 || minute<0 || minute>59 || second<0 || second>59 {
        return 0x8000000000000000;
    }
    let days=x509_days_before(year)-x509_days_before(1970)+day-1;
    let i=1;
    while i<month {days=days+x509_month_days(year,i);i=i+1;}
    return days*86400+hour*3600+minute*60+second;
}

fn x509_in_window(before,after,now) {
    return before!=0x8000000000000000 && after!=0x8000000000000000 && before<=now && now<=after;
}

fn x509_validity(p,end,now) {
    if p>=end {return 0;}
    let q=x509_end(p,end,load8(p));
    if !q || q>=end || x509_end(q,end,load8(q))!=end {return 0;}
    let before=x509_time(load8(p),x509_body(p),q-x509_body(p));
    let after=x509_time(load8(q),x509_body(q),end-x509_body(q));
    return x509_in_window(before,after,now);
}
