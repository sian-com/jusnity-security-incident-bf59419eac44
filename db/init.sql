-- Teaching lab database (fictional data only).
CREATE ROLE lab_cms_app LOGIN PASSWORD 'lab_cms_app_demo_pass';

CREATE TABLE site_editors (
    editor_id    SERIAL PRIMARY KEY,
    display_name TEXT NOT NULL,
    email        TEXT NOT NULL UNIQUE,
    phone        TEXT NOT NULL
);

CREATE TABLE media_uploads (
    upload_id   BIGSERIAL PRIMARY KEY,
    stored_name TEXT NOT NULL,
    size_bytes  INTEGER NOT NULL,
    uploaded_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE security_alerts (
    alert_id   BIGSERIAL PRIMARY KEY,
    kind       TEXT NOT NULL,
    target     TEXT NOT NULL,
    detail     TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO site_editors (display_name, email, phone) VALUES
    ('山田 太郎', 'taro.yamada@example.invalid', '090-0000-0001'),
    ('佐藤 花子', 'hanako.sato@example.invalid', '090-0000-0002');

REVOKE ALL ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO lab_cms_app;
GRANT SELECT ON site_editors TO lab_cms_app;
GRANT SELECT, INSERT ON media_uploads, security_alerts TO lab_cms_app;
GRANT USAGE ON SEQUENCE media_uploads_upload_id_seq, security_alerts_alert_id_seq TO lab_cms_app;
