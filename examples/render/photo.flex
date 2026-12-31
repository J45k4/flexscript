import "engine";
import "../../scripts/lib/build.flex";

// Resolve between input polls. A camera move or edit redraws the scene
// and cancels the pending shutter without saving an unfinished frame.
fn render_photo_step(e,path,i,count,pupil,focus,softness) {
    if focus && pupil>=focus {pupil=focus-1;}
    let bytes=engine_width(e)*engine_height(e)*4;let out=0;
    if i+1==count {out=engine_buffer(bytes);if !out {return 0;}}
    let ok=engine_photo_sample(e,out,i,count,pupil,focus,softness);
    if out {
        if ok {ok=comp_png(path,out,engine_width(e),engine_height(e));}
        engine_buffer_free(out,bytes);
        if ok {
            h_print(2,h_cat3("Saved ",path,"  "));h_print(2,engine_photo_method_name(e));
            if engine_photo_reason(e) {h_print(2,h_cat3(" (",engine_photo_reason_name(e),")"));}
            h_print(2,"\n");
        }
    }
    return ok;
}
