// Additional AV1 section 9 CDFs for decoder tools. As in av1_tables,
// rows omit the implicit final 32768 and count.
global AV1D_PARTITION_W128=65536;
global AV1D_CFL_SIGN=65824;
global AV1D_CFL_ALPHA=65896;
global AV1D_PALETTE_Y=66712;
global AV1D_PALETTE_UV=67216;
global AV1D_INTER_INTRA=67264;
global AV1D_OBMC=67336;
global AV1D_MOTION_MODE=67864;
global AV1D_DELTA_Q=68568;
global AV1D_PALETTE_SIZE=68608;
global AV1D_PALETTE_COLOR=69504;
global AV1D_LR_WIENER=72864;
global AV1D_LR_TYPE=72912;
global AV1D_II_MODE=72944;
global AV1D_WEDGE_II=73064;
global AV1D_WEDGE_INDEX=73232;
global AV1D_PAIR_TYPE=74456;
global AV1D_PAIR_UNI=74576;
global AV1D_PAIR_FWD=74792;
global AV1D_PAIR_BWD=75008;
global AV1D_PAIR_MODE=75152;
global AV1D_PAIR_GROUP=75728;
global AV1D_PAIR_INDEX=75872;
global AV1D_PAIR_MASK=76016;
global AV1D_INTRABC=76232;
global AV1D_SEG_ID=76256;
global AV1D_SEG_PRED=76472;
global AV1D_DELTA_LF=76544;
global AV1D_MODEL_END=76744;

// AV1 section 8.2. The normalized range uses 16 bits. Value is the
// complemented code, with 15 bits of lookahead. pos includes virtual
// zero padding, so the stop bit always has absolute position pos - 15.
fn av1d_range_init(d,p,n) {
    if n<=0 {return av1d_fail(d);}
    let raw=load8(p)<<7;
    if n>1 {raw=raw|(load8(p+1)>>1);}
    store64(d+48,32768);store64(d+56,raw^32767);store64(d+64,15);
    store64(d+72,p);store64(d+80,n*8);
    return 1;
}
fn av1d_normalize(d,range,value) {
    let k=15-word_high_bit(range);
    if k {
        let pos=load64(d+64);let limit=load64(d+80);
        if k<0 || k>15 || pos+k>limit+14 {return av1d_fail(d);}
        let p=load64(d+72)+(pos>>3);let data=0;let left=(limit>>3)-(pos>>3);
        if left>0 {data=load8(p)<<16;}
        if left>1 {data=data|(load8(p+1)<<8);}
        if left>2 {data=data|load8(p+2);}
        let next=(data>>(24-(pos&7)-k))&((1<<k)-1);
        value=(((value+1)<<k)-1)^next;
        range=range<<k;store64(d+64,pos+k);
    }
    store64(d+48,range);store64(d+56,value);return 1;
}
fn av1d_symbol(d,offset,n) {
    let cdf=av1d_cdf(d)+offset;
    let range=load64(d+48);let value=load64(d+56);
    let prev=range;let cur=range;let i=-1;
    while value<cur && i<n-1 {
        prev=cur;i=i+1;
        cur=(((range>>8)*((32768-load64(cdf+8*i))>>6))>>1)+4*(n-1-i);
    }
    if !av1d_normalize(d,prev-cur,value-cur) {return 0;}
    if !load8(d+513) {av1t_update(cdf,n,i);}
    return i;
}
// Non-adapting binary CDF used for literal bits and edge partitions.
// prob is the probability of symbol 1, scaled by 32768.
fn av1d_bool(d,prob) {
    let range=load64(d+48);let value=load64(d+56);
    let limit=(((range>>8)*(prob>>6))>>1)+4;
    if value<limit {av1d_normalize(d,limit,value);return 1;}
    av1d_normalize(d,range-limit,value-limit);return 0;
}
fn av1d_literal(d,n) {
    let v=0;
    while n {v=(v<<1)|av1d_bool(d,16384);n=n-1;}
    return v;
}
fn av1d_range_ns(d,n) {
    let bits=word_high_bit(n);let m=(2<<bits)-n;let v=av1d_literal(d,bits);
    if v<m {return v;}return 2*v-m+av1d_bool(d,16384);
}
fn av1d_range_end(d) {
    let pos=load64(d+64)-15;let end=load64(d+80)>>3;
    if av1d_error(d) || pos<0 || (pos>>3)>=end {return 0;}
    let p=load64(d+72);let i=pos>>3;let mask=128>>(pos&7);
    if (load8(p+i)&(2*mask-1))!=mask {return 0;}
    i=i+1;while i<end {if load8(p+i) {return 0;}i=i+1;}
    return 1;
}

fn av1d_extra_cdfs(p) {
    av1t_rows(p+AV1D_PARTITION_W128,8,"27899 28219 28529 32484 32539 32619 32639 6607 6990 8268 32060 32219 32338 32371 5429 6676 7122 32027 32227 32531 32582 711 966 1172 32448 32538 32617 32664");
    av1t_rows(p+AV1D_CFL_SIGN,8,"1418 2123 13340 18405 26972 28343 32294");
    let a=p+AV1D_CFL_ALPHA;
    a=av1t_rows(a,16,"7637 20719 31401 32481 32657 32688 32692 32696 32700 32704 32708 32712 32716 32720 32724");
    a=av1t_rows(a,16,"14365 23603 28135 31168 32167 32395 32487 32573 32620 32647 32668 32672 32676 32680 32684");
    a=av1t_rows(a,16,"11532 22380 28445 31360 32349 32523 32584 32649 32673 32677 32681 32685 32689 32693 32697");
    a=av1t_rows(a,16,"26990 31402 32282 32571 32692 32696 32700 32704 32708 32712 32716 32720 32724 32728 32732");
    a=av1t_rows(a,16,"17248 26058 28904 30608 31305 31877 32126 32321 32394 32464 32516 32560 32576 32593 32622");
    av1t_rows(a,16,"14738 21678 25779 27901 29024 30302 30980 31843 32144 32413 32520 32594 32622 32656 32660");
    av1t_rows(p+AV1D_PALETTE_Y,2,"31676 3419 1261 31912 2859 980 31823 3400 781 32030 3561 904 32309 7337 1462 32265 4015 1521 32450 7946 129");
    av1t_rows(p+AV1D_PALETTE_UV,2,"32461 21488");
    av1t_rows(p+AV1D_INTER_INTRA,2,"26887 27597 30237");
    av1t_rows(p+AV1D_OBMC,2,"16384 16384 16384 10437 9371 9301 17432 14423 15142 25817 22823 22083 30128 31014 31560 32638 16384 16384 23664 20901 24008 26879");
    av1t_rows(p+AV1D_MOTION_MODE,3,"10923 21845 10923 21845 10923 21845 7651 24760 4738 24765 5391 25528 19419 26810 5123 23606 11606 24308 26260 29116 20360 28062 21679 26830 29516 30701 28898 30397 30878 31335 32507 32558 10923 21845 10923 21845 28799 31390 26431 30774 28973 31594 29742 31203");
    av1t_rows(p+AV1D_DELTA_Q,4,"28160 32120 32677");
    av1d_palette_cdfs(p+AV1D_PALETTE_SIZE);
    av1t_rows(p+AV1D_LR_WIENER,2,"11570 16855");
    av1t_rows(p+AV1D_LR_TYPE,3,"9413 22581");
    av1d_blend_cdfs(p+AV1D_II_MODE);
    av1t_rows(p+AV1D_INTRABC,2,"30531");
    av1t_rows(p+AV1D_SEG_ID,8,"5622 7893 16093 18233 27809 28373 32533 14274 18230 22557 24935 29980 30851 32344 27527 28487 28723 28890 32397 32647 32679");
    av1t_rows(p+AV1D_SEG_PRED,2,"16384 16384 16384");
    let lf=0;
    while lf<5 {av1t_rows(p+AV1D_DELTA_LF+40*lf,4,"28160 32120 32677");lf=lf+1;}
    return av1d_compound_cdfs(p+AV1D_PAIR_TYPE);
}
// Each CDF row has exactly one terminal 32768 followed by its count.
// Reset counts in the candidate's own snapshot, never the active tile.
fn av1d_reset_counts(p) {
    let end=p+AV1D_MODEL_END-8;
    while p<end {
        if load64(p)==32768 {store64(p+8,0);p=p+8;}
        p=p+8;
    }
    return 1;
}
fn av1d_models(d,slot) {
    let q=load64(d+560);let primary=load8(d+526);let init=av1d_model(d,0);
    if primary!=7 {
        init=av1d_model(d,av1d_slot(d,primary+1));
    }else {
        let ctx=(q>20)+(q>60)+(q>120);
        if ctx!=load64(d+328) {
            av1t_cdfs(init,q);av1d_extra_cdfs(init);store64(d+328,ctx);
        }
    }
    store64(d+688,init);store64(d+696,av1d_model(d,slot));
    return 1;
}
