// Delayed SSH zlib compression. Use a fresh sz_new() per direction and
// key exchange. After a codec error discard the packet and the stream.
import "compress-deflate.flex";
import "compress-inflate.flex";
