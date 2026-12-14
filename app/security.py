"""Password hashing for PawCare.

Uses only the Python standard library (hashlib.pbkdf2_hmac), so there is
nothing to compile and nothing extra to install.

Stored format:  pbkdf2_sha256$<iterations>$<salt_hex>$<hash_hex>
Plain passwords are never stored anywhere.
"""

from __future__ import annotations

import hashlib
import hmac
import os

ALGORITHM = "pbkdf2_sha256"
ITERATIONS = 120_000
SALT_BYTES = 16


def hash_password(password: str, *, salt: bytes | None = None,
                  iterations: int = ITERATIONS) -> str:
    """Return a storable hash string for *password*."""
    if not password:
        raise ValueError("password must not be empty")
    salt = salt or os.urandom(SALT_BYTES)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, iterations)
    return f"{ALGORITHM}${iterations}${salt.hex()}${digest.hex()}"


def verify_password(password: str, stored: str) -> bool:
    """Check *password* against a hash produced by :func:`hash_password`."""
    try:
        algorithm, iterations, salt_hex, digest_hex = stored.split("$")
        if algorithm != ALGORITHM:
            return False
        digest = hashlib.pbkdf2_hmac(
            "sha256", password.encode("utf-8"), bytes.fromhex(salt_hex), int(iterations)
        )
    except (ValueError, AttributeError):
        return False
    # Constant-time comparison: never leak how much of the hash matched.
    return hmac.compare_digest(digest.hex(), digest_hex)


if __name__ == "__main__":  # pragma: no cover - small CLI helper
    import sys

    if len(sys.argv) < 2:
        print("usage: python security.py <password>")
        raise SystemExit(1)
    print(hash_password(sys.argv[1]))
