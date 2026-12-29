// Read PuppyCAD v1 IR01 records without loading the editor or cached meshes.
// The public reader consumes a byte pointer and its length, like the writer.
import "pcad.flex";

fn cad_io_u32(p) {
    return load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16)|(load8(p+3)<<24);
}
fn cad_io_u64(p) {return cad_io_u32(p)|(cad_io_u32(p+4)<<32);}

// Cursor, end, string pointer table, string count, remaining node budget.
fn cad_io_varint(r) {
    let pos=load64(r);let end=load64(r+8);let value=0;let bits=0;
    while pos<end && bits<64 {
        let v=load8(pos);pos=pos+1;
        if bits==63 && v>1 {return cg_fail("Invalid PCAD integer");}
        value=value|((v&127)<<bits);
        if !(v&128) {store64(r,pos);return value;}
        bits=bits+7;
    }
    return cg_fail("Truncated PCAD integer");
}
fn cad_io_string(r) {
    let index=cad_io_varint(r);
    if cg_error || index<0 || index>=load64(r+24) {return cg_fail("Invalid PCAD string index");}
    return load64(load64(r+16)+index*8);
}
fn cad_io_node(r,depth) {
    let pos=load64(r);let end=load64(r+8);let budget=load64(r+32);
    if cg_error || pos>=end {return cg_fail("Incomplete PCAD tree");}
    if depth>64 || !budget {return cg_fail("PCAD tree exceeds the document budget");}
    store64(r+32,budget-1);
    let op=load8(pos);store64(r,pos+1);
    if !op {return j_new(0,0);}
    if op==1 || op==2 {return j_new(5,op-1);}
    if op>=16 && op<=79 {return j_number(op-32);}
    if op==3 {
        let v=cad_io_varint(r);let n=(v>>1)&0x7fffffffffffffff;
        if v&1 {return j_number(-n-1);}
        return j_number(n);
    }
    if op==4 || op==5 {
        let text=cad_io_string(r);if cg_error {return 0;}
        if op==5 {return j_text(text);}
        let number=j_parse(text);
        if j_kind(number)!=6 && j_kind(number)!=1 {return cg_fail("Invalid decimal in PCAD IR");}
        return j_new(6,text);
    }
    if op!=6 && op!=7 {return cg_fail("Unknown PCAD IR opcode");}
    let count=cad_io_varint(r);let out=j_new(op-3,0);
    if cg_error || count<0 || count>load64(r+32) || count>end-load64(r) {return cg_fail("Invalid PCAD collection size");}
    while count && !cg_error {
        let key=0;
        if op==7 {
            key=cad_io_string(r);
            if cg_error || j_get(out,key) {return cg_fail("Invalid or duplicate PCAD field");}
        }
        let item=cad_io_node(r,depth+1);
        if !item || cg_error {return 0;}
        j_add(out,key,item);count=count-1;
    }
    return out;
}
fn cad_io_decode_ir(data,size) {
    let r=m_take(40);let end=data+size;store64(r,data);store64(r+8,end);
    let count=cad_io_varint(r);
    if cg_error || count<0 || count>1000000 || count>size {return cg_fail("Invalid PCAD string table");}
    let table=m_take(count*8+8);store64(r+16,table);store64(r+24,count);store64(r+32,1000000);
    let i=0;
    while i<count && !cg_error {
        let length=cad_io_varint(r);let start=load64(r);
        if cg_error || length<0 || length>end-start || length>=16777215 {return cg_fail("Invalid PCAD string length");}
        let text=m_slice(start,length);
        if m_len(text)!=length || !m_utf8(text) {return cg_fail("Invalid PCAD text");}
        store64(table+i*8,text);store64(r,start+length);i=i+1;
    }
    let root=cad_io_node(r,0);
    if cg_error || j_kind(root)!=4 || load64(r)!=end {return cg_fail("Invalid PCAD document tree");}
    return root;
}
fn cad_pcad_decode(data,size) {
    cg_begin();
    if !data || size<32 || size>=CAD_IO_FILE_LIMIT || cad_io_u32(data)!=cad_io_u32("PCAD")
        || cad_io_u32(data+4)!=1 {return cg_fail("Expected a binary PCAD v1 document under 32 MiB");}
    let count=cad_io_u32(data+12);let toc=cad_io_u64(data+16);
    if !count || count>1024 || toc<32 || toc!=size-count*32 {return cg_fail("Invalid PCAD directory bounds");}
    if cad_io_crc32(data+32,toc-32)!=cad_io_u32(data+24) {return cg_fail("PCAD body checksum mismatch");}
    let ir=0;let length=0;let i=0;
    while i<count {
        let entry=data+toc+i*32;let offset=cad_io_u64(entry+8);let size=cad_io_u64(entry+16);
        if offset<32 || offset>toc-24 || size<0 || size>toc-offset-24 {return cg_fail("Invalid PCAD chunk bounds");}
        let chunk=data+offset;
        if cad_io_u64(chunk)!=cad_io_u64(entry) || cad_io_u64(chunk+8)!=size || cad_io_u32(chunk+16)!=cad_io_u32(entry+24) {
            return cg_fail("PCAD directory disagrees with chunk header");
        }
        if cad_io_u32(entry)==cad_io_u32("IR01") {
            if ir || cad_io_u32(entry+4)!=1 {return cg_fail("Expected one PCAD v1 IR01 chunk");}
            ir=chunk+24;length=size;
            if cad_io_crc32(ir,length)!=cad_io_u32(entry+24) {return cg_fail("PCAD document checksum mismatch");}
        }
        i=i+1;
    }
    if !ir {return cg_fail("PCAD file has no IR01 document");}
    return cad_io_decode_ir(ir,length);
}
