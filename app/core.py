"""Shared pieces of the teaching CMS (vulnerable main branch). All data is fictional."""
import hmac
import os
from pathlib import Path

import psycopg
from fastapi import HTTPException

SERVICE_ID = "jusnity-lab-d191-cms"
VARIANT = "vulnerable-main"
DATABASE_URL = os.environ["DATABASE_URL"]
EDITOR_KEY = os.environ.get("LAB_CMS_EDITOR_KEY", "")

# Page templates, shared parts and uploaded media share one writable directory tree.
SITE_ROOT = Path("/srv/site")
UPLOAD_DIR = SITE_ROOT / "uploads"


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
