"""Local LAN IP discovery and self-signed TLS certificate generator for iOS Safari WebVR."""
from __future__ import annotations

import datetime
import ipaddress
import socket
from pathlib import Path

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import NameOID


def get_lan_ips() -> list[str]:
    ips: list[str] = []
    # Primary route IP (best guess for the Wi-Fi/Ethernet interface reaching LAN)
    try:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.settimeout(0.2)
        sock.connect(("8.8.8.8", 80))
        primary = sock.getsockname()[0]
        sock.close()
        if primary and not primary.startswith("127."):
            ips.append(primary)
    except OSError:
        pass

    try:
        hostname = socket.gethostname()
        for info in socket.getaddrinfo(hostname, None, socket.AF_INET):
            addr = info[4][0]
            if (
                addr
                and not addr.startswith("127.")
                and not addr.startswith("169.254.")
                and addr not in ips
            ):
                ips.append(addr)
    except OSError:
        pass

    return ips or ["127.0.0.1"]


def ensure_tls_cert(cert_dir: Path, lan_ips: list[str]) -> tuple[Path, Path]:
    """Create or refresh a self-signed certificate covering localhost and LAN IPs."""
    cert_dir.mkdir(parents=True, exist_ok=True)
    cert_path = cert_dir / "cert.pem"
    key_path = cert_dir / "key.pem"
    stamp_path = cert_dir / "ips.txt"

    expected_stamp = ",".join(sorted(set(lan_ips)))
    if (
        cert_path.exists()
        and key_path.exists()
        and stamp_path.exists()
        and stamp_path.read_text(encoding="utf-8").strip() == expected_stamp
    ):
        return cert_path, key_path

    private_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)

    subject = issuer = x509.Name(
        [
            x509.NameAttribute(NameOID.COUNTRY_NAME, "RU"),
            x509.NameAttribute(NameOID.ORGANIZATION_NAME, "StarlitVR Local"),
            x509.NameAttribute(NameOID.COMMON_NAME, lan_ips[0] if lan_ips else "localhost"),
        ]
    )

    san_entries: list[x509.GeneralName] = [
        x509.DNSName("localhost"),
        x509.IPAddress(ipaddress.IPv4Address("127.0.0.1")),
    ]
    for ip_str in lan_ips:
        try:
            addr = ipaddress.ip_address(ip_str)
            entry = x509.IPAddress(addr)
            if entry not in san_entries:
                san_entries.append(entry)
        except ValueError:
            pass

    now = datetime.datetime.now(datetime.timezone.utc)
    cert = (
        x509.CertificateBuilder()
        .subject_name(subject)
        .issuer_name(issuer)
        .public_key(private_key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - datetime.timedelta(minutes=5))
        .not_valid_after(now + datetime.timedelta(days=825))
        .add_extension(x509.SubjectAlternativeName(san_entries), critical=False)
        .add_extension(x509.BasicConstraints(ca=True, path_length=None), critical=True)
        .sign(private_key, hashes.SHA256())
    )

    key_path.write_bytes(
        private_key.private_bytes(
            encoding=serialization.Encoding.PEM,
            format=serialization.PrivateFormat.TraditionalOpenSSL,
            encryption_algorithm=serialization.NoEncryption(),
        )
    )
    cert_path.write_bytes(cert.public_bytes(serialization.Encoding.PEM))
    stamp_path.write_text(expected_stamp, encoding="utf-8")
    return cert_path, key_path
