// Engineering estimates require declared material and stack parameters.
// Resistivity in nΩ m, cross sections in µm² and length in µm yield µΩ.
// All authored traces are counted in series. This is a conservative screen
// for a routed net, not branch current redistribution or thermal analysis.
import "fabrication.flex";
import "../studio/pcad-circuit-math.flex";

fn pc_copper_thickness(fab,layer) {
    if layer {return j_integer(layer,"copper_um");}
    return j_integer(fab,"copper_um");
}
fn pc_dc_route(board,entry,rule,issues) {
    let fab=j_get(board,"fab");let metrics=j_integer(entry,"metrics");let name=j_string(metrics,"net");
    let rho=j_integer(fab,"resistivity_nohm_m");let plating=j_integer(fab,"plating_um");
    let process_limit=j_integer(fab,"max_current_density_a_mm2");
    let density=pc_default_int(rule,"max_current_density_a_mm2",process_limit,1,1000000);
    if process_limit {density=pc_min(density,process_limit);}
    let load=er_integer(rule,"current_ma",0,1000000);let rating=er_integer(rule,"max_current_ma",0,1000000);
    let limit=er_integer(rule,"max_drop_mv",0,1000000);
    let known=j_get(rule,"current_ma") || j_get(entry,"load_ma");
    if j_integer(entry,"load_ma")>load {
        if j_get(rule,"current_ma") {pc_measure(issues,"route_load_underestimated",name,"current_ma",j_integer(entry,"load_ma"),load);}
        load=j_integer(entry,"load_ma");
    }
    if known {cg_j_int(metrics,"current_ma",load);}
    if j_get(rule,"max_current_ma") && known && load>rating {pc_measure(issues,"route_current_budget",name,"current_ma",load,rating);}
    if !known && (density || j_get(rule,"max_drop_mv") || j_get(rule,"max_current_ma")) {
        pc_advice(issues,"unknown_route_current",name,"current_ma");
    }
    if !density && !rho && !j_get(rule,"max_drop_mv") {return 1;}
    let traces=j_integer(entry,"tracks");let vias=j_integer(entry,"vias");
    let i=0;let least=0;let weakest="";let complete=1;let resistance=0;
    while i<cg_count(traces)+cg_count(vias) && !cg_error {
        let area=0;let length=0;let item=0;
        if i<cg_count(traces) {
            item=cg_at(traces,i);length=pc_trace_length(item);
            let thickness=pc_copper_thickness(fab,pc_layer_profile(board,item));
            area=j_integer(item,"width")*thickness;
        }else {
            item=cg_at(vias,i-cg_count(traces));length=j_integer(item,"span_um");
            // Cylindrical plated barrel: pi * (finished drill + plating) * plating.
            area=3141592*(j_integer(item,"drill")+plating)*plating/1000000;
        }
        if area {
            if !least || area<least {least=area;weakest=j_string(item,"id");}
            resistance=resistance+(rho*1000*length+area-1)/area;
        }else {complete=0;}
        i=i+1;
    }
    if !complete || !least {
        if density || j_get(rule,"max_drop_mv") || known {
            pc_advice(issues,"unknown_conductor_section",name,"copper_um/plating_um or routed geometry");
        }
    }
    if density && least {
        let capacity=density*least/1000;
        if complete {cg_j_int(metrics,"density_limited_ma",capacity);cg_j_text(metrics,"limiting_shape",weakest);}
        if known && load>capacity {pc_measure(issues,"current_density",weakest,"current_ma",load,capacity);}
    }
    if j_get(rule,"max_drop_mv") && !rho {pc_advice(issues,"unknown_resistivity",name,"resistivity_nohm_m");}
    if complete && least && rho {
        cg_j_int(metrics,"series_resistance_uohm",resistance);
        if known {
            // Divide before multiplying the high word to avoid integer overflow.
            let drop=(resistance/1000000)*load+(resistance%1000000*load+999999)/1000000;
            cg_j_int(metrics,"series_drop_mv",drop);
            if j_get(rule,"max_drop_mv") && drop>limit {pc_measure(issues,"voltage_drop",name,"drop_mv",drop,limit);}
        }
    }
    return !cg_error;
}

// Analog Devices MT-094, equations 3, 6, 7 and 10. Only single-ended
// microstrip and symmetric stripline over continuous reference planes.
fn pc_line_impedance(width,thickness,layer,outer) {
    let er=j_integer(layer,"dielectric_milli");let height=j_integer(layer,"plane_spacing");
    let k=60000;let factor=190;
    if outer {height=j_integer(layer,"reference_height");k=87000;factor=598;}
    if !er || !height || !thickness || (!outer && height<=thickness) {return 0;}
    let numerator=factor*height;let denominator=80*width+100*thickness;
    if numerator<=denominator {return 0;}
    if outer {er=er+1410;}
    let ratio=f64_div(f64_from_i64(numerator),f64_from_i64(denominator));
    let root=f64_sqrt(f64_div(f64_from_i64(er),f64_from_i64(1000)));
    return f64_to_i64_nearest(f64_div(f64_mul(f64_from_i64(k),psc_log(ratio)),root));
}
fn pc_delay_fs_mm(layer,outer,fallback) {
    let explicit=j_integer(layer,"delay_ps_per_mm");if explicit {return explicit*1000;}
    if fallback {return fallback*1000;}
    let er=j_integer(layer,"dielectric_milli");if !er {return 0;}
    let dielectric=er*1000;
    if outer {dielectric=475*er+670000;}
    return (cg_sqrt(dielectric)*850+127)/254;
}
fn pc_signal_route(board,entry,rule,issues) {
    let fab=j_get(board,"fab");let metrics=j_integer(entry,"metrics");let name=j_string(metrics,"net");
    let fallback=er_integer(rule,"delay_ps_per_mm",1,10000);
    let max_delay=er_integer(rule,"max_delay_ps",0,1000000000);
    let rise=er_integer(rule,"rise_time_ps",1,1000000000);let fraction=er_integer(rule,"max_flight_permille",1,10000);
    let target=pc_field(rule,"target_ohm",0,0,5000000);let tolerance=pc_field(rule,"tolerance_ohm",0,0,5000000);
    if (fraction && !rise) || (j_get(rule,"target_ohm") && !target) || (j_get(rule,"tolerance_ohm") && !target) {
        return cg_fail("Flight-time fraction needs rise_time_ps and impedance tolerance needs a positive target_ohm");
    }
    let tracks=j_integer(entry,"tracks");let i=0;let delay=0;let timed=1;let characterized=1;let lo=0;let hi=0;
    while i<cg_count(tracks) && !cg_error {
        let item=cg_at(tracks,i);let layer=pc_layer_profile(board,item);let outer=j_integer(item,"layers")&3;
        let rate=pc_delay_fs_mm(layer,outer,fallback);
        if rate {delay=delay+pc_trace_length(item)*rate;}else {timed=0;}
        if target || j_get(layer,"reference_height") || j_get(layer,"plane_spacing") {
            let width=j_integer(item,"width");let thickness=pc_copper_thickness(fab,layer);
            let z=pc_line_impedance(width,thickness,layer,outer);
            if !z {characterized=0;}
            else {
                if !lo || z<lo {lo=z;}
                hi=pc_max(hi,z);
                if target && cg_abs(z-target)>tolerance {
                    let row=pc_diagnostic(issues,"error","impedance_out_of_range",j_string(item,"id"),name);
                    cg_j_int(row,"actual_mohm",z);cg_j_int(row,"target_mohm",target);cg_j_int(row,"tolerance_mohm",tolerance);
                }
            }
        }
        i=i+1;
    }
    if !cg_count(tracks) {timed=0;characterized=0;}
    if j_integer(metrics,"via_count") {
        if !fallback {timed=0;}else {delay=delay+j_integer(metrics,"via_um")*fallback*1000;}
    }
    if target && !characterized {pc_advice(issues,"unknown_impedance",name,"stack geometry, dielectric and copper thickness required");}
    if characterized && lo {
        cg_j_int(metrics,"min_impedance_mohm",lo);cg_j_int(metrics,"max_impedance_mohm",hi);
    }
    if timed {
        let ps=(delay+999999)/1000000;
        cg_j_int(metrics,"delay_ps",ps);
        if j_get(rule,"max_delay_ps") && ps>max_delay {pc_measure(issues,"propagation_delay",name,"delay_ps",ps,max_delay);}
        if rise {
            let ratio=(ps*1000+rise-1)/rise;cg_j_int(metrics,"flight_permille",ratio);
            if fraction && ratio>fraction {pc_measure(issues,"flight_time_ratio",name,"flight_permille",ratio,fraction);}
        }
    }else if rise || j_get(rule,"max_delay_ps") || fallback {
        pc_advice(issues,"unknown_delay",name,"declare delay_ps_per_mm for unmodelled layers and via spans");
    }
    return !cg_error;
}
