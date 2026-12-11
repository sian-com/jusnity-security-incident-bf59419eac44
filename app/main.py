"""Teaching lab: a tiny fictional CMS for an association's website (hardened solution branch).

All data is fictional. Run it only on 127.0.0.1.
"""
import json
from pathlib import Path

import psycopg
from fastapi import FastAPI, Header, HTTPException
from fastapi.responses import HTMLResponse, JSONResponse, Response

import plugin_media
from core import (SERVICE_ID, UPLOAD_DIR, VARIANT, IntegrityMismatch, db, read_verified,
                  record_alert, require_editor)

PAGES = {"index": "pages/index.html", "news": "pages/news.html"}
FOOTER = "partials/footer.html"
COMPONENTS = json.loads(Path(__file__).with_name("components.json").read_text(encoding="utf-8"))

MAINTENANCE_HTML = (
    "<!doctype html><html lang=\"ja\"><head><meta charset=\"utf-8\"><title>公開停止中（教材）</title></head>"
    "<body data-lab-maintenance=\"page-integrity\"><h1>公開を一時停止しています</h1>"
    "<p>安全確認のため、このページの公開を止めています（教材・架空）。</p></body></html>"
)

app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
app.include_router(plugin_media.router)


@app.get("/ready")
def ready():
    try:
        with db() as conn:
            conn.execute("SELECT 1")
    except psycopg.Error:
        return JSONResponse({"service": SERVICE_ID, "variant": VARIANT, "db": "down"}, status_code=503)
    return {"service": SERVICE_ID, "variant": VARIANT, "db": "ok"}


def render(page: str) -> HTMLResponse:
    # Layer 3: every part is checked against the build-time hash; a mismatch stops publication.
    try:
        tpl = read_verified(PAGES[page])
        footer = read_verified(FOOTER)
    except IntegrityMismatch as e:
        record_alert("page_integrity_mismatch", e.rel, f"page={page} sha256={e.actual[:16]}")
        return HTMLResponse(MAINTENANCE_HTML, status_code=503, headers={"Cache-Control": "no-store", "Retry-After": "3600"})
    return HTMLResponse(tpl.replace("<!--#include footer-->", footer), headers={"Cache-Control": "no-store"})


@app.get("/", response_class=HTMLResponse)
def top():
    return render("index")


@app.get("/news", response_class=HTMLResponse)
def news():
    return render("news")


@app.get("/uploads/{name}")
def uploaded(name: str):
    kind = plugin_media.media_kind(name)
    p = UPLOAD_DIR / name
    if kind is None or not p.is_file():
        raise HTTPException(status_code=404, detail="not_found")
    return Response(
        p.read_bytes(),
        media_type=plugin_media.CONTENT_TYPES[kind],
        headers={"X-Content-Type-Options": "nosniff", "Content-Security-Policy": "default-src 'none'; sandbox"},
    )


@app.get("/cms/admin/pages")
def admin_pages(authorization: str | None = Header(default=None)):
    require_editor(authorization)
    with db() as conn:
        editors = [r[0] for r in conn.execute("SELECT display_name FROM site_editors ORDER BY editor_id")]
    return {"pages": sorted(PAGES), "shared_parts": [FOOTER], "editors": editors}


@app.get("/cms/admin/components")
def admin_components(authorization: str | None = Header(default=None)):
    require_editor(authorization)
    return {
        "core": COMPONENTS["core"],
        "plugins": [{"name": plugin_media.PLUGIN_NAME, "version": plugin_media.PLUGIN_VERSION}],
    }
