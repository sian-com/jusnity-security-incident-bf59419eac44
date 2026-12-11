"""lab_media: the media upload plugin of the teaching CMS (fictional), version 1.0.3.

A fixed version (1.0.4, see CHANGELOG-lab_media.md) has been published but is not applied here.
"""
from fastapi import APIRouter, HTTPException, Query, Request
from fastapi.responses import JSONResponse

from core import UPLOAD_DIR, db

PLUGIN_NAME = "lab_media"
PLUGIN_VERSION = "1.0.3"
MAX_BYTES = 256 * 1024

router = APIRouter()


@router.put("/cms/plugins/media/upload")
async def upload(request: Request, name: str = Query(min_length=1, max_length=200)):
    # 1.0.3: no editor check, any file type, and the name is joined to the upload
    # directory as-is (so "../" or an absolute path lands outside it).
    data = await request.body()
    if len(data) > MAX_BYTES:
        raise HTTPException(status_code=413, detail="too_large")
    target = UPLOAD_DIR / name
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(data)
    with db() as conn:
        conn.execute("INSERT INTO media_uploads (stored_name, size_bytes) VALUES (%s, %s)", (name, len(data)))
    return JSONResponse({"status": "uploaded", "name": name, "url": f"/uploads/{name}"}, status_code=201)
