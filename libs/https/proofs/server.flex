// Contracts for the listener and request adapter. TLS and HTTP/2 have
// separate suites. All pointers below denote model memory, never sockets.
import "../server.flex";

ensures result==(port>=0 && port<=65535 && body>=0 && body<=1073741824 &&
    budget>=0 && timeout>=1 && timeout<=2147483647);
fn nhs_prove_limits(port,body,budget,timeout) {return nhs_limits(port,body,budget,timeout);}

requires start>=0 && start<64 && i>=0 && i<64;
ensures result>=0 && result<64;
ensures result==start+i || result==start+i-64;
ensures (result==start)==(i==0);
fn nhs_prove_rotation(start,i) {return nhs_index(start,i);}

requires start>=0 && start<64 && i>=0 && i<64 && j>=0 && j<64 && i!=j;
ensures result==1;
fn nhs_prove_distinct_slots(start,i,j) {return nhs_index(start,i)!=nhs_index(start,j);}

requires i>=0 && i<64;
ensures result>=656 && result+8<=1168;
fn nhs_prove_layout(i) {
    let poll=nhs_events(0,i);let slot=nhs_slot(0,i);
    let size=nhs_size();let conn=nhs_connection_size();
    let wire=nhs_wire(0);let headers=nhs_headers(0);
    assert poll>=136+8 && poll+8<=656;
    assert slot>=136+8*65 && slot+8<=size;
    assert wire>=192+24;
    assert wire+16384==headers;
    assert headers+8192==conn;
    return slot;
}

requires fd<=2147483647;
ensures fd>=0 || result==0xffffffff;
ensures fd<0 || (result&0xffffffff)==fd;
ensures fd<0 || ((result>>32)==4)==(writing!=0);
ensures fd<0 || ((result>>32)==1)==(!writing);
ensures (result>>48)==0;
fn nhs_prove_interest(fd,writing) {return nhs_pollfd(fd,writing);}

requires now>=0 && delay>=0 && delay<=2147483647;
ensures result>=0 && result<=delay;
ensures (!result)==(immediate || now>=deadline || !delay);
ensures result==0 || (result<=deadline-now && (result==delay || result==deadline-now));
fn nhs_prove_delay(delay,now,deadline,immediate) {
    return nhs_poll_delay(delay,now,deadline,immediate);
}

requires n>0;
ensures result>0 && result<=16384 && result<=n;
ensures result==16384 || result==n;
ensures n-result>=0 && n-result<n;
fn nhs_prove_record(n) {return nhs_chunk(n);}

requires writable_bytes(c,64);
requires at>=0 && at<16384 && k>0 && k<=n && n<=16384-at;
reads bytes(c+48,16);
modifies bytes(c+48,16);
ensures result==1 && load64(c+48)==at+k && load64(c+56)==n-k;
ensures load64(c+48)>at && load64(c+56)>=0 && load64(c+56)<n;
ensures load64(c+48)<=16384 && load64(c+56)<=16384 && at+n<=16384;
fn nhs_prove_wire(c,at,n,k) {return nhs_wire_advance(c,at,n,k);}

requires at<0 || at>=16384 || k<1 || k>n || n>16384-at;
reads nothing;
modifies nothing;
ensures result== -1;
fn nhs_prove_wire_reject(c,at,n,k) {return nhs_wire_advance(c,at,n,k);}

requires prior<0 || prior>used || used>budget;
ensures result== -1;
fn nhs_prove_invalid_room(used,prior,budget) {return nhs_available(used,prior,budget);}

// Each subtraction is of two ordered, nonnegative balances. Establish
// the same bound for the other slots and for the remaining credit.
requires debit>=0 && debit<=total;
ensures result==total-debit && result>=0 && result<=total;
fn nhs_prove_balance(total,debit) {return total-debit;}

requires prior>=0 && prior<=used && used<=budget;
ensures result==budget-(used-prior);
ensures result>=0 && result<=budget;
fn nhs_prove_room(used,prior,budget) {
    let others=nhs_prove_balance(used,prior);
    let room=nhs_prove_balance(budget,others);
    let available=nhs_available(used,prior,budget);
    assert available==room;
    return available;
}

// Listener at 4096 and slot at 8192. The symbolic initial balances are
// written into the exact words read by the production charge operation.
// Replacing a request with an echoed body can consume the slot's own
// reservation, but never another connection's bytes.
requires writable_bytes(4096,48) && writable_bytes(8192,112);
requires prior>=0 && prior<=used && used<=budget && used<=1099511627776;
requires amount>=0 && amount<=17179869184;
requires used-prior+amount<=budget && used-prior+amount<=1099511627776;
reads bytes(4128,16),bytes(8192,8),bytes(8296,8);
modifies bytes(4128,16),bytes(8192,8),bytes(8296,8);
ensures result==1 && load64(8296)==amount;
ensures load64(4136)>=0 && load64(4136)==(used-prior)+amount;
fn nhs_prove_charge(used,prior,budget,amount) {
    store64(8192,4096);store64(4128,budget);store64(4136,used);store64(8296,prior);
    return nhs_charge(8192,amount);
}

requires writable_bytes(4096,48) && writable_bytes(8192,112);
requires prior>=0 && prior<=used && used<=budget && used<=1099511627776;
requires amount<0 || amount>17179869184 || used-prior+amount>budget || used-prior+amount>1099511627776;
reads bytes(4128,16),bytes(8192,8),bytes(8296,8);
modifies bytes(4128,16),bytes(8192,8),bytes(8296,8);
ensures !result && load64(4136)==used && load64(8296)==prior;
fn nhs_prove_budget_reject(used,prior,budget,amount) {
    store64(8192,4096);store64(4128,budget);store64(4136,used);store64(8296,prior);
    return nhs_charge(8192,amount);
}

requires writable_bytes(p,8192) && n>=0 && n<3 && byte>=0 && byte<=255;
reads bytes(p+n,1);
modifies bytes(p+n,1);
ensures !result && load8(p+n)==byte;
fn nhs_prove_short_header(p,n,byte) {return nhs_header_byte(p,n,byte);}

requires writable_bytes(p,8192) && n>=3 && n<8192 && byte>=0 && byte<=255;
reads bytes(p+n-3,4);
modifies bytes(p+n,1);
ensures load8(p+n)==byte;
ensures (result==n+1)==(load8(p+n-3)==13 && load8(p+n-2)==10 && load8(p+n-1)==13 && byte==10);
ensures result<=0 || (result>=4 && result<=8192 && result==n+1);
ensures result>0 || (result== -1 && n==8191) || (!result && n<8191);
fn nhs_prove_header(p,n,byte) {return nhs_header_byte(p,n,byte);}

requires n<0 || n>=8192;
reads nothing;
modifies nothing;
ensures result== -1;
fn nhs_prove_header_full(p,n,byte) {return nhs_header_byte(p,n,byte);}

requires header>=4 && header<=8192 && n>=0 && n<=16384;
requires limit>=0 && limit<=1073741824 && length>=0;
ensures (result==413)==(length>limit);
ensures (result==200)==(length<=limit && n==length);
ensures (!result)==(length<=limit && n<length);
ensures (result==400)==(length<=limit && n>length);
fn nhs_prove_request_length(header,length,n,limit) {
    return http_body_status(header,length,header+n,limit);
}

ensures (result>=0)==(have>=0 && have<=size && size<=1073741824 && n>=0 && n<=16384 && have+n<=size);
ensures result== -1 || (result==have+n && result>=0 && result<=size);
ensures result<0 || (result==size)==(have+n==size);
fn nhs_prove_body(have,size,n) {return nhs_body_next(have,size,n);}

requires host || length;
ensures result== -1;
fn nhs_prove_single_framing(host,length,other_host,other_length,transfer) {
    let first=http_framing(0,host,length,0);
    let next=http_framing(first,other_host,other_length,transfer);
    return http_framing(next,host,length,0);
}

ensures result== -1;
fn nhs_prove_no_transfer_coding(seen,host,length) {return http_framing(seen,host,length,1);}

ensures (result== -1)==(status<200 || status>599 || n<0 || n>1073741824);
ensures result<0 || ((!result)==(!n || head || status==204 || status==205 || status==304));
ensures result<=0 || result==n;
fn nhs_prove_response_size(status,head,n) {return h2s_payload(status,head,n);}

requires s>0 && readable_bytes(s,72) && !load64(s+64);
reads bytes(s+64,8);
modifies nothing;
ensures !result;
fn nhs_prove_unselected(s) {
    return https_server_request(s) | https_server_body(s) | https_server_size(s)
        | https_server_protocol(s) | https_server_stream_id(s) | https_server_name(s)
        | https_server_version(s) | https_server_suite(s) | https_server_resumed(s)
        | https_server_client_fingerprint(s);
}
