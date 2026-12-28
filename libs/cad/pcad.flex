// Optional PuppyCAD v1 exchange writers. Both return [bytes,length].
// Preserve document order and exact decimal tokens. No viewport, GPU cache,
// editor history or intermediate JSON file is required.
import "project-data.flex";

// Match the large file buffer already used by the CAD exporters.
global CAD_IO_FILE_LIMIT=33554432;
global cad_io_crc32_table=0;

// IEEE 802.3 CRC-32 (0xedb88320) with lazy 256-entry lookup table.
fn cad_io_crc32(data,len) {
    if !cad_io_crc32_table {
        let tbl=alloc(2048);
        if tbl>0 {
            let n=0;
            while n<256 {
                let c=n;let b=0;
                while b<8 {
                    let low=c&1;
                    c=(c>>1)&0x7fffffff;
                    if low {c=c^0xedb88320;}
                    b=b+1;
                }
                store64(tbl+n*8,c);
                n=n+1;
            }
            cad_io_crc32_table=tbl;
        }
    }
    let crc=0xffffffff;let i=0;
    if cad_io_crc32_table {
        while i<len {
            let idx=(crc^load8(data+i))&255;
            crc=(((crc>>8)&0x00ffffff)^load64(cad_io_crc32_table+idx*8))&0xffffffff;
            i=i+1;
        }
        return (crc^0xffffffff)&0xffffffff;
    }
    while i<len {
        crc=(crc^load8(data+i))&0xffffffff;
        let b=0;while b<8 {
            let low=crc&1;
            crc=(crc>>1)&0x7fffffff;
            if low {crc=crc^0xedb88320;}
            b=b+1;
        }
        i=i+1;
    }
    return (crc^0xffffffff)&0xffffffff;
}

// The IR stream and its interned string table can each cross the UI
// response limit. Only promote a file buffer that actually needs it.
fn cad_io_bw_append(buf,bytes,n) {
    let need=load64(buf+8)+n;
    if need>=CAD_IO_FILE_LIMIT {return cg_fail("Binary PCAD exceeds the 32 MiB file limit");}
    if need>=8388608 && load64(buf+16)<CAD_IO_FILE_LIMIT {m_reserve_file(buf,CAD_IO_FILE_LIMIT);}
    return m_append(buf,bytes,n);
}

// Little-endian integer writers & readers.
fn cad_io_bw_u8(buf,v) {
    let p=m_take(1);store8(p,v&255);cad_io_bw_append(buf,p,1);
}

fn cad_io_bw_u32(buf,v) {
    let p=m_take(4);
    store8(p,v&255);store8(p+1,(v>>8)&255);store8(p+2,(v>>16)&255);store8(p+3,(v>>24)&255);
    m_append(buf,p,4);
}

fn cad_io_bw_u64(buf,v) {
    let p=m_take(8);let i=0;
    while i<8 {store8(p+i,(v>>(i*8))&255);i=i+1;}
    m_append(buf,p,8);
}

fn cad_io_put_u32(dst,off,v) {
    store8(dst+off,v&255);store8(dst+off+1,(v>>8)&255);
    store8(dst+off+2,(v>>16)&255);store8(dst+off+3,(v>>24)&255);
    return 1;
}

fn cad_io_put_u64(dst,off,v) {
    let i=0;
    while i<8 {store8(dst+off+i,(v>>(i*8))&255);i=i+1;}
    return 1;
}

fn cad_io_bw_varint(buf,v) {
    let p=m_take(10);let n=0;
    while 1 {
        let byte=v&127;
        let next=(v>>7)&0x01ffffffffffffff;
        if next {store8(p+n,byte|128);n=n+1;v=next;}
        else {store8(p+n,byte);n=n+1;return cad_io_bw_append(buf,p,n);}
    }
    return 1;
}

fn cad_io_bw_svarint(buf,v) {
    let z=0;
    if v<0 {z=((-v-1)<<1)|1;}else {z=v<<1;}
    return cad_io_bw_varint(buf,z);
}

// String interner for IR01: open-addressed hash table storing unique strings once.
// Pool struct: [0]=count, [8]=cap, [16]=strs_ptr (array of C strings), [24]=ht_cap, [32]=ht_ptr (slot stores id+1)
fn cad_io_str_hash(s) {
    let h=2166136261;let i=0;
    while load8(s+i) {
        h=((h^load8(s+i))*16777619)&0xffffffff;
        i=i+1;
    }
    return h;
}

fn cad_io_pool_new() {
    let p=m_take(40);
    let cap=256;let ht_cap=1024;
    let strs=m_take(cap*8);let ht=m_take(ht_cap*8);
    cad_clear_bytes(ht,ht_cap*8);
    store64(p,0);store64(p+8,cap);store64(p+16,strs);store64(p+24,ht_cap);store64(p+32,ht);
    return p;
}

fn cad_io_pool_rehash(p,new_ht_cap) {
    let ht=m_take(new_ht_cap*8);cad_clear_bytes(ht,new_ht_cap*8);
    let mask=new_ht_cap-1;let count=load64(p);let strs=load64(p+16);
    let i=0;while i<count {
        let s=load64(strs+i*8);
        let slot=cad_io_str_hash(s)&mask;
        while load64(ht+slot*8) {slot=(slot+1)&mask;}
        store64(ht+slot*8,i+1);
        i=i+1;
    }
    store64(p+24,new_ht_cap);store64(p+32,ht);
    return 1;
}

fn cad_io_pool_intern(p,s) {
    if !s {s="";}
    let count=load64(p);let ht_cap=load64(p+24);
    if count*2>=ht_cap {cad_io_pool_rehash(p,ht_cap*2);ht_cap=load64(p+24);}
    let ht=load64(p+32);let strs=load64(p+16);let mask=ht_cap-1;
    let slot=cad_io_str_hash(s)&mask;
    while 1 {
        let cur=load64(ht+slot*8);
        if !cur {
            let cap=load64(p+8);
            if count>=cap {
                let ncap=cap*2;let nstrs=m_take(ncap*8);
                m_copy(nstrs,strs,count*8);
                strs=nstrs;store64(p+8,ncap);store64(p+16,strs);
            }
            store64(strs+count*8,s);
            store64(ht+slot*8,count+1);
            store64(p,count+1);
            return count;
        }
        if m_eq(load64(strs+(cur-1)*8),s) {return cur-1;}
        slot=(slot+1)&mask;
    }
    return 0;
}

// Recursively encode JSON/document AST node into typed IR01 bytecode stream.
// Opcodes:
//   0x00=null, 0x01=false, 0x02=true, 0x03=svarint64, 0x04=decimal_str_id,
//   0x05=string_id, 0x06=array, 0x07=object, 0x10..0x4f=inline small int (-16..+47)
fn cad_io_ir_write_node(buf,pool,node) {
    if cg_error {return 0;}
    let kind=j_kind(node);
    if kind<=0 {cad_io_bw_u8(buf,0);return 1;}
    if kind==5 {
        if j_value(node) {cad_io_bw_u8(buf,2);}else {cad_io_bw_u8(buf,1);}
        return 1;
    }
    if kind==1 {
        let v=j_value(node);
        if v>=-16 && v<=47 {cad_io_bw_u8(buf,16+(v+16));return 1;}
        cad_io_bw_u8(buf,3);cad_io_bw_svarint(buf,v);return 1;
    }
    if kind==6 {
        cad_io_bw_u8(buf,4);cad_io_bw_varint(buf,cad_io_pool_intern(pool,j_value(node)));return 1;
    }
    if kind==2 {
        cad_io_bw_u8(buf,5);cad_io_bw_varint(buf,cad_io_pool_intern(pool,j_value(node)));return 1;
    }
    if kind==3 {
        cad_io_bw_u8(buf,6);
        let n=cg_j_count(node);cad_io_bw_varint(buf,n);
        let c=load64(node+16);
        while c && !cg_error {cad_io_ir_write_node(buf,pool,c);c=load64(c+24);}
        return 1;
    }
    if kind==4 {
        cad_io_bw_u8(buf,7);
        let n=cg_j_count(node);cad_io_bw_varint(buf,n);
        let c=load64(node+16);
        while c && !cg_error {
            cad_io_bw_varint(buf,cad_io_pool_intern(pool,load64(c+32)));
            cad_io_ir_write_node(buf,pool,c);
            c=load64(c+24);
        }
        return 1;
    }
    cad_io_bw_u8(buf,0);return 1;
}

fn cad_io_ir_encode(project) {
    let pool=cad_io_pool_new();
    let tree=m_buffer();
    cad_io_ir_write_node(tree,pool,project);
    if cg_error {return 0;}
    let out=m_buffer();
    let count=load64(pool);let strs=load64(pool+16);
    cad_io_bw_varint(out,count);
    let i=0;while i<count {
        let s=load64(strs+i*8);let slen=m_len(s);
        if !cad_io_bw_varint(out,slen) {return 0;}
        if slen && !cad_io_bw_append(out,s,slen) {return 0;}
        i=i+1;
    }
    if !cad_io_bw_append(out,m_data(tree),load64(tree+8)) {return 0;}
    let res=m_take(16);store64(res,m_data(out));store64(res+8,load64(out+8));
    return res;
}

// Build META chunk payload: [schema_kind u32][revision i64][item_count u32][units_len u32 + units][name_len u32 + name].
fn cad_io_meta_encode(project) {
    let buf=m_buffer();
    let kind=4;let rev=j_integer(project,"revision");let icount=0;let units="mm";let name="Untitled";
    if cad_project_is_studio(project) {
        kind=1;icount=cg_j_count(j_get(project,"parts"));
        let u=j_string(project,"units");if m_len(u) {units=u;}
        let asm=j_get(project,"assembly");
        if asm && m_len(j_string(asm,"name")) {name=j_string(asm,"name");}
        else {let fp=pc_first(j_get(project,"parts"));if fp && m_len(j_string(fp,"name")) {name=j_string(fp,"name");}}
    }else {
        icount=cg_j_count(j_get(project,"items"));
        let active=cad_project_item(project);
        if active && m_len(j_string(active,"name")) {name=j_string(active,"name");}
    }
    cad_io_bw_u32(buf,kind);cad_io_bw_u64(buf,rev);cad_io_bw_u32(buf,icount);
    cad_io_bw_u32(buf,m_len(units));m_append(buf,units,m_len(units));
    cad_io_bw_u32(buf,m_len(name));m_append(buf,name,m_len(name));
    let res=m_take(16);store64(res,m_data(buf));store64(res+8,load64(buf+8));
    return res;
}

// Pack a project into the full chunked binary PCAD v1 container (returns [ptr, size]).
fn cad_project_pcad(project) {
    cg_begin();
    if j_kind(project)!=4 {return cg_fail("Expected a PCAD document object");}
    let meta=cad_io_meta_encode(project);
    let ir=cad_io_ir_encode(project);
    if !ir {return 0;}
    let chunks=cg_array();
    cg_push(chunks,cg_v("META",load64(meta),load64(meta+8)));
    cg_push(chunks,cg_v("IR01",load64(ir),load64(ir+8)));
    let count=cg_count(chunks);
    // Include chunk headers and the directory in the same file bound.
    let body_len=0;
    let i=0;while i<count {
        let c=cg_at(chunks,i);
        body_len=body_len+24+load64(c+16);
        i=i+1;
    }
    let toc_offset=32+body_len;
    let total=toc_offset+count*32;
    if total>=CAD_IO_FILE_LIMIT {return cg_fail("Binary PCAD exceeds the 32 MiB file limit");}
    let out=0;
    if total>=16777216 {out=m_take_block(CAD_IO_FILE_LIMIT);}else {out=m_take(total);}
    let pos=32;
    i=0;while i<count {
        let c=cg_at(chunks,i);
        let tag=load64(c);let ptr=load64(c+8);let plen=load64(c+16);
        let crc=cad_io_crc32(ptr,plen);
        let off=pos;
        // Chunk header (24 bytes) + payload
        m_copy(out+pos,tag,4);
        cad_io_put_u32(out,pos+4,1);
        cad_io_put_u64(out,pos+8,plen);
        cad_io_put_u32(out,pos+16,crc);
        cad_io_put_u32(out,pos+20,0);
        if plen {m_copy(out+pos+24,ptr,plen);}
        pos=pos+24+plen;
        // TOC entry (32 bytes)
        let te=toc_offset+i*32;
        m_copy(out+te,tag,4);
        cad_io_put_u32(out,te+4,1);
        cad_io_put_u64(out,te+8,off);
        cad_io_put_u64(out,te+16,plen);
        cad_io_put_u32(out,te+24,crc);
        cad_io_put_u32(out,te+28,0);
        i=i+1;
    }
    let body_crc=cad_io_crc32(out+32,body_len);
    // 32-byte file header
    m_copy(out,"PCAD",4);
    cad_io_put_u32(out,4,1);
    cad_io_put_u32(out,8,0);
    cad_io_put_u32(out,12,count);
    cad_io_put_u64(out,16,toc_offset);
    cad_io_put_u32(out,24,body_crc);
    cad_io_put_u32(out,28,0);
    let res=m_take(16);store64(res,out);store64(res+8,total);
    return res;
}

// PCAD text IR v1. Keep document order (including feature order), exact
// decimal tokens and unknown fields. Neither pool indices nor caches belong here.
fn cad_io_text_key_char(c,first) {
    return (c>=65 && c<=90) || (c>=97 && c<=122) || c==95 || (!first && ((c>=48 && c<=57) || c==45));
}
fn cad_io_text_number(node) {return j_kind(node)==1 || j_kind(node)==6;}

fn cad_io_text_record(key,node) {
    return (m_eq(key,"id") || m_eq(key,"name")) && (j_kind(node)==2 || cad_io_text_number(node));
}

fn cad_io_text_key(line,key) {
    let n=0;
    while cad_io_text_key_char(load8(key+n),n==0) {n=n+1;}
    if !n || load8(key+n) {m_escape(line,key,1);}
    else {m_append(line,key,n);}
    m_text(line," = ");
    return 1;
}

// A document can be larger than the SDK's 8 MiB response buffer once
// indented. Reuse a single JSON line buffer and grow the file separately.
fn cad_io_text_emit(out,line,depth) {
    let n=load64(line+8);let need=load64(out+8)+depth*2+n+1;
    // Let the caller retry an oversized document with compact mesh rows.
    if need>=CAD_IO_FILE_LIMIT {return 0;}
    if need>=8388608 && load64(out+16)<CAD_IO_FILE_LIMIT {m_reserve_file(out,CAD_IO_FILE_LIMIT);}
    m_append(out,"                                                                ",depth*2);
    m_append(out,m_data(line),n);m_text(out,"\n");store64(line+8,0);
    return 1;
}

// Use a structural rule, independent of printed width. A coordinate edit
// cannot reflow its parents. Keep imported triangle indices in triples.
fn cad_io_text_inline(node) {
    let kind=j_kind(node);
    if kind!=3 && kind!=4 {return 1;}
    let c=load64(node+16);
    if !c {return 1;}
    let n=0;
    while c {
        if !cad_io_text_number(c) {return 0;}
        if kind==4 {
            let key=load64(c+32);
            if !m_eq(key,"x") && !m_eq(key,"y") && !m_eq(key,"z") && !m_eq(key,"w") {return 0;}
        }
        n=n+1;if n>12 {return 0;}
        c=load64(c+24);
    }
    return 1;
}

fn cad_io_text_write(out,line,node,depth,compact) {
    if depth>=32 && load64(node+16) {return cg_fail("PCAD text IR nesting limit exceeded");}
    let object=j_kind(node)==4;
    let c=load64(node+16);
    if object {
        if depth && !load64(node+32) && c && cad_io_text_record(load64(c+32),c) {
            m_text(line,load64(c+32));m_text(line," ");j_write(line,c);m_text(line," ");
            c=load64(c+24);
        }
        m_text(line,"{");
    }else {m_text(line,"[");}
    if !cad_io_text_emit(out,line,depth) {return 0;}
    let width=12;if m_eq(load64(node+32),"triangles") {width=3;}
    let indent=depth+1;
    if compact==2 {indent=1;}
    let mesh=compact && object && m_eq(j_string(node,"type"),"faceted");
    while c {
        if object {cad_io_text_key(line,load64(c+32));}
        if cad_io_text_inline(c) {
            if depth>=31 && (j_kind(c)==3 || j_kind(c)==4) && load64(c+16) {return cg_fail("PCAD text IR nesting limit exceeded");}
            j_write(line,c);
            if !object && cad_io_text_number(c) {
                let count=1;
                while count<width && cad_io_text_number(load64(c+24)) {
                    c=load64(c+24);m_text(line," ");j_write(line,c);count=count+1;
                }
            }
            if !cad_io_text_emit(out,line,indent) {return 0;}
        }else {
            let mode=compact!=0;
            if mesh && j_kind(c)==3 && (m_eq(load64(c+32),"vertices") || m_eq(load64(c+32),"triangles")) {mode=2;}
            if !cad_io_text_write(out,line,c,depth+1,mode) {return 0;}
        }
        c=load64(c+24);
    }
    if object {m_text(line,"}");}else {m_text(line,"]");}
    return cad_io_text_emit(out,line,depth);
}

fn cad_project_ir(doc) {
    cg_begin();
    if j_kind(doc)!=4 {return cg_fail("Expected a PCAD document object");}
    let out=m_buffer();let line=m_buffer();
    m_text(line,"pcad-ir 1 ");
    if !cad_io_text_write(out,line,doc,0,0) {
        if cg_error {return 0;}
        // Keep ordinary files byte-stable. At XL scale the indentation of
        // hundreds of thousands of triples can exceed the remaining budget.
        // Reuse both allocations. No number, index or row boundary changes.
        store64(out+8,0);store64(line+8,0);
        m_text(line,"pcad-ir 1 ");
        if !cad_io_text_write(out,line,doc,0,1) {
            if cg_error {return 0;}
            return cg_fail("PCAD text IR exceeds the 32 MiB file limit");
        }
    }
    return out;
}
