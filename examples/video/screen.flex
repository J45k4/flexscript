// A two-triangle display with top-left UV origin. Fit the source aspect
// ratio inside a 3.2 by 2 metre frame, without stretching the image.
import "../../libs/render/rdna.flex";
import "../../libs/video/rdna.flex";

// For a game loop, advance only when a new frame is due. Supply elapsed
// time in media ticks, relative to the first display frame. The recording
// example instead walks every frame, independent of the render clock.
fn screen_tick(movie,g,ticks) {
    if !movie || video_rdna_error(g) || ticks<0 {return 0;}
    let start=video_frame_pts(movie,0);
    let i=video_rdna_index(g)+1;
    while i<video_frames(movie) && video_frame_pts(movie,i)-start<=ticks {
        if !video_rdna_next(g) {return 0;}
        i=i+1;
    }
    return video_rdna_texture(g);
}

fn screen_vertex(tri,attr,i,x,y) {
    sc_v(tri+i*24,x,y,0);sc_v(attr+i*24,0,0,65536);
    store64(attr+72+i*16,(x>0)*65536);
    store64(attr+80+i*16,(y<0)*65536);return 0;
}
fn screen_half_width(movie) {
    return vid_min(104858,65536*video_width(movie)/video_height(movie));
}
fn screen_half_height(movie) {
    return vid_min(65536,104858*video_height(movie)/video_width(movie));
}
fn screen_mesh(movie) {
    let x=screen_half_width(movie);let y=screen_half_height(movie);
    let mark=h_mark();let t=h_take(160);let a=h_take(256);
    store64(t+72,1);store64(t+152,1);
    screen_vertex(t,a,0,-x,y);screen_vertex(t,a,1,-x,-y);screen_vertex(t,a,2,x,-y);
    screen_vertex(t+80,a+128,0,-x,y);screen_vertex(t+80,a+128,1,x,-y);
    screen_vertex(t+80,a+128,2,x,y);
    let mesh=path_mesh(t,2,a);h_reset(mark);return mesh;
}
