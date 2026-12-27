// Locally generated, public-only throwaway fixtures. The signing keys were
// discarded. A self-signed Ed25519 CA issues both a P-256 leaf and a P-256
// intermediate. The latter issues an Ed25519 leaf with an empty subject,
// critical SAN and an authority issuer+serial pair. Both leaves are valid
// from 2025-01-01 through 2030-01-01 UTC. All issuer signatures were also
// verified independently by the Python cryptography library.
import "../x509.flex";

fn x509_test_root(dst) {
    return crypto_unhex("3082017d3082012fa003020102020101300506032b65703033310b30090603550406130246493110300e060355040a0c07546573742043413112301006035504030c095465737420526f6f743020170d3234303130313030303030305a180f32303535303130313030303030305a3033310b30090603550406130246493110300e060355040a0c07546573742043413112301006035504030c095465737420526f6f74302a300506032b657003210092ff7df7700312b33ca9e822b2a7c4f74417d6d7e0a885615c505c04612dcadaa366306430120603551d130101ff040830060101ff020101300e0603551d0f0101ff040403020106301d0603551d0e04160414431c79ec6b48c39c8d3a0e30eb77d138d6e7453a301f0603551d23041830168014431c79ec6b48c39c8d3a0e30eb77d138d6e7453a300506032b65700341002df8f67af757e000f1cd76b352d0d2727f2c99c8ae2505487d333e1719fafb8ba42aaaad0dd72591cf488646b58cdc098ea71fe65f853bbe23cf9f39f1f18701",770,dst,385);
}
fn x509_test_intermediate(dst) {
    return crypto_unhex("308201ae30820160a003020102020102300506032b65703033310b30090603550406130246493110300e060355040a0c07546573742043413112301006035504030c095465737420526f6f743020170d3234303130313030303030305a180f32303535303130313030303030305a3035310b30090603550406130246493110300e060355040a0c07546573742043413114301206035504030c0b54657374204973737565723059301306072a8648ce3d020106082a8648ce3d03010703420004498fcfdb2c4c7a5c8e47878a247635d040e1c2ce08b8d570cfd183d99399c80f26b8bd6dfe5e8dfc43230e38c7b38ab819aafebd46ba44e01b956ac8e25a5fdda366306430120603551d130101ff040830060101ff020100300e0603551d0f0101ff040403020106301d0603551d0e04160414f00a9b7592322f1a3d3ac88f06de72e599170e05301f0603551d23041830168014431c79ec6b48c39c8d3a0e30eb77d138d6e7453a300506032b6570034100cee317a0852989ab9537cb62dc661097d94d591faa4d2be7e92b4d9928e00c45a6047aab21de00e08678e6a0ba832e33f4350baf1e77ffc7e6d48e2f4ffccf00",868,dst,434);
}
fn x509_test_p_leaf(dst) {
    return crypto_unhex("30820211308201c3a003020102020103300506032b65703033310b30090603550406130246493110300e060355040a0c07546573742043413112301006035504030c095465737420526f6f74301e170d3235303130313030303030305a170d3330303130313030303030305a303e310b30090603550406130246493110300e060355040a0c0754657374204341311d301b06035504030c14646e732d66616c6c6261636b2e696e76616c69643059301306072a8648ce3d020106082a8648ce3d0301070342000402e4a05388f759aa378be8f03d85004e1444d4a565042baddb176bd6a6a2405739250b6057f902d6a09b48252abcddbc4ff3a81c82eaee1741a6a5eadff27017a381c13081be300c0603551d130101ff04023000300e0603551d0f0101ff040403020780301d0603551d0e04160414bb04944244c2afce9bf6e2d3501dbd90d4312a56301f0603551d23041830168014431c79ec6b48c39c8d3a0e30eb77d138d6e7453a30130603551d25040c300a06082b0601050507030130310603551d11042a302882106170692e736572766963652e74657374820e2a2e6578616d706c652e746573748704c0000201300a06042a03040504020500300a06042a03040604020500300506032b65700341003825b2c231932dc91c1b08d05bb5ceb2bb5f4fd9027b607ca63c70e34841279394bd64ff3a84d3ea57af4764367a865a43b33bdaa0f554bc5f9f7ab8571c1500",1066,dst,533);
}
fn x509_test_ed_leaf(dst) {
    return crypto_unhex("308201f63082019da003020102020104300a06082a8648ce3d0403023035310b30090603550406130246493110300e060355040a0c07546573742043413114301206035504030c0b5465737420497373756572301e170d3235303130313030303030305a170d3330303130313030303030305a3000302a300506032b65700321007b03c77967f462e307585bc812a99cbe55c4745df273076218a919a7c7b28585a38201003081fd300c0603551d130101ff04023000300e0603551d0f0101ff040403020780301d0603551d0e041604146fd6b5cdfccd77c60bce3995f5b55d19401a190e305b0603551d23045430528014f00a9b7592322f1a3d3ac88f06de72e599170e05a137a4353033310b30090603550406130246493110300e060355040a0c07546573742043413112301006035504030c095465737420526f6f7482010230130603551d25040c300a06082b0601050507030130340603551d110101ff042a302882106170692e736572766963652e74657374820e2a2e6578616d706c652e746573748704c0000201300a06042a03040504020500300a06042a03040604020500300a06082a8648ce3d040302034700304402207d66cfad5ead9caf6d8614c1f9f1371e0e569df765445c35b2f5ad8084895c4c02200924a3e558206d32c917a54fabfbdce60f4db8179c359331aef38a831293882c",1012,dst,506);
}
fn x509_test_p_public(dst) {
    return crypto_unhex("02e4a05388f759aa378be8f03d85004e1444d4a565042baddb176bd6a6a2405739250b6057f902d6a09b48252abcddbc4ff3a81c82eaee1741a6a5eadff27017",128,dst,64);
}
fn x509_test_ed_public(dst) {
    return crypto_unhex("7b03c77967f462e307585bc812a99cbe55c4745df273076218a919a7c7b28585",64,dst,32);
}
fn x509_test_p_signature(dst) {
    return crypto_unhex("3045022100e26d02dc14a3fa22d90f09df1ff77e77e8984c1d7f69e84b4d7e05701c062645022016d4ef9d1a7b552a0e3de2b753da6a8f2b43aa3b25a423b05333fb32201ab79f",142,dst,71);
}
fn x509_test_ed_signature(dst) {
    return crypto_unhex("b4df51bb9758f701edaf78b7fbdbe613def74ab4bb349505a9bb442bc2036ca9c493c90f33c1963926253d6ece00104fb52f165703e1310db30007042a95d708",128,dst,64);
}

// Signed negative controls, each differing only in the indicated TBS bytes
// and the corresponding valid signature from the same Ed25519 issuer.
fn x509_test_variant(out,src,n,offset,replacement,size,signature) {
    cr_copy(out,src,n);
    return crypto_unhex(replacement,size*2,out+offset,size)==size &&
           crypto_unhex(signature,128,out+n-64,64)==64;
}

// Root pathLenConstraint of zero excludes the intermediate.
fn x509_test_short_root(out,src,n) {
    return x509_test_variant(out,src,n,230,"00",1,"a1d0b2da18ccac56831deb91b3821339a8b249cebb6c90299fdffae4260228b2716e3b20c91e8de09c7a7a9abbca61f6679f1638d8ca3ae8be74273c679d8201");
}

// Intermediate lacks keyCertSign.
fn x509_test_bad_ca(out,src,n) {
    return x509_test_variant(out,src,n,294,"0780",2,"3851688e3d3362b920c943435d420c4fe28411ac518b7438c7df425f2193733cbf7c62bc7a8d369307e2e3ef5fc6fe83364bf2a37ad9e82d59e050e985bef701");
}

fn x509_test_bad_leaf(out,src,n,i) {
    // EKU permits client authentication only
    if i==0 {return x509_test_variant(out,src,n,383,"02",1,"39c39b81713d1fbcd8abb0658f1ec708793e5680b0c75a1b9d126eeb8ccdc3d37ae35d5e8fa0ee6070c76300f692346b6cc220a9cbed743d0c5e54822ace0906");}
    // Key usage permits key agreement only
    if i==1 {return x509_test_variant(out,src,n,297,"0308",2,"c17b960ef8d5846847cd4f56c1ece507b273fa337790dc12096d922fde20597e56c3e9a333c8926cf4afda5ac8b79ec9c4cf1f32b7cc0578f9ae12489540f50b");}
    // Unknown critical extension
    if i==2 {return x509_test_variant(out,src,n,289,"7e",1,"28624000f6a0bd7516b40bc050198cd4b8a9374e8b18de99acb6af601e96e620e183104e050ee5100475416bc8a295108dbf6696389852a6e358b4d0e57d2005");}
    // Noncritical unsupported name constraints
    if i==3 {return x509_test_variant(out,src,n,369,"1e",1,"07e9a19b192d620883260c50cd7a63e7a20ccd7fc3ce7f108c64bee8f84683b626bc33b826f05cf016e7084450054ed10b4707c9ef436fa226ba7f1cdf3dd404");}
    // Duplicate unknown noncritical extension
    if i==4 {return x509_test_variant(out,src,n,454,"05",1,"47cc1da6c7398f9b99f185cbdcaa4c991172e23e5132dacde02523cba37023b1fd407a0c7cb736c457dd36c646076e930ceffce6e8ea7fcc1ff584b1c4752d0a");}
    // Explicit default FALSE critical flag
    if i==5 {return x509_test_variant(out,src,n,292,"00",1,"3c1b42e54759c87ecb55a4b4b9bfa35fccd15fdf8ab0ae139028189a72c377731919f798fe4e57cab652a41e2630854892f3a2eff57fe01d0620982307b31b0f");}
    // Issuer mismatch despite correct signature
    if i==6 {return x509_test_variant(out,src,n,73,"3030",2,"8474d95f9052b4c701201a9e46193f225a46ef3ea48dd906ea724bfc2075680760b0c43fcad572153002231bd259fbe01842df8fb3bd78ab20d069914e98000a");}
    // Invalid calendar day
    if i==7 {return x509_test_variant(out,src,n,83,"323330",3,"20470f5e8d4df89a6efec1fe8e36ca4b0f9c7fd559fc2e44fd74a271e64635dd2b115621b07bdbf68cc5a9b72e8f6a4883467c3d056b3ac49d8abcbfe3a8b707");}
    // Invalid partial wildcard after a matching SAN
    if i==8 {return x509_test_variant(out,src,n,415,"612a2e",3,"7e5c244624ea70968b58d905bd7bc6eb642ddb5809680d1de1d868b1dc419fed5b19a23035a0511f46b887b405bd5794c35ff8401aa2d04755e854422fc2610e");}
    // Embedded NUL after a matching SAN
    if i==9 {return x509_test_variant(out,src,n,415,"6100",2,"6a9b8b48ee6d78d0a46278285a055b35e7576d6c08ae18ea1023a455690db0718df285de2b08c50346e99b4069bb37353de092409c69d6720e06f6d24fc74304");}
    // Mismatched authority key identifier
    if i==10 {return x509_test_variant(out,src,n,343,"42",1,"9ce5a0d3e27bd1fed28ed5af6682c4e0b2cf8ceb3273448010233d8d5b8975436889845c4daca42fe5c61e2e79fc4c3d56199128ccf3697517bc212fad8f4b0d");}
    // Off-curve leaf public key
    if i==11 {return x509_test_variant(out,src,n,199,"03",1,"6da0b981943388d8164f4032431ae6e0e4844fd0a4afc16a24e9bb0f088a6157c0899ec04117011185893737c915977fceb0b5a38c134b4970a7cf32df413606");}
    // Zero certificate serial number
    if i==12 {return x509_test_variant(out,src,n,15,"00",1,"43e5462d25195c39bfdfe80933c9bb8c563d6327c51dc306d6713cc0a78cfc54dc0bede62c63caa77a4c3fac581b02446f14ac9e1cf8b25a27ab1f17988eb60a");}
    return 0;
}
fn x509_test_bad_count() {return 13;}

fn x509_test_pair(slot,p,n) {store64(slot,p);store64(slot+8,n);return 1;}

// A negative fixture with a damaged signature would exercise the wrong check.
fn x509_test_signed(p,n,issuer) {
    let tbs=x509_body(p);
    let stop=x509_end(tbs,p+n,48);
    return stop && crypto_x509_verify_signature(issuer,0x0807,tbs,stop-tbs,p+n-64,64);
}

// Verify before, at and after both inclusive UTC bounds. Exercise the
// un-hashed TLS signature interface with an embedded NUL in the message.
fn x509_test_paths(tmp) {
    let root=tmp;
    let mid=tmp+1024;
    let leaf=tmp+2048;
    let ed=tmp+3072;
    let alt=tmp+4096;
    let chain=tmp+5120;
    let key=tmp+5248;
    let expected=tmp+5376;
    let sig=tmp+5504;
    let issuer=tmp+5632;
    let host="api.service.test";
    let msg="CertificateVerify\0example";
    let rn=x509_test_root(root);
    let mn=x509_test_intermediate(mid);
    let ln=x509_test_p_leaf(leaf);
    let en=x509_test_ed_leaf(ed);
    if rn<1 || mn<1 || ln<1 || en<1 {return 1;}
    if !x509_parse(root,rn,issuer,1,0,host,16,1800000000) {return 14;}
    x509_test_pair(chain,leaf,ln);
    x509_test_pair(chain+16,root,rn);
    let now=1800000000;
    if !crypto_x509_verify(chain,1,root,rn,host,16,now,key) {return 2;}
    if x509_test_p_public(expected)!=64 || load64(key)!=0x0403 || !crypto_equal(key+8,expected,64) {return 3;}
    let sn=x509_test_p_signature(sig);
    if !crypto_x509_verify_signature(key,0x0403,msg,25,sig,sn) {return 4;}
    if crypto_x509_verify_signature(key,0x0807,msg,25,sig,sn) ||
       crypto_x509_verify_signature(key,0x0403,msg,24,sig,sn) ||
       crypto_x509_verify_signature(key,0x0403,msg,25,sig,sn+1) {return 5;}
    store8(sig+sn-1,load8(sig+sn-1)^1);
    if crypto_x509_verify_signature(key,0x0403,msg,25,sig,sn) {return 6;}
    if !crypto_x509_verify(chain,2,root,rn,"API.Service.TEST",16,1735689600,key) {return 7;}
    if !crypto_x509_verify(chain,1,root,rn,"node.example.test",17,1893456000,key) {return 8;}
    if crypto_x509_verify(chain,1,root,rn,host,16,1735689599,key) ||
       crypto_x509_verify(chain,1,root,rn,host,16,1893456001,key) {return 9;}
    if crypto_x509_verify(chain,1,root,rn,"dns-fallback.invalid",20,now,key) ||
       crypto_x509_verify(chain,1,root,rn,"x.y.example.test",16,now,key) ||
       crypto_x509_verify(chain,1,root,rn,"example.test",12,now,key) ||
       crypto_x509_verify(chain,1,root,rn,"192.0.2.1",9,now,key) {return 10;}
    if crypto_x509_verify(chain,1,leaf,ln,host,16,now,key) ||
       crypto_x509_verify(chain,1,mid,mn,host,16,now,key) ||
       crypto_x509_verify(chain,1,root,rn-1,host,16,now,key) {return 11;}
    cr_fill(key,165,72);
    cr_fill(expected,165,72);
    x509_test_pair(chain,alt,ln);
    let i=0;
    while i<x509_test_bad_count() {
        if !x509_test_bad_leaf(alt,leaf,ln,i) || !x509_test_signed(alt,ln,issuer) {return 12;}
        if crypto_x509_verify(chain,1,root,rn,host,16,now,key) {return 20+i;}
        if !crypto_equal(key,expected,72) {return 13;}
        i=i+1;
    }
    cr_copy(alt,leaf,ln);
    store8(alt+ln-1,load8(alt+ln-1)^1);
    if crypto_x509_verify(chain,1,root,rn,host,16,now,key) {return 34;}
    x509_test_pair(chain,leaf,ln+1);
    if crypto_x509_verify(chain,1,root,rn,host,16,now,key) {return 35;}
    x509_test_pair(chain,ed,en);
    x509_test_pair(chain+16,mid,mn);
    x509_test_pair(chain+32,root,rn);
    if !crypto_x509_verify(chain,2,root,rn,host,16,now,key) {return 36;}
    if x509_test_ed_public(expected)!=32 || load64(key)!=0x0807 || !crypto_equal(key+8,expected,32) {return 37;}
    cr_fill(expected,0,32);
    if !crypto_equal(key+40,expected,32) {return 38;}
    sn=x509_test_ed_signature(sig);
    if !crypto_x509_verify_signature(key,0x0807,msg,25,sig,sn) {return 39;}
    if crypto_x509_verify_signature(key,0x0403,msg,25,sig,sn) ||
       crypto_x509_verify_signature(key,0x0807,msg,24,sig,sn) ||
       crypto_x509_verify_signature(key,0x0807,msg,25,sig,sn-1) {return 40;}
    store8(sig,load8(sig)^1);
    if crypto_x509_verify_signature(key,0x0807,msg,25,sig,sn) {return 41;}
    if !crypto_x509_verify(chain,3,root,rn,host,16,now,key) ||
       !crypto_x509_verify(chain,1,mid,mn,host,16,now,key) {return 42;}
    if crypto_x509_verify(chain,1,root,rn,host,16,now,key) {return 43;}
    if !x509_test_short_root(alt,root,rn) || !x509_test_signed(alt,rn,issuer) ||
       crypto_x509_verify(chain,2,alt,rn,host,16,now,key) {return 44;}
    x509_test_pair(chain+16,alt,mn);
    if !x509_test_bad_ca(alt,mid,mn) || !x509_test_signed(alt,mn,issuer) ||
       crypto_x509_verify(chain,2,root,rn,host,16,now,key) {return 45;}
    x509_test_pair(chain+16,mid,mn);
    x509_test_pair(chain+32,mid,mn);
    if crypto_x509_verify(chain,3,root,rn,host,16,now,key) {return 46;}
    cr_copy(alt,root,rn);
    store8(alt+rn-1,load8(alt+rn-1)^1);
    x509_test_pair(chain+32,alt,rn);
    if crypto_x509_verify(chain,3,root,rn,host,16,now,key) ||
       crypto_x509_verify(chain,2,alt,rn,host,16,now,key) {return 47;}
    return 0;
}

fn x509_test_inputs(tmp) {
    let root=tmp;
    let leaf=tmp+1024;
    let chain=tmp+2048;
    let key=tmp+2304;
    let host=tmp+2432;
    let rn=x509_test_root(root);
    let ln=x509_test_p_leaf(leaf);
    let now=1800000000;
    cr_copy(host,"api.service.test",16);
    cr_fill(key,85,72);
    x509_test_pair(chain,leaf,ln);
    if crypto_x509_verify(0,1,root,rn,host,16,now,key) ||
       crypto_x509_verify(chain,0,root,rn,host,16,now,key) ||
       crypto_x509_verify(chain,17,root,rn,host,16,now,key) ||
       crypto_x509_verify(chain,0x7fffffffffffffff,root,rn,host,16,now,key) {return 50;}
    if crypto_x509_verify(chain,1,0,rn,host,16,now,key) ||
       crypto_x509_verify(chain,1,root,1048577,host,16,now,key) ||
       crypto_x509_verify(chain,1,root,rn,host,-1,now,key) ||
       crypto_x509_verify(chain,1,root,rn,0,16,now,key) ||
       crypto_x509_verify(chain,1,root,rn,host,16,now,0) {return 51;}
    if crypto_x509_verify(chain,1,root,rn,host,16,now,leaf+ln-1) ||
       crypto_x509_verify(chain,1,root,rn,host,16,now,root) ||
       crypto_x509_verify(chain,1,root,rn,host,16,now,chain+8) ||
       crypto_x509_verify(chain,1,root,rn,host,16,now,host) {return 52;}
    x509_test_pair(chain,0x7ffffffffffffff0,64);
    if crypto_x509_verify(chain,1,root,rn,host,16,now,key) {return 53;}
    x509_test_pair(chain,leaf,-1);
    if crypto_x509_verify(chain,1,root,rn,host,16,now,key) {return 54;}
    // Every proper prefix must be rejected without exposing partial output.
    let i=0;
    while i<ln {
        x509_test_pair(chain,leaf,i);
        if crypto_x509_verify(chain,1,root,rn,host,16,now,key) {return 55;}
        i=i+1;
    }
    i=0;
    while i<72 {if load8(key+i)!=85 {return 56;}i=i+1;}
    store64(key,0x0804);
    if crypto_x509_verify_signature(key,0x0804,host,16,leaf,64) ||
       crypto_x509_verify_signature(0,0x0807,host,16,leaf,64) ||
       crypto_x509_verify_signature(key,0x0403,host,-1,leaf,64) ||
       crypto_x509_verify_signature(key,0x0807,host,16,0,64) {return 57;}
    x509_test_pair(chain,leaf,ln);
    if !crypto_x509_verify(chain,1,root,rn,host,16,now,key) {return 58;}
    return 0;
}

fn x509_test_dates() {
    let bad=0x8000000000000000;
    if x509_time(23,"500101000000Z",13)!= -631152000 || x509_time(23,"700101000000Z",13)!=0 ||
       x509_time(23,"000229000000Z",13)!=951782400 || x509_time(23,"491231235959Z",13)!=2524607999 {return 60;}
    if x509_time(24,"20500101000000Z",15)!=2524608000 || x509_time(24,"24000229000000Z",15)!=13574563200 ||
       x509_time(24,"99991231235959Z",15)!=253402300799 {return 61;}
    if x509_time(24,"21000229000000Z",15)!=bad || x509_time(24,"20491231235959Z",15)!=bad ||
       x509_time(23,"990229000000Z",13)!=bad || x509_time(23,"241331000000Z",13)!=bad ||
       x509_time(23,"240431000000Z",13)!=bad || x509_time(23,"240100000000Z",13)!=bad {return 62;}
    if x509_time(23,"240101235960Z",13)!=bad || x509_time(23,"240101240000Z",13)!=bad ||
       x509_time(23,"240101236000Z",13)!=bad || x509_time(23,"240101220000+",13)!=bad ||
       x509_time(23,"24a101000000Z",13)!=bad || x509_time(23,"2401010000Z",11)!=bad {return 63;}
    if x509_in_window(1,0,1) || x509_in_window(bad,0,0) || x509_in_window(0,bad,0) ||
       !x509_in_window(0,0,0) {return 64;}
    return 0;
}

fn x509_test_names(tmp) {
    if !x509_dns("localhost",9,0) || !x509_dns("xn--bcher-kva.example",21,0) ||
       !x509_dns("*.a.b",5,1) || !x509_dns("12.34.56.d",10,0) {return 70;}
    if x509_dns("*.test",6,1) || x509_dns("*.a.b",5,0) || x509_dns("a.*.b",5,1) ||
       x509_dns("foo*.a.b",8,1) || x509_dns("a..b",4,0) || x509_dns("a.b.",4,0) ||
       x509_dns(".a.b",4,0) || x509_dns("a.1",3,0) || x509_dns("a.\0b",4,0) {return 71;}
    if x509_dns("a.-b",4,0) || x509_dns("-a.b",4,0) || x509_dns("a-.b",4,0) ||
       x509_dns("a.b-",4,0) || x509_dns("a.b_c",5,0) || x509_dns("::1",3,0) {return 72;}
    cr_fill(tmp,97,254);
    if !x509_dns(tmp,63,0) || x509_dns(tmp,64,0) {return 73;}
    store8(tmp+63,46);store8(tmp+127,46);store8(tmp+191,46);
    if !x509_dns(tmp,253,0) || x509_dns(tmp,254,0) {return 74;}
    if !x509_dns_match("*.a.b",5,"Foo.A.B",7) || x509_dns_match("*.a.b",5,"a.b",3) ||
       x509_dns_match("*.a.b",5,"x.y.a.b",7) || x509_dns_match("*.a.b",5,"x.za.b",6) {return 75;}
    if crypto_unhex("3114300806035504030c0141300806035504030c0142",44,tmp,22)!=22 ||
       !x509_name(tmp,tmp+22,0) {return 76;}
    store8(tmp+11,67);
    if x509_name(tmp,tmp+22,0) || x509_name(tmp,tmp,0) || !x509_name(tmp,tmp,1) {return 77;}
    if crypto_unhex("eda080e08080f4908080f09f9880",28,tmp,14)!=14 ||
       x509_attribute(12,tmp,tmp+3) || x509_attribute(12,tmp+3,tmp+6) ||
       x509_attribute(12,tmp+6,tmp+10) || !x509_attribute(12,tmp+10,tmp+14) ||
       x509_attribute(12,tmp+10,tmp+13) {return 78;}
    return 0;
}

fn x509_test_der(tmp) {
    let p=tmp;
    let out=tmp+128;
    if crypto_unhex("3006020101020102",16,p,8)!=8 || !x509_ecdsa(p,8,out) ||
       load8(out+31)!=1 || load8(out+63)!=2 {return 80;}
    let i=0;
    while i<31 {if load8(out+i) || load8(out+32+i) {return 81;}i=i+1;}
    store8(p+4,0);
    if x509_ecdsa(p,8,0) {return 82;}
    store8(p+4,128);
    if x509_ecdsa(p,8,0) {return 83;}
    if crypto_unhex("300702020080020101",18,p,9)!=9 || !x509_ecdsa(p,9,out) ||
       load8(out+31)!=128 || load8(out+63)!=1 {return 84;}
    store8(p+5,127);
    if x509_ecdsa(p,9,out) {return 85;}
    if crypto_unhex("30800601010000",14,p,7)!=7 || x509_end(p,p+7,48) {return 86;}
    if crypto_unhex("308103060101",12,p,6)!=6 || x509_end(p,p+6,48) {return 87;}
    if crypto_unhex("3082008000",10,p,5)!=5 || x509_end(p,p+256,48) {return 88;}
    if crypto_unhex("3083010000",10,p,5)!=5 || x509_size(p,65541,48)!=65541 ||
       x509_size(p,65540,48) || x509_header(p)!=5 {return 89;}
    // Unknown OIDs, wrong curves, and prohibited NULL parameters.
    if crypto_unhex("06032b65700500",14,p,7)!=7 || x509_algorithm(p,p+7,0) ||
       x509_algorithm(p,p+7,1) || x509_algorithm(p,p+5,1)!=0x0807 {return 90;}
    if crypto_unhex("06072a8648ce3d020106082a8648ce3d030107",38,p,19)!=19 ||
       x509_algorithm(p,p+19,1)!=0x0403 || x509_algorithm(p,p+19,0) {return 91;}
    store8(p+18,8);
    if x509_algorithm(p,p+19,1) {return 92;}
    if crypto_unhex("06082a8648ce3d040302",20,p,10)!=10 || x509_algorithm(p,p+10,0)!=0x0403 {return 93;}
    store8(p+9,3);
    if x509_algorithm(p,p+10,0) {return 94;}
    if crypto_unhex("558000818000",12,p,6)!=6 || x509_oid(p,p+3) ||
       !x509_oid(p+3,p+6) || x509_oid(p+3,p+5) {return 95;}
    return 0;
}

fn x509_test_policy(p) {
    if crypto_unhex("30060101ff020100",16,p,8)!=8 || !x509_basic(p,p+8,1,0) ||
       x509_basic(p,p+8,1,1) || x509_basic(p,p+8,0,0) {return 100;}
    store8(p+7,128);
    if x509_basic(p,p+8,1,0) {return 101;}
    if crypto_unhex("3003010100",10,p,5)!=5 || x509_basic(p,p+5,1,0) || x509_basic(p,p+5,0,0) {return 102;}
    store8(p+1,0);
    if x509_basic(p,p+2,1,0) || !x509_basic(p,p+2,0,0) {return 103;}
    if crypto_unhex("03020780",8,p,4)!=4 || !x509_usage(p,p+4,0,0x0807) || x509_usage(p,p+4,1,0x0403) {return 104;}
    store8(p+2,6);
    if x509_usage(p,p+4,0,0x0807) {return 105;}
    store8(p+2,7);store8(p+3,129);
    if x509_usage(p,p+4,0,0x0403) {return 106;}
    if crypto_unhex("0303078880",10,p,5)!=5 || !x509_usage(p,p+5,0,0x0403) ||
       x509_usage(p,p+5,0,0x0807) {return 107;}
    store8(p+3,128);
    if x509_usage(p,p+5,0,0x0403) {return 108;}
    if crypto_unhex("30060604551d2500",16,p,8)!=8 || x509_eku(p,p+8) {return 109;}
    if crypto_unhex("2b06010505070118",16,p,8)!=8 || x509_extension_id(p,8)!= -1 {return 110;}
    // Empty subject mandates a critical SAN. A CA must have a critical BC.
    let cert=p+256;
    if crypto_unhex("a310300e300c0603551d1104053003820161",36,p,18)!=18 ||
       x509_extensions(p,p+18,cert,0,0,"a",1,1) || !x509_extensions(p,p+18,cert,0,0,"a",1,0) ||
       x509_extensions(p,p+18,cert,1,0,"a",1,0) {return 111;}
    if crypto_unhex("a310300e300c0603551d13040530030101ff",36,p,18)!=18 ||
       x509_extensions(p,p+18,cert,1,0,"a",1,0) {return 112;}
    return 0;
}

fn main() {
    let tmp=cr_alloc(65541);
    if !tmp {return 255;}
    let rc=x509_test_paths(tmp);
    if !rc {rc=x509_test_inputs(tmp);}
    if !rc {rc=x509_test_dates();}
    if !rc {rc=x509_test_names(tmp);}
    if !rc {rc=x509_test_der(tmp);}
    if !rc {rc=x509_test_policy(tmp);}
    cr_free(tmp,65541);
    return rc;
}
