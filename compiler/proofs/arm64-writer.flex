// The linker resolves each static reference immediately in this model.
// The separate address proof covers every legal instruction site and bias.
import "../backends/arm64-guard.flex";
import "arm64-instructions.flex";

global arm64_model_size=0;

fn a64_static(reg,symbol) {
    let pair=a64_link_pair(output_size,reg,symbol,131072,arm64_model_size);
    store64(output_size,pair);output_size=output_size+8;return 0;
}
