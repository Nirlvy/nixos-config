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
import sys
import tempfile
import uuid

from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey

DIRECTORY = Path("/var/lib/vps-credentials")
CONFIG = Path("/etc/vps")
CA_FILE = "/etc/ssl/certs/ca-certificates.crt"
GOOGLE = "http://169.254.169.254/computeMetadata/v1/instance"
AWS = "http://169.254.169.254/latest"
PEER_RE = r"[A-Za-z0-9][A-Za-z0-9.-]*\.[A-Za-z]{2,63}"


def encode(raw):
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def request(url, *args):
    result = subprocess.run(
        ["curl", "--noproxy", "*", "--silent", "--fail", "--connect-timeout", "2",
         "--max-time", "5", *args, url],
        capture_output=True, text=True,
    )
    return result.stdout.strip() if result.returncode == 0 else ""


def google(path):
    return request(f"{GOOGLE}/{path}", "--header", "Metadata-Flavor: Google")


def public_ipv4(value):
    try:
        ip = ipaddress.IPv4Address(value)
        if ip.is_global and not ip.is_multicast and not ip.is_reserved:
            return str(ip)
    except ValueError:
        pass
    return None


def detect_address():
    override = CONFIG / "public-ip"
    if override.exists():
        address = public_ipv4(override.read_text().strip())
        if not address:
            raise ValueError("Invalid public IPv4 in /etc/vps/public-ip")
        return address
    address = public_ipv4(google("network-interfaces/0/access-configs/0/external-ip"))
    if address:
        return address
    token = request(f"{AWS}/api/token", "--request", "PUT", "--header",
                    "X-aws-ec2-metadata-token-ttl-seconds: 60")
    if token:
        address = public_ipv4(request(f"{AWS}/meta-data/public-ipv4", "--header",
                                      f"X-aws-ec2-metadata-token: {token}"))
        if address:
            return address
    first = public_ipv4(request("https://api.ipify.org"))
    second = public_ipv4(request("https://checkip.amazonaws.com"))
    if first and first == second:
        return first
    raise ValueError("Could not confirm a public IPv4; set /etc/vps/public-ip")


def read_node(directory):
    return json.loads((directory / "vless-node.json").read_text())


def publish(directory, stage):
    # Credentials survive retries and are installed atomically per file.
    for path in sorted(stage.iterdir(), key=lambda p: p.name == "vless-node.json"):
        target = directory / path.name
        if not target.exists() or target.read_bytes() != path.read_bytes():
            (directory / ".subscription-restart-pending").touch(mode=0o600)
            if path.name in ("vless-node.json", "reality-private-key"):
                (directory / ".vless-restart-pending").touch(mode=0o600)
            os.replace(path, target)


def prepare(directory, host, peer):
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    directory.chmod(0o700)
    with tempfile.TemporaryDirectory(dir=directory) as tmp:
        stage = Path(tmp)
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
            node = read_node(directory)
            if node["publicKey"] != public:
                raise ValueError("Existing node does not match its private key")
            if node["serverName"] != peer:
                raise ValueError("Existing REALITY peer differs from the configured peer")
            node.update(server=host, subscriptionHost=host)
        else:
            node = dict(server=host, subscriptionHost=host, serverName=peer, publicKey=public,
                        uuid=str(uuid.uuid4()), shortId=secrets.token_hex(8))
        (stage / node_file.name).write_text(json.dumps(node, indent=2) + "\n")
        token = directory / "subscription-token"
        if token.exists():
            if not re.fullmatch(r"[0-9a-f]{64}\n?", token.read_text()):
                raise ValueError("Existing subscription token is invalid")
        else:
            (stage / token.name).write_text(secrets.token_hex(32) + "\n")
        publish(directory, stage)


def validate_cert(host, certificate, key):
    ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER).load_cert_chain(certificate, key, password="")
    subprocess.run(
        ["openssl", "verify", "-CAfile", CA_FILE, "-untrusted", certificate,
         "-purpose", "sslserver", "-verify_ip", host, certificate],
        check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )


def certificate_ready(directory):
    try:
        validate_cert(read_node(directory)["subscriptionHost"],
                      directory / "subscription-cert.pem", directory / "subscription-key.pem")
        return True
    except (OSError, ValueError, subprocess.CalledProcessError):
        return False


def systemctl(*args):
    subprocess.run(["systemctl", *args], check=True)


def activate_subscription(directory):
    if not certificate_ready(directory):
        systemctl("stop", "vps-subscription.service")
        return
    pending = directory / ".subscription-restart-pending"
    systemctl("restart" if pending.exists() else "start", "vps-subscription.service")
    pending.unlink(missing_ok=True)


def install_certificate(directory, certificate, key):
    with tempfile.TemporaryDirectory(dir=directory) as tmp:
        stage = Path(tmp)
        cert = stage / "subscription-cert.pem"
        tls_key = stage / "subscription-key.pem"
        cert.write_bytes(certificate.read_bytes())
        tls_key.write_bytes(key.read_bytes())
        validate_cert(read_node(directory)["subscriptionHost"], cert, tls_key)
        publish(directory, stage)
    activate_subscription(directory)


def choose_peer(directory):
    override = CONFIG / "reality-peer"
    if override.exists():
        peer = override.read_text().strip()
    elif (directory / "vless-node.json").exists():
        peer = read_node(directory)["serverName"]
    else:
        peer = google("attributes/vps-reality-peer") or "www.microsoft.com"
    if not re.fullmatch(PEER_RE, peer):
        raise ValueError("Invalid REALITY peer")
    return peer


def main():
    parser = argparse.ArgumentParser(prog="vps-init")
    sub = parser.add_subparsers(dest="action", required=True)
    for action in ("prepare", "host", "url", "acme-enabled"):
        sub.add_parser(action)
    cert = sub.add_parser("install-cert")
    cert.add_argument("certificate", type=Path)
    cert.add_argument("key", type=Path)
    args = parser.parse_args()
    if os.geteuid() != 0:
        parser.error("run as root")
    os.umask(0o077)
    if args.action == "acme-enabled":
        # Existing GCE deployments already opted in through configure-gce.sh.
        return 0 if ((CONFIG / "acme-agreed").is_file()
                     or google("attributes/vps-acme-agreed").upper() == "TRUE"
                     or public_ipv4(google("attributes/vps-subscription-ip"))) else 1
    with open("/run/vps-init.lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if args.action == "prepare":
            prepare(DIRECTORY, detect_address(), choose_peer(DIRECTORY))
            pending = DIRECTORY / ".vless-restart-pending"
            systemctl("restart" if pending.exists() else "start", "vps-vless.service")
            pending.unlink(missing_ok=True)
            try:
                activate_subscription(DIRECTORY)
            except subprocess.CalledProcessError:
                # HTTPS failures must not block the proxy or certificate renewal.
                print("Proxy initialized; check journalctl -u vps-subscription for HTTPS startup failure.",
                      file=sys.stderr)
        elif args.action == "install-cert":
            install_certificate(DIRECTORY, args.certificate, args.key)
        elif args.action == "host":
            print(read_node(DIRECTORY)["subscriptionHost"])
        else:
            pending = DIRECTORY / ".subscription-restart-pending"
            if pending.exists() or not certificate_ready(DIRECTORY) or subprocess.run(
                ["systemctl", "is-active", "--quiet", "vps-subscription.service"]
            ).returncode:
                parser.exit(1, "Subscription is not ready; check vps-subscription-acme.service.\n")
            token = (DIRECTORY / "subscription-token").read_text().strip()
            if not re.fullmatch(r"[0-9a-f]{64}", token):
                raise ValueError("Invalid subscription token")
            print(f"https://{read_node(DIRECTORY)['subscriptionHost']}:8443/{token}/config.yaml")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
