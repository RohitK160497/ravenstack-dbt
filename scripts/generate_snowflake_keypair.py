"""Generate an RSA key pair for Snowflake key-pair authentication.

Writes the PRIVATE key to  ~/.snowflake/rsa_key.p8   (outside the repo; never commit it)
Writes the PUBLIC key to   ~/.snowflake/rsa_key.pub
Prints the public key as one line, ready to paste into
    ALTER USER ... SET RSA_PUBLIC_KEY = '...';

The public key is not secret. The private key is: keep it on this machine only.
"""
from pathlib import Path

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa

key_dir = Path.home() / ".snowflake"
key_dir.mkdir(exist_ok=True)
private_path = key_dir / "rsa_key.p8"
public_path = key_dir / "rsa_key.pub"

if private_path.exists():
    raise SystemExit(f"{private_path} already exists - not overwriting it. "
                     "Delete it first if you really want a new key pair.")

private_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)

private_pem = private_key.private_bytes(
    encoding=serialization.Encoding.PEM,
    format=serialization.PrivateFormat.PKCS8,
    encryption_algorithm=serialization.NoEncryption(),
)
public_pem = private_key.public_key().public_bytes(
    encoding=serialization.Encoding.PEM,
    format=serialization.PublicFormat.SubjectPublicKeyInfo,
)

private_path.write_bytes(private_pem)
public_path.write_bytes(public_pem)

# Snowflake wants the public key body only: no BEGIN/END lines, no line breaks
public_one_line = "".join(
    line for line in public_pem.decode().splitlines() if "-----" not in line
)

print(f"Private key written to: {private_path}")
print(f"Public key written to:  {public_path}")
print()
print("Public key for Snowflake (copy everything on the next line):")
print(public_one_line)