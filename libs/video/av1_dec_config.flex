// Sequence-header flags at 256..280: reduced header, SB edge, filter
// intra, intra edge filtering, interintra, masked compound, warped motion,
// dual filters, order hint bits, reference MVs, screen tools, integer MV,
// superres, CDEF, restoration, separate UV quantizers, range, matrix,
// grain, still picture, joint compound, primaries, transfer, delta frame
// ID bits and total frame ID bits. Selectable flags use 2 for "per frame".
fn av1d_selectable(d) {if av1d_bit(d) {return 2;}return av1d_bit(d);}
fn av1d_sequence(d,record) {return av1d_sequence_info(d,record,0);}
// IVF carries the sequence OBU in-band. In inference mode, publish the
// four av1C bytes only after the entire OBU has passed validation.
fn av1d_sequence_info(d,record,infer) {
    bytes_fill(d+256,0,32);
    if av1d_bits(d,3) {return 0;} // seq_profile = Main
    let still=av1d_bit(d);let reduced=av1d_bit(d);let level=0;let tier=0;
    store8(d+256,reduced);store8(d+275,still);
    if reduced {
        if !still {return 0;}
        level=av1d_bits(d,5);
    }else {
        if av1d_bit(d) {
            if !av1d_bits(d,32) || !av1d_bits(d,32) {return 0;}
            if av1d_bit(d) {av1d_uvlc(d);}
            if av1d_bit(d) {return 0;} // decoder model
        }
        let delay=av1d_bit(d);
        if av1d_bits(d,5) || av1d_bits(d,12) {return 0;} // one operating point
        level=av1d_bits(d,5);
        if level>7 {tier=av1d_bit(d);}
        if delay && av1d_bit(d) && av1d_bits(d,4)>9 {return 0;}
    }
    let wb=1+av1d_bits(d,4);let hb=1+av1d_bits(d,4);
    let maxw=1+av1d_bits(d,wb);let maxh=1+av1d_bits(d,hb);
    if maxw!=av1d_width(d) || maxh!=av1d_height(d) {return 0;}
    store64(d+288,wb);store64(d+296,hb);
    if !reduced && av1d_bit(d) {
        let delta=av1d_bits(d,4)+2;let bits=delta+av1d_bits(d,3)+1;
        if bits>16 {return 0;}
        store8(d+279,delta);store8(d+280,bits);
    }
    store8(d+257,64<<av1d_bit(d));store8(d+258,av1d_bit(d));store8(d+259,av1d_bit(d));
    let screen=2;let integer=2;
    if !reduced {
        store8(d+260,av1d_bit(d));store8(d+261,av1d_bit(d));
        store8(d+262,av1d_bit(d));store8(d+263,av1d_bit(d));
        let hints=av1d_bit(d);
        if hints {store8(d+276,av1d_bit(d));store8(d+265,av1d_bit(d));}
        screen=av1d_selectable(d);
        if screen {integer=av1d_selectable(d);}
        if hints {store8(d+264,1+av1d_bits(d,3));}
    }
    store8(d+266,screen);store8(d+267,integer);
    store8(d+268,av1d_bit(d));store8(d+269,av1d_bit(d));store8(d+270,av1d_bit(d));
    if av1d_bits(d,2) {return 0;} // 8-bit, three planes
    let primaries=2;let transfer=2;let matrix=2;
    if av1d_bit(d) {
        primaries=av1d_bits(d,8);transfer=av1d_bits(d,8);matrix=av1d_bits(d,8);
        // SDR colour descriptions supported by the shared conversion path.
        if primaries!=1 && primaries!=2 && primaries!=5 && primaries!=6 && primaries!=9 {return 0;}
        if transfer!=1 && transfer!=2 && transfer!=5 && transfer!=6 &&
           transfer!=13 && transfer!=14 && transfer!=15 {return 0;}
        if matrix!=1 && matrix!=2 && matrix!=5 && matrix!=6 && matrix!=9 {return 0;}
    }
    store8(d+277,primaries);store8(d+278,transfer);
    store8(d+272,av1d_bit(d));store8(d+273,matrix);
    let position=av1d_bits(d,2);if position==3 {return 0;}
    store8(d+271,av1d_bit(d));store8(d+274,av1d_bit(d));
    if !av1d_trailing(d) {return 0;}
    let flags=(tier<<7)|12|position;
    if !infer {return load8(record+1)==level && load8(record+2)==flags;}
    store8(record,129);store8(record+1,level);store8(record+2,flags);store8(record+3,0);
    return 1;
}
fn av1d_record(d,p,n) {
    if n<6 {return 0;}
    if load8(p)!=129 || (load8(p+1)&224) || (load8(p+2)&124)!=12 ||
       (load8(p+2)&3)==3 || (load8(p+3)&224) ||
       (!(load8(p+3)&16) && (load8(p+3)&15)) {return 0;}
    let cur=p+4;let end=p+n;
    while cur<end {
        cur=av1d_obu(d,cur,end,1);if !cur {return 0;}
        let kind=load64(d+32);
        if kind==1 {
            if load64(d+160) || !av1d_sequence(d,p) {return 0;}
            store64(d+160,load64(d));store64(d+168,load64(d+40));
        }else if !load64(d+160) || !av1d_opaque(d,kind) {return 0;}
    }
    return load64(d+160)!=0;
}
