FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

RUN groupadd -r appuser && useradd -r -g appuser -s /sbin/nologin appuser

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY core.py main.py plugin_media.py components.json CHANGELOG-lab_media.md ./
# Page templates, the shared footer and the upload folder all sit in one tree the app user owns.
COPY site/ /srv/site/
RUN mkdir -p /srv/site/uploads && chown -R appuser:appuser /app /srv/site

USER appuser
EXPOSE 8000
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
