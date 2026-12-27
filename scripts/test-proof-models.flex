import "lib/harness.flex";
import "../libs/proof/models.flex";

fn test_number(n) {
    if n<0 {return mi_neg(mi_digit(-n));}
    return mi_digit(n);
}
fn test_integers() {
    let a= -128;
    while a<=128 {
        let b=1;
        while b<=31 {
            let mark=mv_cursor;
            let x=test_number(a);let y=test_number(b);
            let floor=a/b;if a%b<0 {floor=floor-1;}
            t_assert(!mi_cmp(mi_add(x,y),test_number(a+b)),"exact addition");
            t_assert(!mi_cmp(mi_mul(x,y),test_number(a*b)),"exact multiplication");
            t_assert(!mi_cmp(mi_floor(x,y),test_number(floor)),"floor division");
            t_assert(!mi_cmp(mi_mod(x,y),test_number(a-floor*b)),"Euclidean remainder");
            mv_cursor=mark;b=b+1;
        }
        a=a+1;
    }
    let a_big=mi_parse("9007199254740991");let b_big=mi_parse("100000000000");
    let product=mi_parse("900719925474099100000000000");
    t_assert(!mi_cmp(mi_mul(a_big,b_big),product),"90-bit product");
    t_assert(!mi_cmp(mi_floor(product,b_big),a_big),"wide quotient");
    let below=mi_neg(mi_add(product,mi_one));
    t_assert(!mi_cmp(mi_floor(below,b_big),mi_neg(mi_add(a_big,mi_one))),"wide negative floor");
    t_assert(!mi_cmp(mi_mod(below,b_big),mi_add(b_big,mi_minus)),"wide negative remainder");
    let carry=mi_add(mi_parse("999999999999999999999999999"),mi_one);
    t_assert(!mi_cmp(carry,mi_parse("1000000000000000000000000000")),"carry through every limb");
    return 0;
}

// Feed the checker manually constructed rows, independently of search.
fn test_certificates() {
    let x=mz_variable(1);let below=mz_offset(mz_neg(x),mi_minus);
    let negative=mz_number(mi_minus);
    let facts=mv_pair(x,mv_pair(below,0));
    let a=mr_row(x,0,facts,0,0,0);let b=mr_row(below,0,load64(facts+8),0,0,0);
    let proof=mr_row(negative,1,a,b,mi_one,mi_one);
    t_assert(mr_check(facts,proof),"valid nonnegative combination");
    t_assert(!mr_check(load64(facts+8),proof),"missing premise");
    t_assert(!mr_check(facts,mr_row(negative,0,facts,0,0,0)),"forged premise");
    t_assert(!mr_check(facts,mr_row(negative,1,a,b,mi_one,mi_digit(2))),"wrong conclusion");
    t_assert(!mr_check(facts,mr_row(negative,5,a,b,mi_one,mi_one)),"unknown rule");
    t_assert(!mr_check(facts,mr_row(negative,4,1,0,0,0)),"forged square");
    let square=mz_mul(x,x);let impossible=mz_offset(mz_neg(square),mi_minus);
    let source=mv_pair(impossible,0);let below_zero=mr_row(impossible,0,source,0,0,0);
    let nonnegative=mr_row(square,4,1,0,0,0);
    t_assert(mr_check(source,mr_row(negative,1,below_zero,nonnegative,mi_one,mi_one)),"square sign");
    t_assert(!mr_check(source,mr_row(negative,1,below_zero,mr_row(square,4,2,0,0,0),mi_one,mi_one)),"wrong square variable");
    t_assert(!mr_check(facts,mr_row(negative,2,a,b,0,0)),"forged product");
    let positive=mv_pair(mz_number(mi_one),0);
    let one=mr_row(load64(positive),0,positive,0,0,0);
    t_assert(!mr_check(positive,mr_row(negative,1,one,one,mi_minus,0)),"negative scale");
    let half=mr_row(below,3,b,0,mi_digit(2),0);
    t_assert(!mr_check(facts,mr_row(negative,1,a,half,mi_one,mi_one)),"nonintegral coefficient cut");
    let odd=mz_offset(mz_add(x,x),mi_minus);
    t_assert(ml_refute(mv_pair(odd,mv_pair(mz_neg(odd),0))),"parity contradiction");
    t_assert(!ml_refute(mv_pair(odd,mv_pair(x,0))),"satisfiable system");
    return 0;
}
fn model_problem(declarations,premise,rule) {
    let start="(set-logic QF_AUFNIA)\n(echo \"property\")\n(push 1)\n";
    let p=h_cat3(start,declarations,"\n(assert ");
    let test=h_cat3(p,premise,")\n(check-sat)\n(assert (not ");
    return h_cat3(test,rule,"))\n(check-sat)\n(pop 1)\n");
}
fn model_run(text,option,status,message) {
    let file=h_join(t_work,"test.smt2");h_save(file,text);
    let before=h_sha(file);
    let p=h_run(h_args(t_compiler,"verify",file,"--no-trusted",option,0));
    h_check(p,status,0);
    let report=h_cat(h_out(p),h_err(p));
    t_assert(h_has(report,message),h_cat3(message,": ",report));
    t_assert(h_equal(h_sha(file),before),"verification modified model source");
    if status {t_assert(!h_has(h_out(p),"Verified models: 1/1"),"invalid model reported verified");}
    return h_out(p);
}
fn model_yes(declarations,premise,rule) {
    return model_run(model_problem(declarations,premise,rule),0,0,"Verified models: 1/1; trusted external assumptions: none");
}
fn model_no(declarations,premise,rule) {
    let out=model_run(model_problem(declarations,premise,rule),0,1,"COUNTEREXAMPLE model property");
    t_assert(h_has(out,"concrete replay: premises and negated claim satisfied"),"missing concrete replay");
    return out;
}
// Check the production digit operations with a separate proof engine.
// The decimal bounds also have mathematical models checked by both solvers.
fn test_digit_bounds() {
    let path="tests/proof-models/word.flex";
    let ok=h_ok(h_args(t_compiler,"verify",path,"--no-trusted",0,0));
    t_assert(h_has(h_out(ok),"Verified roots: 7/7; trusted external assumptions: none"),h_out(ok));
    t_assert(h_has(h_out(ok),"checked call closure: check_product mi_product_digit"),"product body missing");
    t_assert(h_has(h_out(ok),"checked call closure: check_extend mi_extend_digit"),"division body missing");
    t_assert(h_has(h_out(ok),"checked call closure: check_add mi_sum_digit"),"addition body missing");
    t_assert(h_has(h_out(ok),"checked call closure: check_sub mi_sum_digit"),"borrow body missing");
    t_assert(h_has(h_out(ok),"checked call closure: check_carry mi_carry_digit mi_reduce_digit"),"carry bodies missing");
    t_assert(h_has(h_out(ok),"checked call closure: check_decimal mi_next_decimal"),"parser body missing");
    t_assert(h_has(h_out(ok),"checked call closure: check_midpoint mi_midpoint"),"bisection body missing");
    model_run(h_read("tests/proof-models/digits.smt2"),0,0,"Verified models: 2/2; trusted external assumptions: none");
    // Break only the carry at the radix boundary in a disposable copy.
    let source=h_read("libs/proof/model/digits.flex");
    h_save(h_join(t_work,"digits.flex"),h_replace(source,"d>=1000000000 {return 1;}","d>1000000000 {return 1;}"));
    t_program(h_replace(h_read(path),"../../libs/proof/model/digits.flex","digits.flex"));
    let bad=h_run(h_args(t_compiler,"verify",t_fixture,"--no-trusted",0,0));h_check(bad,1,0);
    t_assert(h_has(h_out(bad),"COUNTEREXAMPLE: assertion in check_carry"),h_out(bad));
    t_assert(h_has(h_out(bad),"concrete replay:"),"carry witness did not reproduce");
    return 0;
}
fn test_cli() {
    let vars="(declare-const x Int) (declare-const y Int)";
    let maps=h_cat(vars," (declare-const a (Array Int Int)) (declare-const p Bool)");
    model_yes(vars,"true","(and (= x (+ (* (div x 1000) 1000) (mod x 1000))) (<= 0 (mod x 1000) 999))");
    model_yes(vars,"(and (>= x 1) (>= y 0))","(= (> y (div 9007199254740991 x)) (> (* y x) 9007199254740991))");
    model_yes(vars,"(and (<= 0 x 5) (<= 0 y 5))","(<= (* x y) 25)");
    model_yes(vars,"true","(and (>= (* x x) x) (distinct (* x x) 3))");
    model_yes(vars,"(and (= (* x y) 3) (< x 0))","(< y 0)");
    model_no(vars,"true","(distinct (* x x) 4)");
    model_yes(vars,"true","(= (+ x 1) (- (+ x 900719925474099100000000001) 900719925474099100000000000))");
    model_yes(vars,"(and (= x 7) (= y 8))","(let ((x y) (y x)) (and (= x 8) (= y 7)))");
    let local=h_cat(vars," (define-fun prev ((a Int)) Int (+ x a))");
    model_yes(local,"(= x 5)","(let ((x 99)) (= (prev x) 104))");
    model_yes(maps,"(distinct x y)","(= (select (ite p (store a x 1) a) y) (select a y))");
    model_yes(maps,"(= x y)","(= (select a x) (select a y))");
    model_yes(maps,"(= x y)","(= (store a x 1) (store a y 1))");
    model_yes(maps,"true","(= (store (store a x y) x 3) (store a x 3))");
    model_yes(maps,"(distinct (select a 0) (select a 1))","(= (select a (+ x 1)) (select a (+ 1 x)))");
    model_yes(maps,"(and (= (select a x) y) (= (select a y) x))","(= (select a (select a x)) x)");
    model_no(maps,"(distinct x y)","(= (select a x) (select a y))");
    let reads=model_no(maps,"(and (= (select a (- 2)) 4) (= (select a 1) (- 1)))","(= (select a (- 2)) (select a 1))");
    t_assert(h_has(reads,"a[-2] = 4") && h_has(reads,"a[1] = -1"),"missing finite map entries");
    model_no(maps,"(= x y)","(= (select (store a x 7) y) 8)");
    model_no(maps,"(distinct x y)","(= (store a x 1) (store a y 1))");
    let neg=model_no(vars,"(= x (- 1))","(= (div x 1000) 0)");
    t_assert(h_has(neg,"x = -1"),"wrong signed witness");
    let big=model_no(vars,"(= x 900719925474099100000000000)","(<= x 9223372036854775807)");
    t_assert(h_has(big,"x = 900719925474099100000000000"),"wide witness was truncated");
    // At full capacity the guard must be strict. Searching the same list of
    // constants for all three integers used to miss this counterexample.
    let queue=h_cat(vars," (declare-const z Int) (declare-const p Bool)");
    let limits="(and (<= 0 x 10000) (<= 0 y 33554432) (<= 1 z 261888))";
    let admitted=model_no(queue,limits,"(<= (+ x (ite (and p (<= x 10000) (<= y 33292288)) 1 0)) 10000)");
    t_assert(h_has(admitted,"x = 10000\n") && h_has(admitted,"p = true\n"),"missing capacity boundary");
    model_run(model_problem(vars,"(and (> x 0) (< x 0))","false"),0,1,"inconsistent premises");
    model_run(model_problem(maps,"(and (= x y) (distinct (select a x) (select a y)))","true"),0,1,"inconsistent premises");
    model_run(model_problem(maps,"true","(= (select a p) 0)"),0,1,"sort mismatch");
    model_run(model_problem(h_cat(maps," (declare-const b (Array Int Int))"),"true","(= a b)"),0,1,"common base");
    model_run(model_problem(vars,"true","(not x)"),0,1,"sort mismatch");
    model_run(model_problem(vars,"true","(let ((v 1) (v 2)) (= v 1))"),0,1,"duplicate symbol");
    model_run(model_problem(vars,"true","(let ((v 1) (w v)) (= w 1))"),0,1,"undefined model constant");
    model_no(vars,"true","(= (div x y) 0)");
    model_run(model_problem(vars,"true","(= (div 0 x) 0)"),0,1,"neither a checked refutation nor a replayed counterexample");
    model_run(model_problem(vars,"true","(>= (* x x x) 0)"),0,1,"degree exceeds two");
    model_run(model_problem(vars,"true","(= (div x 0) 0)"),0,1,"positive divisor");
    model_run(model_problem(vars,"true","(= x false)"),0,1,"sort mismatch");
    model_run(model_problem(vars,"true","(mystery x y)"),0,1,"unsupported model operator");
    model_run(model_problem(vars,"true","true"),"--budget=1",1,"budget exhausted");
    model_run(model_problem(vars,"true","true"),"--circuit-words=1000",1,"apply only to source proofs");
    model_run(h_replace(model_problem(vars,"true","(>= (* x x) 0)"),"QF_AUFNIA","QF_LIA"),0,1,"nonlinear expression");
    model_run(h_replace(model_problem(maps,"true","true"),"QF_AUFNIA","QF_NIA"),0,1,"array outside");
    model_run(h_replace(model_problem(vars,"true","true"),"QF_AUFNIA","QF_BV"),0,1,"unsupported model logic");
    model_run("(set-option :random-seed 7)",0,1,"unsupported model option");
    model_run(model_problem(vars,"true","(= #x1 1)"),0,1,"undefined model constant");
    model_run(model_problem(vars,"true","(= 01 1)"),0,1,"invalid integer literal");
    model_run(model_problem(vars,"true","(forall ((u Int)) (= u u))"),0,1,"quantifiers are unsupported");
    let first=model_problem(vars,"true","true");
    let next="(push) (check-sat) (assert (not (= x x))) (check-sat) (pop)";
    model_run(h_cat3(first,"(echo \"other\") ",next),0,1,"undefined model constant");
    model_run(h_cat3(first,"(echo \"property\") ",next),0,1,"duplicate model name");
    model_run("(echo \"empty\") (push) (check-sat) (check-sat) (pop)",0,1,"missing negated claim");
    model_run("(echo \"empty\") (push) (assert true) (check-sat)",0,1,"incomplete or empty");
    model_run("(echo \"bad\") (push) (assert true",0,1,"expected an expression");
    return 0;
}
fn suite(compiler) {
    t_init(compiler);
    mv_init(200000000);mi_init();test_integers();test_certificates();mv_finish();
    test_digit_bounds();test_cli();
    return t_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
