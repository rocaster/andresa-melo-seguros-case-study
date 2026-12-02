"""Generate the panel password hash in the format the API expects.

    python tools/hash_password.py

Prompts twice (the password is never taken as an argument, so it stays out of shell history).
Output format:  pbkdf2_sha256$<iterations>$<salt hex>$<hash hex>
Store the printed value as a Key Vault secret; keep the password itself in a password manager.
"""
from __future__ import annotations

import getpass
import hashlib
import os
import sys

ALGORITHM = "pbkdf2_sha256"
ITERATIONS = 260_000


def make_hash(password: str, iterations: int = ITERATIONS) -> str:
    if len(password) < 8:
        raise ValueError("Use at least 8 characters.")
    salt = os.urandom(16)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, iterations)
    return f"{ALGORITHM}${iterations}${salt.hex()}${digest.hex()}"


def main() -> int:
    first = getpass.getpass("Password: ")
    second = getpass.getpass("Repeat: ")
    if first != second:
        print("The passwords do not match.", file=sys.stderr)
        return 1
    try:
        print(make_hash(first))
    except ValueError as exc:
        print(str(exc), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
