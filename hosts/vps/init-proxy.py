import argparse
import base64
import fcntl
import ipaddress
import json
import os
from pathlib import Path
import re
import secrets
import ssl
import subprocess
import tempfile
import uuid

from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey


def encode(raw):
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def provision(directory, host, peer, certificate, tls_key):
    directory.mkdir(mode=0o700, exist_ok=True)
    directory.chmod(0o700)
    with tempfile.TemporaryDirectory(dir=directory) as tmp:
        stage = Path(tmp)
        cert = stage / "subscription-cert.pem"
        key = stage / "subscription-key.pem"
        cert.write_bytes(certificate.read_bytes())
        key.write_bytes(tls_key.read_bytes())
        ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER).load_cert_chain(cert, key, password="")
        try:
            ipaddress.IPv4Address(host)
            name_check = "-verify_ip"
        except ValueError:
            name_check = "-verify_hostname"
        subprocess.run(
            ["openssl", "verify", "-partial_chain", "-trusted", cert,
             "-purpose", "sslserver", name_check, host, cert],
            check=True, stdout=subprocess.DEVNULL,
        )

        private_file = directory / "reality-private-key"
        node_file = directory / "vless-node.json"
        if private_file.exists():
            raw = private_file.read_text().strip().encode("ascii")
            private = X25519PrivateKey.from_private_bytes(base64.urlsafe_b64decode(raw + b"="))
        elif node_file.exists():
            raise ValueError("Existing node is missing its private key; restore it before retrying")
        else:
            private = X25519PrivateKey.generate()
            (stage / private_file.name).write_text(encode(private.private_bytes_raw()) + "\n")
        public = encode(private.public_key().public_bytes_raw())
        if node_file.exists():
            node = json.loads(node_file.read_text())
            if (node["server"], node["subscriptionHost"], node["serverName"], node["publicKey"]) != (host, host, peer, public):
                raise ValueError("Existing node has a different endpoint or key; no files were replaced")
        else:
            node = dict(server=host, subscriptionHost=host, serverName=peer, publicKey=public,
                        uuid=str(uuid.uuid4()), shortId=secrets.token_hex(8))
            (stage / node_file.name).write_text(json.dumps(node, indent=2) + "\n")
        token = directory / "subscription-token"
        if token.exists():
            if not re.fullmatch(r"[0-9a-f]{64}\n?", token.read_text()):
                raise ValueError("Existing subscription token is invalid; restore it before retrying")
        else:
            (stage / token.name).write_text(secrets.token_hex(32) + "\n")
        # Publish the node last. It is the start condition shared by both services.
        for path in sorted(stage.iterdir(), key=lambda p: p.name == node_file.name):
            os.replace(path, directory / path.name)


def main():
    parser = argparse.ArgumentParser(prog="vps-init", description="Initialize the VPS proxy or renew its TLS certificate")
    parser.add_argument("host", help="Public IPv4 address or DNS name on the subscription certificate")
    parser.add_argument("peer", help="Configured REALITY peer's DNS name")
    parser.add_argument("certificate", type=Path, help="PEM certificate chain")
    parser.add_argument("key", type=Path, help="Matching PEM key")
    args = parser.parse_args()
    if os.geteuid() != 0:
        parser.error("run as root")
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.-]*", args.host) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.-]*\.[A-Za-z]{2,63}", args.peer):
        parser.error("invalid public host or peer name")
    os.umask(0o077)
    with open("/run/vps-init.lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        provision(Path("/var/lib/vps-credentials"), args.host, args.peer, args.certificate, args.key)
        subprocess.run(["systemctl", "restart", "vps-vless.service", "vps-subscription.service"], check=True)
    print("Proxy credentials installed. The subscription token is in /var/lib/vps-credentials/subscription-token.")


if __name__ == "__main__":
    main()
