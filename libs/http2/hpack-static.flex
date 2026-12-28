// RFC 7541 Appendix A. Each row has a terminated name and a terminated
// value. The compiler provides the last terminator even for empty values.
fn hpk_static(i) {
    if i==1 {return ":authority\0";}
    if i==2 {return ":method\0GET";}
    if i==3 {return ":method\0POST";}
    if i==4 {return ":path\0/";}
    if i==5 {return ":path\0/index.html";}
    if i==6 {return ":scheme\0http";}
    if i==7 {return ":scheme\0https";}
    if i==8 {return ":status\0200";}
    if i==9 {return ":status\0204";}
    if i==10 {return ":status\0206";}
    if i==11 {return ":status\0304";}
    if i==12 {return ":status\0400";}
    if i==13 {return ":status\0404";}
    if i==14 {return ":status\0500";}
    if i==15 {return "accept-charset\0";}
    if i==16 {return "accept-encoding\0gzip, deflate";}
    if i==17 {return "accept-language\0";}
    if i==18 {return "accept-ranges\0";}
    if i==19 {return "accept\0";}
    if i==20 {return "access-control-allow-origin\0";}
    if i==21 {return "age\0";}
    if i==22 {return "allow\0";}
    if i==23 {return "authorization\0";}
    if i==24 {return "cache-control\0";}
    if i==25 {return "content-disposition\0";}
    if i==26 {return "content-encoding\0";}
    if i==27 {return "content-language\0";}
    if i==28 {return "content-length\0";}
    if i==29 {return "content-location\0";}
    if i==30 {return "content-range\0";}
    if i==31 {return "content-type\0";}
    if i==32 {return "cookie\0";}
    if i==33 {return "date\0";}
    if i==34 {return "etag\0";}
    if i==35 {return "expect\0";}
    if i==36 {return "expires\0";}
    if i==37 {return "from\0";}
    if i==38 {return "host\0";}
    if i==39 {return "if-match\0";}
    if i==40 {return "if-modified-since\0";}
    if i==41 {return "if-none-match\0";}
    if i==42 {return "if-range\0";}
    if i==43 {return "if-unmodified-since\0";}
    if i==44 {return "last-modified\0";}
    if i==45 {return "link\0";}
    if i==46 {return "location\0";}
    if i==47 {return "max-forwards\0";}
    if i==48 {return "proxy-authenticate\0";}
    if i==49 {return "proxy-authorization\0";}
    if i==50 {return "range\0";}
    if i==51 {return "referer\0";}
    if i==52 {return "refresh\0";}
    if i==53 {return "retry-after\0";}
    if i==54 {return "server\0";}
    if i==55 {return "set-cookie\0";}
    if i==56 {return "strict-transport-security\0";}
    if i==57 {return "transfer-encoding\0";}
    if i==58 {return "user-agent\0";}
    if i==59 {return "vary\0";}
    if i==60 {return "via\0";}
    if i==61 {return "www-authenticate\0";}
    return 0;
}

// Only called on the fixed literals above.
fn hpk_static_length(p) {
    let n=0;
    while load8(p+n) {n=n+1;}
    return n;
}
