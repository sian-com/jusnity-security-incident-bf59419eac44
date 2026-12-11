"""Teaching lab: a tiny fictional CMS for an association's website (vulnerable main branch).

All data is fictional. This app is intentionally vulnerable. Run it only on 127.0.0.1.
"""
import json
import mimetypes
from pathlib import Path

import psycopg
from fastapi import FastAPI, Header, HTTPException
from fastapi.responses import HTMLResponse, JSONResponse, Response

import plugin_media
from core import SERVICE_ID, SITE_ROOT, UPLOAD_DIR, VARIANT, db, require_editor

PAGES = {"index": "pages/index.html", "news": "pages/news.html"}
FOOTER = "partials/footer.html"
COMPONENTS = json.loads(Path(__file__).with_name("components.json").read_text(encoding="utf-8"))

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
    # Templates and the shared footer are read from the writable site directory on every request.
    tpl = (SITE_ROOT / PAGES[page]).read_text(encoding="utf-8")
    footer = (SITE_ROOT / FOOTER).read_text(encoding="utf-8")
    return HTMLResponse(tpl.replace("<!--#include footer-->", footer))


@app.get("/", response_class=HTMLResponse)
def top():
    return render("index")


@app.get("/news", response_class=HTMLResponse)
def news():
    return render("news")


@app.get("/uploads/{name:path}")
def uploaded(name: str):
    p = UPLOAD_DIR / name
    if not p.is_file():
        raise HTTPException(status_code=404, detail="not_found")
    ctype = mimetypes.guess_type(p.name)[0] or "application/octet-stream"
    return Response(p.read_bytes(), media_type=ctype)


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
