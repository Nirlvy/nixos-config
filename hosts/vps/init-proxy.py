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


def provision(directory, host, peer, certificate, tls_key, migrate_host=False):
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
            if node["publicKey"] != public:
                raise ValueError(f"{node_file} does not match {private_file}; restore the matching key")
            if node["serverName"] != peer:
                raise ValueError(f"Existing REALITY peer is {node['serverName']!r}, requested {peer!r}")
            if (node["server"], node["subscriptionHost"]) != (host, host):
                if not migrate_host:
                    raise ValueError(
                        f"{node_file} uses {node['server']!r} / {node['subscriptionHost']!r}, "
                        f"requested {host!r}. To move this node, repeat vps-init with "
                        "--migrate-host and a certificate for the new address."
                    )
                node.update(server=host, subscriptionHost=host)
                (stage / node_file.name).write_text(json.dumps(node, indent=2) + "\n")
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
        # Mark before publishing so a failed activation is retried even if the files now match.
        for path in sorted(stage.iterdir(), key=lambda p: p.name == node_file.name):
            target = directory / path.name
            if not target.exists() or target.read_bytes() != path.read_bytes():
                (directory / ".subscription-restart-pending").touch(mode=0o600)
                os.replace(path, target)


def main():
    parser = argparse.ArgumentParser(prog="vps-init", description="Initialize the VPS proxy or renew its TLS certificate")
    parser.add_argument("--migrate-host", action="store_true", help="Move the existing node to the new public address, keeping its identity and subscription token")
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
        directory = Path("/var/lib/vps-credentials")
        provision(directory, args.host, args.peer, args.certificate, args.key, args.migrate_host)
        # The VLESS listener uses the REALITY identity, not the subscription TLS certificate.
        subprocess.run(["systemctl", "start", "vps-vless.service"], check=True)
        pending = directory / ".subscription-restart-pending"
        action = "restart" if pending.exists() else "start"
        subprocess.run(["systemctl", action, "vps-subscription.service"], check=True)
        pending.unlink(missing_ok=True)
    print("Proxy credentials installed. The subscription token is in /var/lib/vps-credentials/subscription-token.")


if __name__ == "__main__":
    main()
