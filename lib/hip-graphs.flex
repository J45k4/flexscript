// Capture a repeated sequence of Flexscript kernels on one caller-owned stream.
import "hip.flex";

// Each 48-byte descriptor is module, input, output, count, config, launch words.
// Kernel arguments are captured by value. Device buffers and modules must live
// through execution. Returns an executable graph or zero with hip_status set.
fn hip_graph_capture_repeat(stream,stages,stage_count,repeats) {
    if !stream || stage_count<1 || repeats<1 || stage_count>4096/repeats {
        hip_status=1;
        return 0;
    }
    let i=0;
    while i<stage_count {
        let stage=stages+i*48;
        let count=load64(stage+24);
        if !load64(stage) || count<1 || count>2147483647 || !load64(stage+32) || !load64(stage+40) {
            hip_status=1;
            return 0;
        }
        i=i+1;
    }
    let status=hip_capture_begin(stream);
    if status { return 0; }
    let iteration=0;
    while iteration<repeats && !status {
        i=0;
        while i<stage_count && !status {
            let stage=stages+i*48;
            let config=load64(stage+32);
            let previous_function=load64(config);
            let previous_stream=load64(config+64);
            let previous_arguments=load64(config+72);
            store64(config+64,stream);
            status=hip_launch_words(load64(stage),load64(stage+8),load64(stage+16),load64(stage+24),config,load64(stage+40));
            store64(config,previous_function);
            store64(config+64,previous_stream);
            store64(config+72,previous_arguments);
            i=i+1;
        }
        iteration=iteration+1;
    }
    let graph=hip_capture_end(stream);
    if status {
        if graph { hip_graph_close(graph); }
        hip_status=status;
        return 0;
    }
    if !graph { return 0; }
    let executable=hip_graph_instance(graph);
    status=hip_status;
    hip_graph_close(graph);
    hip_status=status;
    return executable;
}
