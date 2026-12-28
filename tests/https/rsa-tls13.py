"""Force each TLS 1.3 RSA-PSS scheme in an offline OpenSSL MemoryBIO peer."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time


def peer(bits, binaries):
    import ssl

    from peers import V13, certificate, client, key, ser
    from v12 import opaque, send_receive

    # This interpreter started with a private OPENSSL_CONF. Confirm
    # which scheme the server actually wrote into CertificateVerify.
    def observe(conn, direction, version, content_type, message_type, data):
        if direction == "write" and content_type == 22 and message_type == 15:
            schemes.append(int.from_bytes(data[4:6], "big"))

    ca, signing = key("rsa"), key("rsa")
    root = certificate("RSA peer CA", ca.public_key(), None, ca, depth=0)
    leaf = certificate("localhost", signing.public_key(), root, ca)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.minimum_version = ctx.maximum_version = V13
    ctx.set_ecdh_curve("X25519")
    ctx.num_tickets = 0
    with tempfile.TemporaryDirectory(dir=Path(binaries[0]).parent) as tmp:
        cert, private = Path(tmp) / "cert.pem", Path(tmp) / "key.pem"
        cert.write_bytes(leaf.public_bytes(ser.Encoding.PEM))
        private.write_bytes(signing.private_bytes(ser.Encoding.PEM, ser.PrivateFormat.PKCS8,
                                                  ser.NoEncryption()))
        ctx.load_cert_chain(cert, private)
    ctx._msg_callback = observe
    initial = int(time.time()).to_bytes(8, "big") + root.public_bytes(ser.Encoding.DER)
    expected = {256: 0x0804, 384: 0x0805, 512: 0x0806}[bits]
    for binary in binaries:
        schemes = []
        incoming, outgoing = ssl.MemoryBIO(), ssl.MemoryBIO()
        server = ctx.wrap_bio(incoming, outgoing, server_side=True)
        with client(binary, stdin=subprocess.PIPE) as proc:
            incoming.write(send_receive(proc, initial))
            try:
                server.do_handshake()
            except ssl.SSLWantReadError:
                pass
            if schemes != [expected]:
                raise AssertionError(f"Expected {expected:#06x} from OpenSSL, got {schemes}")
            data, err = proc.communicate(opaque(outgoing.read(), 4), timeout=10)
            if proc.returncode or err:
                raise AssertionError(f"{binary} {expected:#06x}: exit {proc.returncode}, {err!r}")
            incoming.write(data)
            server.do_handshake()
            if server.version() != "TLSv1.3" or server.read(32) != b"hello rsa":
                raise AssertionError(f"{binary} {expected:#06x}: application data mismatch")
        print(f"{Path(binary).name} passed TLS 1.3 RSA-PSS {expected:#06x}")


def main():
    from rsa import compile_native

    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get(
        "FLEXSCRIPT", "flexscript")
    with tempfile.TemporaryDirectory(prefix="flexscript-rsa-tls13-") as directory:
        binaries = []
        for pipeline in ("direct", "ir"):
            output = Path(directory) / f"rsa-tls13-{pipeline}"
            compile_native(compiler, pipeline, Path(__file__).with_suffix(".flex"), output)
            binaries.append(output)
        config = Path(directory) / "openssl.cnf"
        for bits in (256, 384, 512):
            config.write_text("openssl_conf = init\n[init]\nssl_conf = ssl\n"
                              "[ssl]\nsystem_default = options\n[options]\n"
                              f"SignatureAlgorithms = rsa_pss_rsae_sha{bits}\n")
            subprocess.run([sys.executable, "-B", __file__, "--peer", str(bits), *binaries],
                           env={**os.environ, "OPENSSL_CONF": str(config)}, check=True, timeout=30)


if __name__ == "__main__":
    if sys.argv[1:2] == ["--peer"] and len(sys.argv) >= 4:
        peer(int(sys.argv[2]), sys.argv[3:])
    else:
        main()
