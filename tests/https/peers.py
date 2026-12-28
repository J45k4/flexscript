"""Ephemeral loopback identities for independent TLS and HTTP peers."""
from datetime import datetime, timedelta, timezone
from ipaddress import ip_address
from pathlib import Path
import socket
import ssl
import subprocess
from contextlib import contextmanager

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization as ser
from cryptography.hazmat.primitives.asymmetric import ec, ed25519, rsa

V12 = ssl.TLSVersion.TLSv1_2
V13 = ssl.TLSVersion.TLSv1_3


def key(kind):
    if kind == "rsa":
        return rsa.generate_private_key(public_exponent=65537, key_size=2048)
    if kind == "ed25519":
        return ed25519.Ed25519PrivateKey.generate()
    return ec.generate_private_key({"p256": ec.SECP256R1(), "p384": ec.SECP384R1(),
                                    "p521": ec.SECP521R1()}[kind])


def certificate(label, public, issuer, signer, *, depth=None, expired=False):
    now = datetime.now(timezone.utc)
    subject = x509.Name([x509.NameAttribute(x509.NameOID.COMMON_NAME, label)])
    ca = depth is not None
    builder = (x509.CertificateBuilder().subject_name(subject)
               .issuer_name(issuer.subject if issuer else subject)
               .public_key(public).serial_number(x509.random_serial_number())
               .not_valid_before(now - timedelta(days=2))
               .not_valid_after(now + timedelta(days=-1 if expired else 2))
               .add_extension(x509.BasicConstraints(ca, depth), critical=True)
               .add_extension(x509.KeyUsage(not ca, False, False, False, False,
                                             ca, ca, False, False), critical=True)
               .add_extension(x509.SubjectKeyIdentifier.from_public_key(public), critical=False)
               .add_extension(x509.AuthorityKeyIdentifier.from_issuer_public_key(signer.public_key()),
                              critical=False))
    if not ca:
        builder = (builder.add_extension(x509.SubjectAlternativeName([
            x509.DNSName("localhost"), x509.IPAddress(ip_address("127.0.0.1")),
            x509.IPAddress(ip_address("::1")), x509.DNSName("*.svc.localhost")
        ]), critical=False).add_extension(
            x509.ExtendedKeyUsage([x509.ExtendedKeyUsageOID.SERVER_AUTH]), critical=False))
    return builder.sign(signer, hashes.SHA384())


class Authority:
    def __init__(self, path):
        self.path = Path(path)
        root_key = key("rsa")
        self.root = certificate("Disposable test CA", root_key.public_key(), None, root_key, depth=1)
        self.ca = self.path / "ca.pem"
        self.der = self.path / "ca.der"
        self.ca.write_bytes(self.root.public_bytes(ser.Encoding.PEM))
        self.der.write_bytes(self.root.public_bytes(ser.Encoding.DER))
        self.intermediate_key = key("p384")
        self.intermediate = certificate("Test intermediate", self.intermediate_key.public_key(),
                                        self.root, root_key, depth=0)
        self.other = self.path / "untrusted.pem"
        other = key("rsa")
        self.other.write_bytes(certificate("Other CA", other.public_key(), None, other, depth=1)
                               .public_bytes(ser.Encoding.PEM))
        self.bundle = self.path / "bundle.pem"
        self.bundle.write_bytes(self.other.read_bytes() + self.ca.read_bytes())

    def identity(self, kind, expired=False, incomplete=False):
        suffix = kind + ("-expired" if expired else "") + ("-leaf" if incomplete else "")
        priv, chain = (self.path / (suffix + ext) for ext in (".key", ".pem"))
        if not chain.exists():
            leaf_key = key(kind)
            leaf = certificate("loopback", leaf_key.public_key(), self.intermediate,
                               self.intermediate_key, expired=expired)
            priv.write_bytes(leaf_key.private_bytes(ser.Encoding.PEM, ser.PrivateFormat.PKCS8,
                                                   ser.NoEncryption()))
            chain.write_bytes(leaf.public_bytes(ser.Encoding.PEM) +
                              (b"" if incomplete else self.intermediate.public_bytes(ser.Encoding.PEM)))
        return chain, priv

    def context(self, kind="rsa", version=None, protocols=(), curve=None, cipher=None,
                optional=False, **kwargs):
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.minimum_version = version or V12
        ctx.maximum_version = version or V13
        ctx.load_cert_chain(*self.identity(kind, **kwargs))
        if protocols:
            ctx.set_alpn_protocols(protocols)
        if curve:
            ctx.set_ecdh_curve(curve)
        if cipher:
            ctx.set_ciphers(cipher)
        if optional:
            ctx.verify_mode = ssl.CERT_OPTIONAL
        return ctx


@contextmanager
def listener(ip="127.0.0.1"):
    family = socket.AF_INET6 if ":" in ip else socket.AF_INET
    with socket.create_server((ip, 0), family=family) as server:
        server.settimeout(4)
        yield server, server.getsockname()[1]


@contextmanager
def client(*args, stdin=subprocess.DEVNULL):
    # No system PATH or inherited credentials are required by the client.
    with subprocess.Popen([str(a) for a in args], env={"PATH": ""}, stdin=stdin,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
        try:
            yield proc
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.communicate()
