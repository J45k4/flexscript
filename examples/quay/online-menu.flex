// The setup fields use the same ASCII limits as the lobby protocol. Keep
// separate codes for creating and joining when switching between the tabs.
global qnu_fields=0;
global qnu_join=0;
global qnu_focus=0;
global qnu_cursor=0;
global qnu_select=0;
global qnu_copied=0;
// Draft settings. A failed connection must never turn on co-op simulation.
global qnu_coop=0;
global qnu_side=0;
global qnu_level=1;

fn qnu_field(id) {return qnu_fields+16*id;}
fn qn_ui_init() {
    if qnu_fields {return 1;}
    qnu_fields=h_take(160);gui__zero(qnu_fields,160);
    h_copy(qnu_field(3),"27019",6);return 1;
}
fn qnu_edit(id) {
    qnu_focus=id;qnu_cursor=h_len(qnu_field(id));qnu_select=qnu_cursor>0;
    gui_text_input(id!=0);return 1;
}
fn qn_ui_reset() {
    qnu_copied=0;qnu_select=0;qnu_cursor=0;qnu_focus=0;
    qnu_join=0;qnu_coop=0;qnu_side=0;qnu_level=1;
    if qnu_fields {store8(qnu_field(4),0);store8(qnu_field(5),0);}
    gui_text_input(0);return 1;
}
fn qnu_number(id) {
    let s=qnu_field(id);let n=0;
    while load8(s) {n=n*10+load8(s)-48;s=s+1;}return n;
}
fn qnu_length(id) {
    if id==1 {return 14;}if id==2 {return 15;}if id==3 {return 5;}return 6;
}
fn qnu_allowed(id,c) {
    if id==1 {return c>=32 && c<=126;}
    return c>=48 && c<=57 || id==2 && c==46;
}
fn qnu_insert(text) {
    let s=qnu_field(qnu_focus);let n=h_len(s);
    while load8(text) {
        let c=load8(text);text=text+1;
        if qnu_allowed(qnu_focus,c) {
            if qnu_select {n=0;store8(s,0);qnu_cursor=0;qnu_select=0;}
            if n==qnu_length(qnu_focus) {return 1;}
            let i=n;
            while i>=qnu_cursor {store8(s+i+1,load8(s+i));i=i-1;}
            store8(s+qnu_cursor,c);qnu_cursor=qnu_cursor+1;n=n+1;qn_error=0;
        }
    }
    return 1;
}
fn qnu_erase(back) {
    let s=qnu_field(qnu_focus);
    if qnu_select {store8(s,0);qnu_cursor=0;qnu_select=0;qn_error=0;return 1;}
    if back && qnu_cursor==0 {return 1;}
    qnu_cursor=qnu_cursor-back;
    let i=qnu_cursor;
    while load8(s+i) {store8(s+i,load8(s+i+1));i=i+1;}
    qn_error=0;return 1;
}
// A copied invitation is plain "IPv4:port code". Also accept a bare IP,
// an IP with port, or a single field pasted into the active editor.
fn qnu_apply(text) {
    let p=text;
    while load8(p)==32 {p=p+1;}
    if qnu_join && (qnu_focus==2 || !qnu_focus) {
        let id=2;let valid=1;let tmp=qnu_field(6);let done=0;
        while valid && !done {
            let i=0;
            while i<qnu_length(id) && qnu_allowed(id,load8(p)) {
                store8(tmp+i,load8(p));i=i+1;p=p+1;
            }
            store8(tmp+i,0);
            if !i || qnu_allowed(id,load8(p)) {valid=0;}
            else if id==2 && load8(p)==58 || id==3 && load8(p)==32 {
                p=p+1;tmp=tmp+16;id=id+1;
            }else {
                if load8(p)>32 {valid=0;}done=1;
            }
        }
        if valid {
            h_copy(qnu_field(2),qnu_field(6),16);
            if id>=3 {h_copy(qnu_field(3),qnu_field(7),16);}
            if id==4 {h_copy(qnu_field(5),qnu_field(8),16);}
            qnu_edit(5);qn_error=0;
        }else {qn_error="Tarkista leikepöydän osoite ja portti.";}
    }else if qnu_focus {qnu_insert(p);}
    return 1;
}
fn qnu_paste() {
    let text=gui_clipboard_read();
    if text {qnu_apply(text);gui_clipboard_release(text);}
    return 1;
}
fn qnu_invite() {
    let host=qn_address();if !host {return 0;}
    let buf=qnu_field(6);let n=h_len(host);
    if n>15 {return 0;}
    h_copy(buf,host,n);store8(buf+n,58);n=n+1;
    let port=q_numstr(qnet_port);h_copy(buf+n,port,h_len(port));n=n+h_len(port);
    store8(buf+n,32);h_copy(buf+n+1,q_numstr(qn_code),7);
    return buf;
}
fn qnu_copy_invite() {
    let buf=qnu_invite();
    if buf && gui_clipboard_copy(buf) {qnu_copied=gui_ticks()+2200;}
    return 1;
}
fn qnu_submit() {
    let port=qnu_number(3);let code=qnu_number(4+qnu_join);
    if !port || port>65535 {qn_error="Valitse portti väliltä 1–65535.";return qnu_edit(3);}
    if code<100000 && (qnu_join || load8(qnu_field(4))) {
        qn_error="Anna kuusinumeroinen koodi väliltä 100000–999999.";return qnu_edit(4+qnu_join);
    }
    qnu_edit(0);
    if qnu_join {qn_join(qnu_field(2),port,code,qnu_field(1));}
    else if qnu_coop {qn_coop_create(port,code,qnu_field(1),qnu_side,qnu_level);}
    else {qn_create(port,code,qnu_field(1));}
    return 1;
}
fn qnu_switch(join) {
    qnu_join=join;qn_error=0;
    if join {return qnu_edit(2);}return qnu_edit(0);
}
fn qnu_setup_key(ev,key) {
    let mod=gui_event_modifiers(ev);
    if key==40 || key==88 {if !gui_event_repeat(ev) {qnu_submit();}return 1;}
    if key==43 {
        let back=(mod&3)!=0;let step=1-2*back;
        let id=qnu_focus+step;
        if id==2 && !qnu_join || id==4 && qnu_join {id=id+step;}
        if id<1 {id=4+qnu_join;}else if id>4+qnu_join {id=1;}
        return qnu_edit(id);
    }
    if key==25 && mod&192 {return qnu_paste();}
    if (key==79 || key==80) && mod&192 {return qnu_switch(key==79);}
    if !qnu_focus {
        if !qnu_join && key==14 && !gui_event_repeat(ev) {return q_next_field(qn_game);}
        if !qnu_join && key==6 && !(mod&192) && !gui_event_repeat(ev) {qnu_coop=!qnu_coop;return 1;}
        if !qnu_join && qnu_coop {
            if key==23 && !gui_event_repeat(ev) {qnu_side=1-qnu_side;return 1;}
            if key==82 || key==81 {qnu_level=(qnu_level+1+(key==81))%3;return 1;}
        }
        if key==80 || key==79 {return qnu_switch(key==79);}return 0;
    }
    if key==41 || key==60 || key==68 {return 0;}
    let n=h_len(qnu_field(qnu_focus));
    if key==4 && mod&192 {qnu_select=1;qnu_cursor=n;}
    if key==42 || key==76 {return qnu_erase(key==42);}
    if key==80 || key==79 || key==74 || key==77 {
        if key==74 || key==80 && qnu_select {qnu_cursor=0;}
        else if key==77 || key==79 && qnu_select {qnu_cursor=n;}
        else {qnu_cursor=render__limit(qnu_cursor+1-2*(key==80),0,n);}
        qnu_select=0;
    }
    return 1;
}
fn qn_ui_event(ev) {
    let kind=gui_event_kind(ev);let key=gui_event_code(ev);
    let press=kind==GUI_KEY_DOWN && !gui_event_repeat(ev);
    let click=kind==GUI_MOUSE_DOWN && gui_event_button(ev)==1;
    if !qn_phase {
        let secondary=click && q_hot(70,520,536,48);
        if q_mode==2 || q_mode==3 {
            if press && key==42 || secondary {qn_leave();return 1;}
        }else if !q_mode {
            if press && key==17 || secondary {qn_setup();return 1;}
            if press && key==14 {return q_next_field(q_solo_mode);}
            if press && key==79 {q_solo_mode=(q_solo_mode+2)%5-1;return 1;}
            if press && key==80 {q_solo_mode=(q_solo_mode+5)%5-1;return 1;}
            if press && key==82 {q_difficulty=(q_difficulty+1)%3;return 1;}
            if press && key==81 {q_difficulty=(q_difficulty+2)%3;return 1;}
            if press && key==23 && q_solo_objective() {q_solo_team=1-q_solo_team;return 1;}
            if click && q_solo_settings(0) {return 1;}
        }
        if click && q_hot(204,377,196,54) {q_select(0);return 1;}
        if click && q_hot(410,377,196,54) {q_select(1);return 1;}
        if click && q_hot(70,448,536,60) {q_start();return 1;}
        return 0;
    }
    if qn_phase==4 && q_mode==1 {return 0;}
    let enter=press && (key==40 || key==88);
    if click && q_hot(70,622,468,48) || qn_offline && press && key==42 {qn_leave();return 1;}
    let submit=click && q_hot(70,548,468,60);
    if qn_phase==1 {
        if kind==GUI_TEXT && qnu_focus {return qnu_insert(gui_event_text(ev));}
        if kind==GUI_KEY_DOWN {return qnu_setup_key(ev,key);}
        if submit {return qnu_submit();}
        if click {
            if q_hot(70,184,228,50) {return qnu_switch(0);}
            if q_hot(310,184,228,50) {return qnu_switch(1);}
            if !qnu_join && qnu_opponents(0) {qn_error=0;return qnu_edit(0);}
            if !qnu_join && q_hot(392,277,146,48) {return qnu_edit(3);}
            if q_hot(70,277,468,48) {return qnu_edit(1);}
            if qnu_join && q_hot(70,360,310,48) {return qnu_edit(2);}
            if !qnu_join && q_hot(70,360,468,48) {
                qn_game=(q_mx>=156)+(q_mx>=272)+(q_mx>=430);qn_error=0;return qnu_edit(0);
            }
            if q_hot(392,360,146,48) {return qnu_edit(3);}
            if q_hot(70,443,468,48) {return qnu_edit(4+qnu_join);}
            return qnu_edit(0);
        }
    }
    if qn_phase==3 && qn_host && (click && q_hot(70,437,468,46) ||
       press && key==6 && (gui_event_modifiers(ev)&192)) {return qnu_copy_invite();}
    if qn_phase==3 || qn_phase==5 {
        if submit || enter {if qn_host && (qn_coop || qn_count()>1) {qn_begin();}return 1;}
    }
    if qn_phase==4 && submit {q_start();return 1;}
    return click || kind==GUI_WHEEL;
}

fn qnu_button(x,y,w,h,title,hint,primary) {
    let fill=0x263645;let tint=q_paper;let label=q_teal;
    if q_hot(x,y,w,h) {fill=0x405464;}
    if primary {
        fill=q_gold;tint=q_ink;label=q_ink;
        if q_hot(x,y,w,h) {fill=0xffd271;}
    }
    q_rect_at(x,y,w,h,fill,255);
    q_text(q_label,title,x+22,y+h/2-11,tint);
    q_right(q_small,hint,x+w-21,y+h/2-9,label);return 1;
}
fn qnu_tinted_tab(x,y,w,h,title,selected,accent) {
    let tint=q_paper;let fill=0x263645;
    if q_hot(x,y,w,h) {fill=0x405464;}
    if selected {tint=accent;fill=0x2d3538;}
    q_rect_at(x,y,w,h,fill,255);
    q_center(q_label,title,x+w/2,y+h/2-11,tint);
    if selected {q_rect_at(x,y+h-3,w,3,accent,255);}return 1;
}
fn qnu_tab(x,y,w,h,title,selected) {
    return qnu_tinted_tab(x,y,w,h,title,selected,q_gold);
}
fn qnu_input(id,x,y,w,label,hint) {
    let field=qnu_field(id);let tint=0xc0cfd7;let fill=0x192a38;
    if id && q_hot(x,y,w,48) {fill=0x334a5a;}
    if id && qnu_focus==id {tint=q_teal;fill=0x233d4a;}
    q_text(q_small,label,x,y-23,tint);q_rect_at(x,y,w,48,fill,255);
    let s=field;let fg=q_paper;
    if !load8(s) {s=hint;fg=0xa7bcc8;}
    if id && qnu_focus==id {
        q_rect_at(x,y+46,w,2,q_teal,255);
        if qnu_select {q_rect_at(x+13,y+10,gui_text_width(q_copy,field)+8,28,0x337481,255);}
        else if gui_ticks()%1000<600 {
            let save=load8(field+qnu_cursor);store8(field+qnu_cursor,0);
            let advance=gui_text_width(q_copy,field);store8(field+qnu_cursor,save);
            q_rect_at(x+15+advance,y+12,2,24,q_teal,255);
        }
    }
    q_text(q_copy,s,x+17,y+11,fg);return 1;
}
fn qnu_step_button(x,y,plus,enabled) {
    let fill=0x20303c;let ink=0x657785;
    if enabled {
        fill=0x304453;ink=q_paper;
        if q_hot(x,y,43,43) {fill=0x405969;ink=q_gold;}
    }
    q_rect_at(x,y,43,43,fill,255);q_rect_at(x+13,y+20,17,3,ink,255);
    if plus {q_rect_at(x+20,y+13,3,17,ink,255);}
    return 1;
}
// Counts belong to the player's side or the opposition. The visible
// counters stay in red / blue order when the player changes sides.
fn qnu_bot_counter(draw,x,y,w,team,side) {
    let own=team==side;let count=q_enemy_bots;if own {count=q_ally_bots;}
    let low=1-own;let high=3-own;
    if draw {
        q_rect_at(x,y,w,43,0x182734,255);
        qnu_step_button(x,y,0,count>low);qnu_step_button(x+w-43,y,1,count<high);
        let label="PUNAISET";if team {label="SINISET";}
        q_text(q_small,label,x+w/2-56,y+13,qnu_color(team));
        q_center(q_value,q_numstr(count),x+w/2+44,y+4,q_paper);
        return 0;
    }
    if q_hot(x,y,43,43) {count=count-1;}
    else if q_hot(x+w-43,y,43,43) {count=count+1;}
    else {return 0;}
    count=render__limit(count,low,high);
    if own {q_ally_bots=count;}else {q_enemy_bots=count;}
    return 1;
}
fn qnu_squad(draw,host) {
    let x=726;let y=100;let w=460;let side=q_solo_team;
    if host {x=626;y=360;w=560;side=qnu_side;}
    else if draw {
        q_rect_at(702,38,508,246,q_ink,239);q_rect_at(702,38,70,4,q_gold,255);
        q_text(q_small,"OMALLA PUOLELLA 0–2 BOTTIA, VASTASSA 1–3",x,246,0xc0cfd7);
    }
    if draw {
        q_text(q_small,"OMA JOUKKUE",x,y-23,0xc0cfd7);q_right(q_small,"T   VAIHDA",x+w,y-23,q_teal);
        q_text(q_small,"BOTTIEN MÄÄRÄ",x,y+60,0xc0cfd7);
    }
    let team=0;
    while team<2 {
        let width=(w-12)/2;let left=x+team*(width+12);
        if draw {qnu_tinted_tab(left,y,width,43,qnu_name(team),side==team,qnu_color(team));}
        else if q_hot(left,y,width,43) {
            if host {qnu_side=team;}else {q_solo_team=team;}
            return 1;
        }
        if qnu_bot_counter(draw,left,y+83,width,team,side) {return 1;}
        team=team+1;
    }
    return 0;
}
fn qnu_opponents(draw) {
    if draw {
        let h=484;if qnu_coop {h=546;}
        q_rect_at(602,124,608,h,q_ink,239);q_rect_at(602,124,70,4,q_gold,255);
        q_text(q_value,"VASTUSTAJAT",626,137,q_paper);q_right(q_small,"C   VAIHDA",1186,147,q_teal);
        qnu_tab(626,184,216,50,"PELAAJAT",!qnu_coop);
        qnu_tab(854,184,332,50,"YHDESSÄ BOTTEJA VASTAAN",qnu_coop);
        q_text(q_small,"KENTTÄ",626,254,0xc0cfd7);q_right(q_small,"K   VAIHDA",1186,254,q_teal);
    }else {
        if q_hot(626,184,216,50) {qnu_coop=0;return 1;}
        if q_hot(854,184,332,50) {qnu_coop=1;return 1;}
    }
    if q_field_tabs(draw,qn_game,626,277,560) {return 1;}
    if !qnu_coop {
        if draw {
            let slots="2–6 PELAAJAA";let desc="Joukkueet jaetaan liittymisjärjestyksessä.";
            if !qn_game {desc="Kaikki pelaavat toisiaan vastaan.";}
            if qn_game==3 {slots="2 PELAAJAA";desc="Haasta kaveri kaksintaisteluun.";}
            q_text(q_small,slots,626,346,q_gold);
            q_text(q_copy,desc,626,377,q_paper);
            q_rect_at(626,438,560,1,0x537083,155);
            q_text(q_small,"KUTSU KAVERIT",626,468,q_teal);
            q_text(q_copy,"Avaa aula ja kopioi kutsu. Lähetä se kavereillesi.",626,497,q_paper);
            q_text(q_copy,"Voit aloittaa, kun toinen pelaaja on liittynyt.",626,529,0xc0cfd7);
        }
        return 0;
    }
    if qnu_squad(draw,1) {return 1;}
    if draw {
        q_text(q_small,"BOTTIEN VAIKEUSTASO",626,503,0xc0cfd7);q_right(q_small,"NUOLET",1186,503,q_teal);
        q_text(q_small,"1–3 PELAAJAA SAMASSA JOUKKUEESSA",626,592,q_gold);
        q_text(q_copy,"Jos joukkue on täynnä, kaveri korvaa yhden botin.",626,618,q_paper);
    }
    let i=0;
    while i<3 {
        let x=626+190*i;
        if draw {qnu_tab(x,525,180,46,q_level_name(i),qnu_level==i);}
        else if q_hot(x,525,180,46) {qnu_level=i;return 1;}
        i=i+1;
    }
    return 0;
}
fn qnu_form() {
    qnu_tab(70,184,228,50,"LUO PELI",!qnu_join);qnu_tab(310,184,228,50,"LIITY PELIIN",qnu_join);
    qnu_input(1,70,277,310+158*qnu_join,"NIMIMERKKI","Valinnainen, 1–14 merkkiä");
    let button="AVAA AULA";let hint="Jaa osoite ja koodi kavereille aulasta.";
    if qnu_join {
        qnu_input(2,70,360,310,"ISÄNNÄN IPv4-OSOITE","Esim. 192.168.1.25");
        qnu_input(5,70,443,468,"LIITTYMISKOODI","6 numeroa");
        button="LIITY PELIIN";hint="Ctrl+V   Liitä kutsu osoitekenttään.";
    }else {
        q_text(q_small,"PELIMUOTO",70,337,0xc0cfd7);
        qnu_tab(70,360,80,48,"DM",qn_game==0);
        qnu_tab(162,360,104,48,"POMMI",qn_game==1);
        qnu_tab(278,360,146,48,"PANTTIVANGIT",qn_game==2);
        let aim="AIM 1v1";if qnu_coop {aim="AIM";}
        qnu_tab(436,360,102,48,aim,qn_game==3);
        qnu_input(4,70,443,468,"LIITTYMISKOODI","6 numeroa tai jätä tyhjäksi arpomista varten");
        qnu_opponents(1);
    }
    qnu_input(3,392,277+83*qnu_join,146,"PORTTI","27019");
    if qn_error {q_text(q_label,qn_error,70,505,0xff9989);}
    else {q_text(q_copy,hint,70,502,0xc0cfd7);}
    qnu_button(70,548,468,60,button,"ENTER  >",1);
    return qnu_button(70,622,468,48,"TAKAISIN","ESC",0);
}
// Group friends before the opposing bots in the waiting room. Once play
// begins, use the same score ordering for every type of match.
fn qnu_ahead(i,best) {
    if best<0 {return 1;}
    if qn_coop && qn_phase==3 {
        if qn_team(i)!=qn_team(best) {return qn_team(i)==qn_side;}
        return !qn_bot(i) && qn_bot(best);
    }
    return qn_score(i)>qn_score(best) ||
           qn_score(i)==qn_score(best) && qn_deaths(i)<qn_deaths(best);
}
fn qnu_next(skip) {
    let i=0;let best= -1;
    while i<6 {
        if !(skip&(1<<i)) && qn_present(i) {
            if qnu_ahead(i,best) {best=i;}
        }
        i=i+1;
    }
    return best;
}
fn qnu_color(team) {if team {return 0x7dbfff;}return 0xff8071;}
fn qnu_name(team) {if team {return "SININEN";}return "PUNAINEN";}
fn qnu_cooperative() {
    if qn_phase==1 {return qnu_coop && !qnu_join;}
    return qn_coop;
}
fn qnu_rules() {
    if qnu_join && qn_phase<=2 {return "LIITY ISÄNNÄN OSOITTEELLA JA KOODILLA";}
    if qnu_cooperative() && !qn_game {return "TIIMI-DM   /   5 MIN   /   10 PUDOTUSTA";}
    if qnu_cooperative() && qn_game==3 {return "AIM   /   1:40   /   3 ERÄVOITTOA";}
    if qn_game==1 {return "POMMI   /   1:40   /   3 ERÄVOITTOA";}
    if qn_game==2 {return "PANTTIVANGIT   /   1:40   /   3 ERÄVOITTOA";}
    if qn_game==3 {return "AIM 1v1   /   1:40   /   3 ERÄVOITTOA";}
    return "KAIKKI KAIKKIA VASTAAN   /   5 MIN   /   10 PUDOTUSTA";
}
fn qnu_task(game,team) {
    if game==1 {
        if team {return "Estä pommin asennus tai pura pommi.";}
        return "Asenna pommi kohteeseen A tai B.";
    }
    if game==2 {
        if team {return "Saata panttivangit turvaan.";}
        return "Estä panttivankien pelastus.";
    }
    return "Pudota vastustajasi.";
}
fn qnu_mission(team) {
    if !qn_game && qn_coop {return "Kerätkää joukkueena 10 pudotusta.";}
    if qn_game==3 && qn_coop {return "Pudottakaa vastustajan koko joukkue.";}
    return qnu_task(qn_game,team);
}
fn qnu_player(i) {
    let name=qn_name(i);
    if !qn_bot(i) {return name;}
    // The scoreboard already shows a translated role beside the nickname.
    let n=h_len(name)-6;
    if n<=0 || n>14 || !h_equal(name+n," [BOT]") {return name;}
    let text=qnu_field(9);h_copy(text,name,n);store8(text+n,0);return text;
}
fn qnu_board(x,y) {
    let lobby=qn_phase==3;
    let rows=qn_capacity();let limit="/ 6";let count=qn_count();
    if rows==2 {limit="/ 2";}
    if qn_coop {count=qn_humans();limit="/ 3";}
    if !lobby || qn_coop {rows=qn_count();}
    q_rect_at(x,y,608,76+58*rows,q_ink,239);q_rect_at(x,y,70,4,q_gold,255);
    q_text(q_value,"PELAAJAT",x+22,y+17,q_paper);
    let number=x+38+gui_text_width(q_value,"PELAAJAT");
    q_text(q_value,q_numstr(count),number,y+17,q_teal);
    q_text(q_value,limit,number+24,y+17,0x91a6b0);
    if lobby && qn_coop {
        q_text(q_small,"BOTIT",x+276,y+26,0xc0cfd7);
        q_center(q_value,q_numstr(qn_bot_count(0)),x+352,y+17,qnu_color(0));
        q_center(q_small,"/",x+377,y+26,0x91a6b0);
        q_center(q_value,q_numstr(qn_bot_count(1)),x+402,y+17,qnu_color(1));
        q_right(q_small,q_level_name(qn_level),x+572,y+26,q_gold);
    }
    if !lobby {
        q_center(q_small,"PUDOTUKSET",x+427,y+26,q_gold);
        q_center(q_small,"KUOLEMAT",x+545,y+26,0xc0cfd7);
    }
    let row=0;let seen=0;
    while row<rows {
        let i=qnu_next(seen);let line=y+68+row*58;
        let bg=0x1b2c39;if i==qn_me {bg=0x23434d;}
        q_rect_at(x+12,line,584,52,bg,230);
        if i>=0 {
            seen=seen|(1<<i);
            let tint=qn_color(i);if qn_teams() {tint=qnu_color(qn_team(i));}
            q_rect_at(x+12,line,5,52,tint,255);
            q_center(q_small,q_numstr(row+1),x+39,line+17,0xc0cfd7);
            q_text(q_copy,qnu_player(i),x+65,line+13,q_paper);
            if i==qn_me {q_text(q_small,"SINÄ",x+334,line+17,q_teal);}
            else if qn_bot(i) {q_text(q_small,"BOTTI",x+334,line+17,0xb3c4ce);}
            else if lobby && qn_coop && !i {q_text(q_small,"ISÄNTÄ",x+334,line+17,q_gold);}
            if lobby {
                let role="MUKANA";if i==0 {role="ISÄNTÄ";}
                if qn_teams() {role=qnu_name(qn_team(i));}
                q_right(q_small,role,x+572,line+17,tint);
            }else {
                q_center(q_value,q_numstr(qn_score(i)),x+427,line+8,q_gold);
                q_center(q_value,q_numstr(qn_deaths(i)),x+545,line+8,0xc0cfd7);
            }
        }else {q_text(q_small,"VAPAA PAIKKA",x+65,line+17,0x8398a4);}
        row=row+1;
    }
    return 1;
}
fn qnu_waiting(text) {
    q_rect_at(70,548,468,60,q_ink,220);
    q_rect_at(70,548,4,60,q_teal,255);
    q_text(q_copy,text,92,565,q_teal);return 1;
}
fn qnu_room() {
    let host=qn_address();let hint="Yhdistetty isäntään";
    if qn_host {hint="Jaa kutsu lähiverkon pelaajille.";}
    if qn_coop {
        hint="Pelaatte yhdessä botteja vastaan.";
        if qn_host && qn_humans()<3 {
            hint="Kutsu kavereita joukkueeseesi.";
            if qn_members(qn_side,0)==3 {hint="Kaveri voi liittyä joukkueesi botin tilalle.";}
        }
    }
    if !host {host="Ei tiedossa";hint="Tarkista lähiverkon osoite verkkoasetuksista.";}
    q_text(q_copy,hint,70,202,q_paper);
    q_text(q_small,"IPv4-OSOITE",70,263,0xc0cfd7);
    q_text(q_small,"PORTTI",392,263,0xc0cfd7);
    q_text(q_value,host,70,287,q_paper);q_text(q_value,q_numstr(qnet_port),392,287,q_paper);
    q_text(q_small,"LIITTYMISKOODI",70,343,0xc0cfd7);
    q_text(q_big,q_numstr(qn_code),70,364,q_gold);
    if qn_host && qn_address() {
        let title="KOPIOI KUTSU";if gui_ticks()<qnu_copied {title="KUTSU KOPIOITU";}
        qnu_button(70,437,468,46,title,"CTRL+C",0);
    }
    return 1;
}
fn qnu_screen() {
    q_shade();q_rect_at(0,0,1280,720,0x06121b,45);
    let map="LAITURI 09   /   PELAAJAT";
    if qnu_cooperative() {map="LAITURI 09   /   YHDESSÄ BOTTEJA VASTAAN";}
    if qnu_join && qn_phase<=2 {map="LAITURI 09   /   LÄHIVERKKO";}
    if qn_offline {map="LAITURI 09   /   YKSINPELI";}
    q_stripes(68,45,20,q_gold);q_text(q_small,map,137,47,q_paper);
    if qn_phase>=3 {
        let next=137+gui_text_width(q_small,map);
        q_text(q_small,"/",next+26,47,q_paper);
        q_text(q_small,q_field_name(qn_field),next+62,47,q_teal);
    }
    let heading="MONINPELI";
    if qn_phase==2 {heading="YHDISTETÄÄN";}
    if qn_phase==3 {heading="PELIAULA";}
    if qn_phase==4 {heading="PELIVALIKKO";if qn_offline {heading="TAUKO";}}
    if qn_phase==5 {heading="LOPPUTULOS";}
    q_text(q_big,heading,68,77,q_paper);
    q_text(q_small,qnu_rules(),70,142,q_gold);
    if qn_phase==1 {return qnu_form();}
    if qn_phase==2 {
        q_text(q_value,qnu_field(2),70,228,q_paper);
        qnu_waiting("Odotetaan vastausta isännältä…");
        return qnu_button(70,622,468,48,"PERUUTA","ESC",0);
    }
    qnu_board(602,184);
    if qn_phase==4 {
        let status="Ottelu jatkuu valikon ollessa auki.";
        if qn_offline {status="Peli on pysäytetty. Jatka painamalla Enter.";}
        q_text(q_copy,status,70,223,q_paper);
        let clock="AIKAA JÄLJELLÄ";if qn_game==1 && qn_planted {clock="POMMIN AJASTIN";}
        q_text(q_small,clock,70,285,0xc0cfd7);
        q_text(q_big,q_clockstr(),70,306,q_gold);
        if qn_teams() {
            q_text(q_small,qnu_name(qn_team(qn_me)),70,408,qnu_color(qn_team(qn_me)));
            q_text(q_copy,qnu_mission(qn_team(qn_me)),70,433,q_paper);
        }
        qnu_button(70,548,468,60,"JATKA PELIÄ","ENTER  >",1);
    }else {
        let button="ALOITA OTTELU";
        if qn_phase==3 {qnu_room();}
        else {
            button="UUSI OTTELU";
            if qn_winner<0 {q_text(q_big,"TASAPELI",70,260,q_gold);}
            else if qn_teams() {
                q_text(q_small,"VOITTAJAJOUKKUE",70,235,0xc0cfd7);
                q_text(q_big,qnu_name(qn_winner),70,264,qnu_color(qn_winner));
                q_center(q_big,q_numstr(qn_red),94,343,qnu_color(0));q_center(q_big,"–",154,343,q_paper);
                q_center(q_big,q_numstr(qn_blue),214,343,qnu_color(1));
                if qn_winner==qn_team(qn_me) {q_text(q_copy,"Joukkueesi voitti ottelun!",70,425,q_teal);}
            }else {
                q_text(q_small,"OTTELUN VOITTAJA",70,235,0xc0cfd7);
                let font=q_big;if gui_text_width(font,qn_name(qn_winner))>468 {font=q_value;}
                q_text(font,qn_name(qn_winner),70,264,q_gold);
                if qn_winner==qn_me {q_text(q_copy,"Voitit ottelun!",70,343,q_teal);}
            }
        }
        if qn_error {q_text(q_label,qn_error,70,505,0xff9989);}
        else if qn_teams() && qn_phase==3 {q_text(q_copy,qnu_mission(qn_team(qn_me)),70,502,q_paper);}
        if qn_offline {qnu_button(70,548,468,60,button,"ENTER  >",1);}
        else if !qn_host {qnu_waiting("Odotetaan, että isäntä aloittaa ottelun.");}
        else if !qn_coop && qn_count()<2 {qnu_waiting("Odotetaan toista pelaajaa…");}
        else {qnu_button(70,548,468,60,button,"ENTER  >",1);}
    }
    let leave="POISTU PELISTÄ";if qn_host {leave="SULJE PELI KAIKILTA";}
    let exit="ESC";if qn_phase==4 {exit="";}
    if qn_offline {leave="PÄÄVALIKKO";exit="BACKSPACE";}
    return qnu_button(70,622,468,48,leave,exit,0);
}
fn qnu_targets(ox,oy) {
    let i=0;
    while i<3 {
        if (qn_game==1 && i || qn_game==2 && !i) {
            let x=ox+(qn_site_x(i)+16000)/250;let y=oy+(qn_site_z(i)+21000)/250;
            let mark="+";let tint=q_teal;
            if i {tint=q_gold;mark="A";if i==2 {mark="B";}if qn_planted && qn_bomb_site==i {tint=q_red;}}
            q_rect_at(x-9,y-9,18,18,tint,255);q_center(q_small,mark,x,y-9,q_ink);
        }
        if qn_game==2 && i<2 && !qn_saved(i) {
            let x=ox+(qn_hx(i)+16000)/250;let y=oy+(qn_hz(i)+21000)/250;
            q_rect_at(x-4,y-4,9,9,q_ink,255);q_rect_at(x-3,y-3,7,7,q_gold,255);
        }
        i=i+1;
    }
    return 1;
}
fn qnu_team_hud() {
    let team=qn_team(qn_me);let timer=q_paper;
    if qn_game && q_time>=90000 || !qn_game && q_time>=270000 || qn_game==1 && qn_planted {timer=q_red;}
    q_rect_at(425,23,430,54,q_ink,212);q_rect_at(425,23,96,3,qnu_color(0),255);
    q_rect_at(759,23,96,3,qnu_color(1),255);
    q_text(q_small,qnu_name(0),443,41,qnu_color(0));
    q_center(q_value,q_numstr(qn_red),551,33,qnu_color(0));
    q_center(q_value,q_clockstr(),640,33,timer);
    q_center(q_value,q_numstr(qn_blue),729,33,qnu_color(1));
    q_right(q_small,qnu_name(1),837,41,qnu_color(1));
    let x=425+334*team;q_rect_at(x,74,96,3,qnu_color(team),255);
    let label=qnu_mission(team);let tint=q_paper;
    if qn_game==1 && qn_planted {
        label="POMMI ASENNETTU   /   A";if qn_bomb_site==2 {label="POMMI ASENNETTU   /   B";}
        tint=q_gold;
    }
    if qn_game==2 {
        q_rect_at(25,221,152,36,q_ink,220);
        q_text(q_small,"TURVASSA",36,230,q_paper);
        q_text(q_small,q_numstr(qn_rescued),130,230,q_gold);q_text(q_small,"/2",143,230,q_paper);
    }
    if qn_game!=3 {
        let w=gui_text_width(q_label,label)+32;
        q_rect_at(640-w/2,83,w,36,q_ink,205);q_center(q_label,label,640,90,tint);
    }
    return 1;
}
fn qnu_watch() {
    let tint=qnu_color(qn_team(q_watch));
    q_rect_at(390,538,500,104,q_ink,226);q_rect_at(390,538,4,104,tint,255);
    q_text(q_small,"SEURAAT",414,554,tint);
    q_text(q_value,qn_name(q_watch),414,580,q_paper);
    q_right(q_small,"HIIRI 1   VAIHDA",866,554,q_teal);
    q_right(q_small,"HP",810,593,q_paper);
    q_right(q_value,q_numstr(load64(qn_slot(q_watch)+80)),866,583,tint);
    return 1;
}
fn qnu_live() {
    if qn_teams() {qnu_team_hud();}
    else {
        let leader=qnu_next(0);let timer=q_paper;if q_time>=270000 {timer=q_red;}
        q_rect_at(440,23,400,54,q_ink,212);q_rect_at(440,23,83,3,q_teal,255);
        q_rect_at(757,23,83,3,q_gold,255);q_text(q_small,"SINÄ",462,41,q_teal);
        q_center(q_value,q_numstr(qn_score(qn_me)),551,33,q_teal);
        q_center(q_value,q_clockstr(),640,33,timer);
        q_center(q_value,q_numstr(qn_score(leader)),729,33,q_gold);
        q_right(q_small,"KÄRKI",818,41,q_gold);
    }
    q_rect_at(1040,23,215,54,q_ink,212);
    q_text(q_small,"TAB   TULOSTAULU",1060,41,q_paper);
    if qn_tab {q_rect_at(0,0,1280,720,0x06121b,90);return qnu_board(336,322-29*qn_count());}
    let ms=qn_respawn(qn_me);let label="TAKAISIN PELIIN";
    if qn_between>0 {
        if !qn_game {return 1;}
        let result="ERÄTAPPIO";let tint=qnu_color(qn_roundwin);
        if qn_team(qn_me)==qn_roundwin {result="ERÄVOITTO";}
        if qn_roundwin<0 {result="TASAPELI";tint=q_gold;}
        q_rect_at(474,287,332,96,q_ink,228);
        q_center(q_big,result,640,302,tint);return 1;
    }
    if qn_countdown>0 {ms=qn_countdown;label="OTTELU ALKAA";if qn_game {label="ERÄ ALKAA";}}
    else if q_watch>=0 && qn_present(q_watch) {return qnu_watch();}
    else if qn_game && ms>0 {
        q_rect_at(450,288,380,112,q_ink,219);
        q_center(q_value,"PUDOTETTU",640,306,q_red);
        q_center(q_copy,"Palaat peliin seuraavassa erässä.",640,351,q_paper);return 1;
    }
    if ms>0 {
        q_rect_at(494,267,292,146,q_ink,222);q_rect_at(611,267,58,3,q_gold,255);
        q_center(q_small,label,640,296,q_paper);
        q_center(q_big,q_numstr((ms+999)/1000),640,325,q_gold);return 1;
    }
    if qn_game {
        let prompt=qn_prompt();
        if prompt {
            let w=en_max(240,gui_text_width(q_label,prompt)+114);
            q_rect_at(640-w/2,464,w,46,q_ink,216);
            q_text(q_small,"PIDÄ",661-w/2,477,q_gold);
            q_text(q_label,prompt,706-w/2,474,q_paper);
            q_rect_at(640-w/2,506,w*qn_progress/1000,4,q_gold,255);
        }
    }
    return 0;
}
