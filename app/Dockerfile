FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

RUN groupadd -r appuser && useradd -r -g appuser -s /sbin/nologin appuser

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY core.py main.py plugin_media.py components.json CHANGELOG-lab_media.md build_manifest.py ./
# Layer 2: templates are root-owned and read-only; layer 3: their hashes are recorded at build time.
COPY site/ /app/site/
RUN python3 build_manifest.py /app/site /app/site.manifest.json \
 && chown -R root:root /app \
 && find /app -type d -exec chmod 0555 {} + \
 && find /app -type f -exec chmod 0444 {} + \
 && mkdir -p /srv/uploads \
 && chown appuser:appuser /srv/uploads \
 && chmod 0750 /srv/uploads

USER appuser
EXPOSE 8000
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
