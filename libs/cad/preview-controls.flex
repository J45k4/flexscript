// Optional window input for the CAD preview. The event handler returns
// -1 to close, 0 to wait, and 1 to repaint. No authoring or file I/O.
import "preview.flex";

fn cad_preview_home(ctx) {
    render_orbit_fit(cad_preview_orbit(ctx));
    return cad_preview_camera(ctx,72000,15000,90,1);
}
fn cad_preview_event(ctx,event) {
    let kind=gui_event_kind(event);
    if kind==GUI_QUIT || kind==GUI_CLOSE {return -1;}
    let orbit=cad_preview_orbit(ctx);let view=cad_preview_view(ctx);
    if kind==GUI_RESIZE || kind==GUI_EXPOSE || kind==GUI_RENDER_RESET {return 1;}
    if kind==GUI_FOCUS && !gui_event_code(event) {render_orbit_end(orbit);return 0;}
    if kind==GUI_KEY_DOWN {
        let key=gui_event_code(event);
        if key==GUI_KEY_ESCAPE {return -1;}
        if key==9 || key==74 {return cad_preview_home(ctx);}
        if key==18 {return render_orbit_set_ortho(orbit,!render_orbit_ortho(orbit));}
        if key>=30 && key<=35 {return render_orbit_standard_view(orbit,key-30);}
        if key==GUI_KEY_LEFT {return render_orbit_rotate(orbit,-5000,0);}
        if key==GUI_KEY_RIGHT {return render_orbit_rotate(orbit,5000,0);}
        if key==GUI_KEY_UP_ARROW {return render_orbit_rotate(orbit,0,5000);}
        if key==GUI_KEY_DOWN_ARROW {return render_orbit_rotate(orbit,0,-5000);}
        return 0;
    }
    let win=cad_preview_window(ctx);let w=gui_width(win);let h=gui_height(win);
    let x=gui_event_x(event);let y=gui_event_y(event);
    if kind==GUI_MOUSE_DOWN {
        let mode=RENDER_DRAG_ORBIT;
        if gui_event_button(event)!=1 {mode=RENDER_DRAG_PAN;}
        render_orbit_begin(orbit,view,mode,x,y,0,w,h);return 0;
    }
    if kind==GUI_MOUSE_MOVE {return render_orbit_move(orbit,view,x,y,w,h);}
    if kind==GUI_MOUSE_UP {return render_orbit_end(orbit);}
    if kind==GUI_WHEEL {return render_orbit_zoom_wheel(orbit,view,gui_event_dy(event),x,y,w,h,1);}
    return 0;
}
fn cad_preview_run(ctx) {
    if !ctx || !load64(ctx) || !load64(ctx+48) {return cg_fail("Expected a windowed preview");}
    let event=m_take(128);let dirty=1;
    while 1 {
        let mark=m_mark();
        if dirty {
            let win=cad_preview_window(ctx);
            if gui_pixel_width(win)>0 && gui_pixel_height(win)>0 && !cad_preview_draw(ctx) {
                return cg_fail("Cannot draw the CAD view");
            }
            dirty=0;
        }
        gui_wait(500);
        while gui_poll(event) {
            let action=cad_preview_event(ctx,event);
            if action<0 {m_reset(mark);return 1;}
            if action {dirty=1;}
        }
        m_reset(mark);
    }
    return 1;
}
