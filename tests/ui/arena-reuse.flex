import "../../libs/ui/support.flex";

fn main() {
    let mark=m_mark();
    let p1=m_take(40000);
    m_reset(mark);

    let i=0;
    while i<20000 {
        let m=m_mark();
        let p=m_take(40000);
        if i==0 {
            m_assert(p==p1,"64KB arena block was not reused");
        }
        store64(p,i);
        m_reset(m);
        i=i+1;
    }

    let bmark=m_mark();
    let big1=m_take(100000);
    m_reset(bmark);

    let bmark2=m_mark();
    let big2=m_take(100000);
    m_assert(big2==big1,"large arena block was not reused");
    m_reset(bmark2);

    let saved=m_state();
    m_fresh();
    let tmp=m_take(1024);
    let child=m_state();
    m_restore(saved);
    m_free_state(child);

    let rmark=m_mark();
    let reused=m_take(40000);
    m_assert(reused==tmp,"m_free_state block was not recycled");
    m_reset(rmark);

    m_print(1,"Arena reuse checks passed\n");
    return 0;
}
