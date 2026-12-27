// Pass any combination of original releases, cores and current executables.
import "cases.flex";

fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc>1,"provide Flexscript ELF image paths");
    let i=1;
    while i<argc {
        let path=load64(argv+i*8);
        ev_image(path);
        h_print(1,h_cat3("ELF validation passed for ",path,"\n"));
        i=i+1;
    }
    return 0;
}
