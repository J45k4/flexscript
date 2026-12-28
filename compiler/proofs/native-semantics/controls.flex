// Look up sites on the actually decoded fall-through path. The original
// executable is never modified. Only the verifier sees the changed bytes,
// reusing the original schedule to catch drift in instruction lengths or PCs.
fn nt_site(wanted) {
    let pc=nt_first;
    while pc<nt_end {
        let op=ns_decode(nt_image,pc,nt_seal);
        if op==wanted {return pc;}
        if !op || op==0xc9 {h_die(h_cat("missing control opcode ",h_int(wanted)));}
        pc=ns_next;
    }
    h_die("missing control site");
}

fn nt_replay(proof,kind,label,witness) {
    let mark=h_mark();
    t_program(proof);
    let out=tn_verify_image(t_fixture,1);
    t_assert(h_has(out,h_cat3("COUNTEREXAMPLE: ",kind," in ns_equivalent at ")) &&
        h_has(out,"concrete replay: call ns_equivalent"),out);
    t_assert(h_has(out,"RESULT subject\nPROVED:") && h_has(out,"Verified roots: 1/2;"),out);
    if witness {t_assert(h_has(out,witness),out);}
    h_print(1,h_cat3("  replayed ",label,"\n"));
    h_reset(mark);
    return 0;
}

fn nt_counterexample(proof,kind,label) {return nt_replay(proof,kind,label,0);}

fn nt_mutation(source,trace,at,before,after,label) {
    let site=at>=nt_entry && at<nt_bridge+49;
    if nt_safe && at>=nt_shadow && at<nt_shadow+152 {site=1;}
    t_assert(site && load8(nt_image+at)==before && before!=after,
        h_cat("control site differs for ",label));
    store8(nt_image+at,after);
    let proof=nt_proof(source,nt_image,trace);
    store8(nt_image+at,before);
    return proof;
}

fn nt_edit(source,trace,at,before,after,kind,label) {
    let proof=nt_mutation(source,trace,at,before,after,label);
    return nt_counterexample(proof,kind,label);
}

fn nt_legacy_control(name,source,trace) {
    if h_equal(name,"nested") {
        // The legacy pipeline caches the fourth argument in R11 before
        // evaluating b-c. Feed it the third argument at the same width.
        let site=nt_site(0x89);
        t_assert((load64(nt_image+site)&0xffffff)==0xc38949,"expected MOV R11,RAX");
        nt_edit(source,trace,site-1,32,40,"postcondition","wrong cached argument in legacy IR");
    }
}

fn nt_checked_controls(name,mode,source,trace) {
    if h_equal(name,"add") {
        if h_equal(mode,"direct") {
            nt_edit(source,trace,nt_bridge+17,56,48,"assertion","wrong checked callback argument");
            nt_edit(source,trace,nt_shadow+38,72,73,"assertion","wrong shadow frame register");
            nt_edit(source,trace,nt_token_site+1,0,1,"assertion","wrong compiled callback token");
            let original=nt_proof(source,nt_image,trace);
            let loose=h_replace(original,"depth<=65534;","depth<=65535;");
            t_assert(!h_equal(loose,original),"missing shadow depth requirement");
            nt_replay(loose,"postcondition","only one free shadow row","  depth = 0x000000000000ffff\n");
        }else {
            nt_edit(source,trace,nt_bridge-15,0,1,"assertion","wrong dispatcher token");
            let site=nt_site(0x3b)+18;
            nt_edit(source,trace,site,load8(nt_image+site),load8(nt_image+site)^1,
                "assertion","mislinked shadow return");
        }
    }
    if h_equal(name,"branch") && h_equal(mode,"ir") {
        nt_edit(source,trace,nt_site(125),125,124,"postcondition","inverted checked signed branch");
    }
    if h_equal(name,"residue") && h_equal(mode,"ir") {
        // Only the negative control fixes a division witness. For -17
        // and 5, MOV RAX,RAX returns -3 instead of the remainder -2.
        let label="quotient returned in place of remainder";
        let mutation=nt_mutation(source,trace,nt_idiv+5,208,192,label);
        let bound="requires depth>=0 && depth<=65534;";
        t_assert(h_has(mutation,bound),"missing checked proof boundary");
        let fixed=h_replace(mutation,bound,h_cat(bound,"\nrequires x== -17 && y==5;"));
        nt_replay(fixed,"postcondition",label,"  x = 0xffffffffffffffef\n  y = 0x0000000000000005\n");
    }
}

fn nt_controls(name,mode,source,trace) {
    let direct=h_equal(mode,"direct");
    if h_equal(name,"add") {
        if direct {
            nt_edit(source,trace,nt_site(0x8d)+3,8,72,"postcondition","wrong LEA scale");
            nt_edit(source,trace,nt_site(0x8d),72,204,"assertion","unsupported instruction");
            nt_edit(source,trace,nt_bridge+19,load8(nt_image+nt_bridge+19),
                load8(nt_image+nt_bridge+19)^1,"assertion","mislinked callback");
            nt_edit(source,trace,nt_bridge+45,207,208,"assertion","wrong callback address");
            nt_edit(source,trace,nt_site(0x3b)+3,248,240,"assertion","wrong guard offset");
            let original=nt_proof(source,nt_image,trace);
            let pc=h_cat3("assert ok==1 && ns_pc==",h_int(nt_first),";");
            let wrong=h_cat3("assert ok==1 && ns_pc==",h_int(nt_first+1),";");
            t_assert(h_has(original,pc),"missing schedule boundary");
            nt_counterexample(h_replace(original,pc,wrong),"assertion","wrong schedule with unchanged code");
        } else {
            nt_edit(source,trace,nt_site(1)+1,1,41,"postcondition","subtraction for addition");
            nt_edit(source,trace,nt_site(0x8b)+3,56,48,"postcondition","wrong argument slot");
        }
    }
    if direct && h_equal(name,"difference") {
        let reversed=h_replace(source,"return x-y;","return y-x;");
        t_assert(!h_equal(source,reversed),"missing source-side control");
        nt_counterexample(nt_proof(reversed,nt_image,trace),"postcondition","reversed source operands");
    }
    if direct && h_equal(name,"less") {
        nt_site(156);
        nt_edit(source,trace,ns_next-2,156,157,"postcondition","inverted SETL");
    }
    if h_equal(name,"branch") {
        let edge=nt_site(125);
        if direct {
            nt_edit(source,trace,edge,125,124,"postcondition","inverted signed branch");
            nt_site(0x58);
            let pop=ns_next-1;
            nt_edit(source,trace,pop,load8(nt_image+pop),load8(nt_image+pop)^1,
                "postcondition","wrong register restore");
        } else {
            let disp=load8(nt_image+edge+1);
            nt_edit(source,trace,edge+1,disp,disp+1,"assertion","off-by-one branch target");
        }
    }
    if !direct && h_equal(name,"affine") {
        nt_site(0x69);
        nt_edit(source,trace,ns_next-1,3,5,"postcondition","changed multiplier in composed expression");
    }
    if direct && h_equal(name,"divide") {
        nt_site(0xd5);
        nt_edit(source,trace,ns_next-1,61,62,"postcondition","wrong division bias for negative words");
    }
    if direct && h_equal(name,"quotient") {
        // A two-byte NOP preserves the schedule but leaves RDX stale.
        let site=nt_image+nt_idiv-2;
        let old_bytes=load64(site);
        store64(site,(old_bytes & -65536)|0x9066);
        let proof=nt_proof(source,nt_image,trace);
        store64(site,old_bytes);
        nt_counterexample(proof,"assertion","missing CQO before IDIV");
    }
}

fn nt_shape(name) {
    if h_equal(name,"quotient") || h_equal(name,"residue") {
        t_assert(nt_idiv>=nt_first+2 && (load64(nt_image+nt_idiv-2)&65535)==0x9948,
            "expected signed division with a CQO prefix");
    }
    if h_equal(name,"long-branch") {
        let edge=nt_site(116);
        t_assert(load8(nt_image+edge)==15 && ns_next==edge+6 && ns_imm>127,
            "long branch fixture did not exercise a near JE");
    }
    return 0;
}
