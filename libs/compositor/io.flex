import "core.flex";
import "../io/atomic.flex";

fn comp__len(s,limit) {return file_atomic_len(s,limit);}
fn comp__decimal(out,v) {return file_atomic_decimal(out,v);}
fn comp__write(fd,p,bytes) {return file_atomic_write(fd,p,bytes);}
fn comp__begin(path,tmp) {return file_atomic_begin(path,tmp);}
fn comp__finish(path,tmp,fd,ok) {return file_atomic_finish(path,tmp,fd,ok);}
