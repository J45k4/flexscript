// A verified HTTPS GET with the system trust store. No implicit redirects.
import "https";

fn main(argc,argv) {
    if argc!=2 {
        let text="Usage: https-get https://host/path\n";
        syscall(1,2,text,hc_length(text),0,0,0);return 2;
    }
    let response=https_get_url(load64(argv+8));
    if !response {
        let text="HTTPS request failed\n";
        syscall(1,2,text,hc_length(text),0,0,0);return 1;
    }
    let code=https_status(response);
    let at=0;
    while at<https_size(response) {
        let n=syscall(1,1,https_data(response)+at,https_size(response)-at,0,0,0);
        if n>0 {at=at+n;}
        else if n!= -4 {https_response_free(response);return 1;}
    }
    https_response_free(response);
    return code<200 || code>=300;
}
