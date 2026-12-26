// Sound effects are rebuilt from the edited source clock. A free-running
// engine follows thrust and time dilation. Each crossing moves a short air
// rush across the stereo field, with a heavier impact for a missed gate.
import "director-edit.flex";
import "flight-audio.flex";
import "../../libs/video/pcm.flex";

fn director_mix(src,q,start_us,n) {
    let track=score_track(n);if !track {return 0;}
    let i=0;let voice=pilot_voice(65536);let oldrun=0;let oldtime=0;let gate=0;let status=0;
    while i<n {
        let us=gas_min(director_end(q)*1000-1,start_us+i/48*1000);
        let c=cine_find_cut_us(q,us);let run=director_cut_run(src,c);
        let take=load64(run+24);let s=load64(take+16);
        let t=director_local_us(run,cine_source_us(q,c,us));
        pilot_take_sample(s,take,t);
        // A montage can jump several gates in one cut. Do not invent a
        // passing sound for a checkpoint omitted by the editor.
        if run==oldrun && sc_abs(t-oldtime)<=5000 &&
           (gate<pilot_checkpoints(s) || (!status && pilot_state(s)<0)) {
            pilot_pass(track,i,load64(s+24)/8,pilot_state(s)<0);
        }
        gate=pilot_checkpoints(s);status=pilot_state(s);oldrun=run;oldtime=t;
        let rate=gas_min(98304,sc_abs(cine_source_rate(q,c,us)));
        i=pilot_engine(voice,track,i,gas_min(n,i+48),s,rate,1);
    }
    return track;
}
// Give the existing native WAV/AAC path a seekable anonymous PCM file.
// No temporary soundtrack to publish, race another game for, or clean up.
fn director_sound(src,q,fps,start,frames) {
    let n=video_samples_at(frames,fps,1,48000);
    let track=director_mix(src,q,cine_frame_us(start,fps,1),n);if !track {return -1;}
    let attack=gas_min(n/4,3360);let release=gas_min(n/3,11952);let i=0;
    while i<n*2 {
        let v=score_knee(load64(track+8*i))*score_env(i/2,n,attack,release)>>15;
        store8(track+2*i,v);store8(track+2*i+1,v>>8);i=i+1;
    }
    let fd=syscall(319,"Orbit flight mix",1,0,0,0,0);
    if fd>=0 {
        let p=h_take(44);
        bytes_copy(p,"RIFF",4);bytes_store32(p+4,36+n*4);bytes_copy(p+8,"WAVEfmt ",8);
        bytes_store32(p+16,16);bytes_store32(p+20,0x00020001);bytes_store32(p+24,48000);
        bytes_store32(p+28,192000);bytes_store32(p+32,0x00100004);bytes_copy(p+36,"data",4);
        bytes_store32(p+40,n*4);
        if h_write(fd,p,44)!=44 || h_write(fd,track,n*4)!=n*4 {h_close(fd);fd= -1;}
    }
    score_drop(track);return fd;
}
