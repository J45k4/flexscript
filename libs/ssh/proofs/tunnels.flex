// Contracts over the same functions used by the native forwarding loop.
// The network, SSH peer and kernel are outside these contracts.
import "../tunnels.flex";

requires s>0 && readable_bytes(s,40);
reads bytes(s,40);
modifies nothing;
ensures result==(!load64(s+24) && load64(s+32)==3 && !load64(s+8)
    && load64(s)>=0 && load64(s)<=2147483647);
fn stu_prove_eligible(s) {return stu_eligible(s);}

ensures result==(port>=0 && port<=65535 && ((kind==3 && !target)
    || ((kind==1 || kind==2) && target>=1 && target<=65535)));
fn stu_prove_options(kind,port,target) {return stu_options(kind,port,target);}

// Only the registered -R port can select this rule's pinned destination.
// A local or dynamic listener with the same port cannot match it.
requires readable_bytes(rule,16) && load64(rule+8)>0 && load64(rule+8)<=65535;
reads bytes(rule,16);
modifies nothing;
ensures result==(load64(rule)==2 && load64(rule+8)==port);
ensures !result || (port>0 && port<=65535);
fn stu_prove_remote(rule,port) {return stu_remote_match(rule,port);}

// Listener rows, client pointers and the complete poll vector are disjoint.
// A SOCKS frame and decoded host fit in the upload scratch, and either
// relay slot can be filled to capacity without touching the other slot.
requires i>=0 && i<16 && j>=0 && j<24;
fn stu_prove_layout(i,j) {
    let rule=stu_rule(0,i);let slot=stu_slot(0,j);
    let size=stu_size();let count=stu_listeners()+stu_clients();
    let up=stu_up(0);let down=stu_down(0);let bytes=stu_bytes();
    assert rule>=1024 && rule+32+16*32<=size;
    assert slot>=64 && slot+8<=256;
    assert 336+8*count<=672 && 688+128<=1024;
    assert up>=112 && up+16+272+256<=down;
    assert up+16+32768==down;
    assert down+16+32768==bytes;
    return 0;
}

// Any truncated prefix is safe to inspect. In particular a domain length
// is read only after five bytes, and never exceeds the 262-byte frame.
requires n>=0 && n<=257 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result== -255 || (result>=2 && result<=257);
ensures n>=2 || result==2;
ensures n<2 || (result== -255)==(load8(p)!=5 || !load8(p+1));
ensures n<2 || result<0 || result==2+load8(p+1);
fn stu_prove_greeting(p,n) {return stu_need(1,p,n);}

requires n>=0 && n<=262 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result== -1 || result== -7 || result== -8 || (result>=4 && result<=262);
ensures n>=4 || result==4;
ensures n<4 || (result== -1)==(load8(p)!=5 || load8(p+2)!=0);
ensures n<4 || result== -1 || (result== -7)==(load8(p+1)!=1);
ensures n<4 || result<0 || (load8(p)==5 && load8(p+1)==1 && load8(p+2)==0);
ensures n<4 || result<0 || ((load8(p+3)==1 && result==10)
    || (load8(p+3)==4 && result==22) || (load8(p+3)==3 && ((n==4 && result==5)
        || (n>=5 && load8(p+4)>0 && result==7+load8(p+4)))));
ensures result!= -8 || (n>=4 && load8(p+3)!=1 && load8(p+3)!=4
    && (load8(p+3)!=3 || (n>=5 && load8(p+4)==0)));
fn stu_prove_request(p,n) {return stu_need(0,p,n);}

// Every binary IPv6 group fits four output bytes and has no leading zero.
requires writable_bytes(p,4);
reads bytes(p,4);
modifies bytes(p,4);
ensures result==1+((v&65535)>=16)+((v&65535)>=256)+((v&65535)>=4096);
ensures result==1 || load8(p)!=48;
ensures (load8(p)>=48 && load8(p)<=57) || (load8(p)>=97 && load8(p)<=102);
ensures result<=1 || (load8(p+1)>=48 && load8(p+1)<=57) || (load8(p+1)>=97 && load8(p+1)<=102);
ensures result<=2 || (load8(p+2)>=48 && load8(p+2)<=57) || (load8(p+2)>=97 && load8(p+2)<=102);
ensures result<=3 || (load8(p+3)>=48 && load8(p+3)<=57) || (load8(p+3)>=97 && load8(p+3)<=102);
fn stu_prove_group(p,v) {return stu_group(p,v&65535);}

// A two-byte method response leaves the rest of the frame untouched.
// A CONNECT response carries exactly six zero bytes of address and port.
requires writable_bytes(p,10);
reads bytes(p,10);
modifies bytes(p,10);
ensures load8(p)==5 && load8(p+1)==(code&255);
ensures !greeting || (result==2 && load64(p+2)==old(load64(p+2)));
ensures greeting || (result==10 && load8(p+2)==0 && load8(p+3)==1
    && (load64(p+2)>>16)==0);
fn stu_prove_reply(p,greeting,code) {return stu_reply(p,greeting,code);}

// A slow SOCKS receiver cannot lose an earlier reply. Check the real
// queue metadata and payload together, without assuming a zeroed slot.
requires writable_bytes(4120,8) && writable_bytes(4184,8) && writable_bytes(36992,26);
reads bytes(4120,8),bytes(4184,8),bytes(36992,26);
modifies bytes(4120,8),bytes(4184,8),bytes(36992,26);
ensures result==(old(load64(37000))==0);
ensures !result || (load64(4120)==next && load64(4184)==0 && load64(36992)==0
    && load64(37000)==10-8*(greeting!=0) && load8(37008)==5 && load8(37009)==(code&255));
ensures result || (load64(4120)==old(load64(4120)) && load64(4184)==old(load64(4184))
    && (forall i in 0..26: load8(36992+i)==old(load8(36992+i))));
fn stu_prove_answer(greeting,code,next) {return stu_answer(4096,greeting,code,next);}

// No TCP shutdown before the last download byte, or a second shutdown.
ensures result==(!sent && !remaining && eof!=0);
fn stu_prove_fin(sent,remaining,eof) {return stu_fin(sent,remaining,eof);}

// Include the channel ring and authentication checks in the FIN decision.
// Even after a wire EOF, either unread queue must hold off shutdown.
requires writable_bytes(4096,120) && readable_bytes(8192,88);
reads bytes(4096,120),bytes(8192,88);
modifies bytes(4208,8);
ensures result==(!sent && !remaining && !load64(4120) && load64(4128)==3
    && load64(8272)!=0 && !load64(8256));
fn stu_prove_drained(sent,remaining) {
    store64(4208,8192);
    return stu_fin(sent,remaining,ssh_channel_eof(4096));
}

requires phase>=1 && phase<=6;
ensures result==0 || result==1 || result==4 || result==5;
ensures phase!=5 || ((result&1)==(!eof && !closed && !up) && ((result&4)!=0)==(down!=0));
ensures phase!=3 || !result;
ensures phase!=4 || result==4;
ensures (phase!=1 && phase!=2 && phase!=6) || (result==1+3*(down!=0));
fn stu_prove_events(phase,eof,closed,up,down) {return stu_events(phase,eof,closed,up,down);}

// Even an arbitrary descriptor and count cannot append past the last
// local pollfd. A disabled descriptor occupies no slot.
requires writable_bytes(4128,8) && writable_bytes(4432,320);
requires events==0 || events==1 || events==4 || events==5;
reads bytes(4128,8),bytes(4432,320);
modifies bytes(4128,8),bytes(4432,320);
ensures result==(!events || (old(load64(4128))>=0 && old(load64(4128))<40
    && fd>=0 && fd<2147483648));
ensures !result || !events || (load64(4128)==old(load64(4128))+1 && load64(4128)<=40);
ensures !result || !events || load64(4432+8*old(load64(4128)))==(fd|(events<<32));
ensures (result && events) || load64(4128)==old(load64(4128));
fn stu_prove_watch(fd,events) {return stu_watch(4096,fd,events);}

// Clip the deadline-limited timeout (sg_wait in multiplex.flex) without
// converting a finite wait to an infinite one or delaying a due deadline.
requires ms>= -1 && ms<=2147483647;
ensures result>= -1 && result<=2147483647;
ensures !immediate || !result;
ensures !unwatched || (result>=0 && result<=10);
ensures ms<0 || (result>=0 && result<=ms);
ensures (result== -1)==(ms== -1 && !immediate && !unwatched);
ensures immediate || unwatched || result==ms;
fn stu_prove_wait(ms,immediate,unwatched) {
    return stu_clip(ms,immediate,unwatched);
}

ensures result==((1|2|4|(1<<14))&(~blocked)) && !(result&blocked);
fn stu_prove_mask(blocked) {return stu_mask(blocked);}
