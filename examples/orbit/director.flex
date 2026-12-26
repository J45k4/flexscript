import "director-cli.flex";

fn main(argc,argv) {
    h_environment(argc,argv);
    let code=director_cli(argc,argv);
    if hsa_is_open {hsa_close();}
    return code;
}
