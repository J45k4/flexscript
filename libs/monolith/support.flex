import "../http/io.flex";
import "../encoding/utf8.flex";
fn m_utf8(s) {return enc_utf8(s);}
fn m_read_file(path) {
    let fd=syscall(2,path,0x80000,0,0,0,0);m_assert(fd>=0,m_cat("cannot open ",path));let b=m_buffer();let scratch=m_take(4096);
    while 1 {let n=syscall(0,fd,scratch,4096,0,0,0);if n>0 {m_append(b,scratch,n);}else if n!=-4 {m_assert(n==0,"file read failed");syscall(3,fd,0,0,0,0,0);return m_data(b);}}return 0;
}
