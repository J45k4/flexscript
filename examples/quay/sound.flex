// Short original effects mixed into a stereo SDL queue. The game also
// runs with no audio device. A separate seed keeps the simulation repeatable.
import "engine";
global qs_device=0;
global qs_queue=0;
global qs_size=0;
global qs_voices=0;
global qs_wave=0;
global qs_chunk=0;
global qs_muted=0;
global qs_head=0;

fn qs_make(kind) {
    let v=qs_wave+kind*6000*8;let seed=29;let low=0;let body=0;
    let i=0;
    while i<6000 {
        seed=(seed*1664525+1013904223)&0xffffffff;
        let noise=(seed>>16)-32768;low=low+(noise-low)/4;body=body+(low-body)/18;
        let t=i;let sample=0;
        if kind<3 {
            let tail=4600-kind*900;
            let env=en_max(0,tail-t);
            sample=(body*4+low+noise*(1+kind)/6)*env/tail*env/tail;
            if t<125 {sample=sample+noise*(125-t)/150;}
            if kind==2 {sample=sample/3;}
        }else if kind==3 {
            if t>3600 {t=t-3600;}
            sample=(noise-low)*en_max(0,700-t)/2800;
        }else if kind==4 {
            sample=body*en_max(0,2400-t)/3400;
        }else {
            sample=(low+noise/3)*en_max(0,1400-t)/1750;
        }
        store64(v+i*8,sample);i=i+1;
    }
    return 1;
}
fn qs_open() {
    if gui__int("SDL_InitSubSystem",16,0,0,0,0,0)<0 {return 0;}
    let spec=gui__zero(alloc(64),64);gui__put32(spec,22050);
    store8(spec+4,16);store8(spec+5,128);store8(spec+6,2);store8(spec+9,2);
    qs_device=gui__int("SDL_OpenAudioDevice",0,0,spec,0,0,0);
    syscall(11,spec,64,0,0,0,0);
    if qs_device<=0 {qs_device=0;return 0;}
    qs_queue=gui__symbol("SDL_QueueAudio");qs_size=gui__symbol("SDL_GetQueuedAudioSize");
    qs_voices=gui__zero(alloc(12*24),12*24);qs_wave=alloc(6*6000*8);qs_chunk=alloc(4096);
    let i=0;while i<6 {qs_make(i);i=i+1;}
    gui__call("SDL_PauseAudioDevice",qs_device,0,0,0,0,0);return 1;
}
fn qs_play(kind,pan) {
    if !qs_device || qs_muted {return 0;}
    let v=qs_voices+qs_head*24;qs_head=(qs_head+1)%12;
    store64(v,qs_wave+kind*6000*8);store64(v+8,6000);store64(v+16,render__limit(pan,-80,80));return 1;
}
fn qs_mix() {
    if !qs_device {return 0;}
    let n=1024-ffi_call_i32(qs_size,qs_device,0,0,0,0,0)/4;if n<180 {return 0;}
    let i=0;
    while i<n {
        let l=0;let r=0;let v=qs_voices;
        while v<qs_voices+288 {
            if load64(v+8) {
                let s=load64(load64(v));let pan=load64(v+16);
                l=l+s*(100-pan);r=r+s*(100+pan);
                store64(v,load64(v)+8);store64(v+8,load64(v+8)-1);
            }
            v=v+24;
        }
        let p=qs_chunk+i*4;l=render__limit(l/210,-30000,30000);r=render__limit(r/210,-30000,30000);
        store8(p,l);store8(p+1,l>>8);store8(p+2,r);store8(p+3,r>>8);i=i+1;
    }
    return ffi_call_i32(qs_queue,qs_device,qs_chunk,n*4,0,0,0)==0;
}
fn qs_close() {
    if qs_device {
        gui__call("SDL_CloseAudioDevice",qs_device,0,0,0,0,0);qs_device=0;
        syscall(11,qs_voices,288,0,0,0,0);syscall(11,qs_wave,288000,0,0,0,0);
        syscall(11,qs_chunk,4096,0,0,0,0);
    }
    gui__call("SDL_QuitSubSystem",16,0,0,0,0,0);return 1;
}
