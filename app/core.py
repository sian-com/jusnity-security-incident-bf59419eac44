"""Shared pieces of the teaching CMS (hardened solution branch). All data is fictional."""
import hashlib
import hmac
import json
import os
from pathlib import Path

import psycopg
from fastapi import HTTPException

SERVICE_ID = "jusnity-lab-d191-cms"
VARIANT = "hardened-solution"
DATABASE_URL = os.environ["DATABASE_URL"]
EDITOR_KEY = os.environ.get("LAB_CMS_EDITOR_KEY", "")

# Layer 2: page templates live in the image (root-owned, read-only); only uploads are writable.
SITE_ROOT = Path("/app/site")
UPLOAD_DIR = Path("/srv/uploads")

# Layer 3: SHA-256 of every template, recorded at build time (root-owned, read once at start).
MANIFEST_PATH = Path("/app/site.manifest.json")
MANIFEST: dict[str, str] = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))


class IntegrityMismatch(Exception):
    def __init__(self, rel: str, actual: str):
        super().__init__(rel)
        self.rel = rel
        self.actual = actual


def db():
    return psycopg.connect(DATABASE_URL, autocommit=True)


def bearer(authorization: str | None) -> str:
    if not authorization or not authorization.startswith("Bearer "):
        return ""
    return authorization[len("Bearer "):].strip()


def require_editor(authorization: str | None) -> None:
    key = bearer(authorization)
    if not key or not EDITOR_KEY or not hmac.compare_digest(key, EDITOR_KEY):
        raise HTTPException(status_code=401, detail="authentication_required")


def read_verified(rel: str) -> str:
    """Read a template and compare it with the build-time hash before it is served."""
    try:
        data = (SITE_ROOT / rel).read_bytes()
    except OSError as e:
        raise IntegrityMismatch(rel, f"unreadable:{type(e).__name__}") from e
    actual = hashlib.sha256(data).hexdigest()
    expected = MANIFEST.get(rel)
    if expected is None or not hmac.compare_digest(expected, actual):
        raise IntegrityMismatch(rel, actual)
    try:
        return data.decode("utf-8")
    except UnicodeDecodeError as e:
        raise IntegrityMismatch(rel, actual) from e


def record_alert(kind: str, target: str, detail: str) -> None:
    try:
        with db() as conn:
            conn.execute(
                "INSERT INTO security_alerts (kind, target, detail) VALUES (%s, %s, %s)",
                (kind, target, detail[:200]),
            )
    except psycopg.Error:
        # The page is withheld either way (fail closed); the log line below is the fallback record.
        print(f"security_alert_not_recorded kind={kind} target={target}", flush=True)
