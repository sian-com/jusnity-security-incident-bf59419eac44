"""lab_media: the media upload plugin of the teaching CMS (fictional), version 1.0.4 (fixed).

See CHANGELOG-lab_media.md for the fictional advisory LAB-ADV-2026-001.
"""
import os
import re

from fastapi import APIRouter, Header, HTTPException, Query, Request
from fastapi.responses import JSONResponse

from core import UPLOAD_DIR, db, require_editor

PLUGIN_NAME = "lab_media"
PLUGIN_VERSION = "1.0.4"
MAX_BYTES = 256 * 1024

# Layer 2: a plain file name (no separators, no "..", no absolute path) with an image/PDF extension.
NAME_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9_-]{0,63}\.(png|jpg|jpeg|gif|pdf)")
MAGIC = {
    "png": (b"\x89PNG\r\n\x1a\n",),
    "jpg": (b"\xff\xd8\xff",),
    "jpeg": (b"\xff\xd8\xff",),
    "gif": (b"GIF87a", b"GIF89a"),
    "pdf": (b"%PDF-",),
}
CONTENT_TYPES = {"png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif", "pdf": "application/pdf"}

router = APIRouter()


def media_kind(name: str) -> str | None:
    m = NAME_RE.fullmatch(name)
    return m.group(1) if m else None


@router.put("/cms/plugins/media/upload")
async def upload(
    request: Request,
    name: str = Query(default="", max_length=200),
    authorization: str | None = Header(default=None),
):
    # Layer 1: the editor check that 1.0.3 was missing.
    require_editor(authorization)
    kind = media_kind(name)
    if kind is None:
        raise HTTPException(status_code=400, detail="invalid_media_name")
    data = await request.body()
    if len(data) > MAX_BYTES:
        raise HTTPException(status_code=413, detail="too_large")
    if not data.startswith(MAGIC[kind]):
        raise HTTPException(status_code=400, detail="media_type_mismatch")
    base = UPLOAD_DIR.resolve()
    target = (base / name).resolve()
    if target.parent != base:
        raise HTTPException(status_code=400, detail="invalid_media_name")
    fd = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o640)
    with os.fdopen(fd, "wb") as f:
        f.write(data)
    with db() as conn:
        conn.execute("INSERT INTO media_uploads (stored_name, size_bytes) VALUES (%s, %s)", (name, len(data)))
    return JSONResponse({"status": "uploaded", "name": name, "url": f"/uploads/{name}"}, status_code=201)
