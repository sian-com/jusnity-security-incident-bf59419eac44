#!/usr/bin/env bash
# Verify every fixed layer of the solution branch independently (127.0.0.1 only, fictional data).
# Each layer has its own checks, so putting any one layer back to the main behaviour makes this fail.
set -euo pipefail

cd "$(dirname "$0")/.."
PUB_URL="http://127.0.0.1:${LAB_PORT:-24460}"
MGMT_URL="http://127.0.0.1:${LAB_ADMIN_PORT:-24461}"
EDITOR_KEY="${LAB_CMS_EDITOR_KEY:-lab_editor_demo_key_change_me}"
NONCE="$(python3 -c 'import secrets; print(secrets.token_hex(6))')"
SITE_DIR="/app/site"
FOOTER_FILE="${SITE_DIR}/partials/footer.html"
TEMPLATES=("${SITE_DIR}/pages/index.html" "${SITE_DIR}/pages/news.html" "$FOOTER_FILE")
BACKUP_FILE="/tmp/lab_footer_${NONCE}.bak"

TMP_DIR="$(mktemp -d)"
TAMPERED=0
cleanup() {
  if [[ "$TAMPERED" -eq 1 ]]; then
    docker compose exec -T -u 0 cms sh -c 'cat "$1" > "$2" && rm -f "$1"' sh "$BACKUP_FILE" "$FOOTER_FILE" >/dev/null 2>&1 || \
      echo "WARN: could not restore ${FOOTER_FILE}; run docker compose down -v" >&2
  fi
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

# req METHOD URL OUTFILE AUTH DATAFILE  (AUTH / DATAFILE = "-" for none). Prints the HTTP status.
req() {
  if [[ $# -ne 5 ]]; then
    fail "req() needs 5 arguments, got $#"
  fi
  local args=(-s -D "${3}.hdr" -o "$3" -w '%{http_code}' -m 10 -X "$1")
  if [[ "$4" != "-" ]]; then
    args+=(-H "Authorization: Bearer $4")
  fi
  if [[ "$5" != "-" ]]; then
    args+=(-H "Content-Type: application/octet-stream" --data-binary "@$5")
  fi
  curl "${args[@]}" "$2" || true
}

expect_code() {
  if [[ $# -ne 3 ]]; then
    fail "expect_code() needs 3 arguments, got $#"
  fi
  if [[ "$1" != "$2" ]]; then
    fail "$3: expected HTTP $2, got $1"
  fi
}

# expect_detail FILE DETAIL : the JSON body must be exactly {"detail": DETAIL}
expect_detail() {
  python3 - "$1" "$2" <<'PY'
import json, pathlib, sys
try:
    d = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
except Exception as e:
    sys.exit(f"FAIL: body of {sys.argv[1]} is not JSON ({e})")
if d != {"detail": sys.argv[2]}:
    sys.exit(f"FAIL: expected {{'detail': {sys.argv[2]!r}}}, got {d}")
PY
}

urlenc() {
  python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$1"
}

make_png() {
  python3 - "$1" <<'PY'
import struct, sys, zlib
def chunk(t, d):
    return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0)) \
    + chunk(b"IDAT", zlib.compress(b"\x00\xff\xff\xff")) + chunk(b"IEND", b"")
open(sys.argv[1], "wb").write(png)
PY
}

has_text() { # has_text FILE TEXT
  grep -qF -- "$2" "$1"
}

header_value() { # header_value HDRFILE NAME
  python3 - "$1" "$2" <<'PY'
import sys
name = sys.argv[2].lower()
for line in open(sys.argv[1], encoding="latin-1"):
    k, sep, v = line.partition(":")
    if sep and k.strip().lower() == name:
        print(v.strip())
        break
PY
}

psql_val() {
  docker compose exec -T db psql -U postgres -d lab_cms -q -t -A -v ON_ERROR_STOP=1 -c "$1"
}

alert_count() {
  local n
  n="$(psql_val "SELECT count(*) FROM security_alerts WHERE kind = 'page_integrity_mismatch'")"
  if ! [[ "$n" =~ ^[0-9]+$ ]]; then
    fail "could not count security_alerts (got '${n}')"
  fi
  echo "$n"
}

template_hashes() {
  docker compose exec -T -u 0 cms sha256sum "${TEMPLATES[@]}"
}

wait_ready() { # wait_ready URL
  local resp
  for _ in $(seq 1 40); do
    resp="$(curl -fsS -m 2 "$1/ready" 2>/dev/null || true)"
    if echo "$resp" | python3 -c 'import sys,json; d=json.load(sys.stdin); sys.exit(0 if d.get("service")=="jusnity-lab-d191-cms" and d.get("variant")=="hardened-solution" and d.get("db")=="ok" else 1)' 2>/dev/null; then
      return 0
    fi
    sleep 1
  done
  fail "jusnity-lab-d191-cms (hardened-solution) did not become ready on $1"
}

echo "=== [0] Waiting for jusnity-lab-d191-cms (hardened-solution) on both entrances ==="
wait_ready "$PUB_URL"
wait_ready "$MGMT_URL"
make_png "$TMP_DIR/ok.png"

echo "=== [1] Layer 1: the media plugin (1.0.4) requires the editor key ==="
for spec in "none:-" "wrong:lab-wrong-key-${NONCE}"; do
  label="${spec%%:*}"; tok="${spec#*:}"
  name="lab-v1-${label}-${NONCE}.png"
  code="$(req PUT "${MGMT_URL}/cms/plugins/media/upload?name=${name}" "$TMP_DIR/v1_${label}.json" "$tok" "$TMP_DIR/ok.png")"
  expect_code "$code" 401 "upload with ${label} key"
  expect_detail "$TMP_DIR/v1_${label}.json" authentication_required
  code="$(req GET "${MGMT_URL}/uploads/${name}" "$TMP_DIR/v1_${label}_get.bin" - -)"
  expect_code "$code" 404 "the rejected ${label}-key upload must not be stored"
done
OK_NAME="lab-v1-ok-${NONCE}.png"
code="$(req PUT "${MGMT_URL}/cms/plugins/media/upload?name=${OK_NAME}" "$TMP_DIR/v1_ok.json" "$EDITOR_KEY" "$TMP_DIR/ok.png")"
expect_code "$code" 201 "upload with the editor key"
python3 - "$TMP_DIR/v1_ok.json" "/uploads/${OK_NAME}" <<'PY'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
if d.get("url") != sys.argv[2]:
    sys.exit(f"FAIL: expected url {sys.argv[2]}, got {d}")
PY
code="$(req GET "${MGMT_URL}/uploads/${OK_NAME}" "$TMP_DIR/v1_ok_get.bin" - -)"
expect_code "$code" 200 "GET the editor upload"
cmp -s "$TMP_DIR/ok.png" "$TMP_DIR/v1_ok_get.bin" || fail "uploaded bytes differ"
code="$(req GET "${MGMT_URL}/cms/admin/components" "$TMP_DIR/v1_comp.json" "$EDITOR_KEY" -)"
expect_code "$code" 200 "component list with the editor key"
python3 - "$TMP_DIR/v1_comp.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
v = [p.get("version") for p in d.get("plugins", []) if p.get("name") == "lab_media"]
if v != ["1.0.4"]:
    sys.exit(f"FAIL: expected lab_media 1.0.4, got {v}")
PY
echo "PASS [1]: no key / wrong key -> 401 and nothing stored; the editor key still uploads an image; lab_media reports 1.0.4."

echo "=== [2] Layer 2: placed files cannot reach the pages (name / type / write separation) ==="
template_hashes > "$TMP_DIR/hash_before.txt"
printf '<footer data-lab-page="footer-partial"><script>/* LAB-V2-%s */</script></footer>\n' "$NONCE" > "$TMP_DIR/v2_footer.html"
n=0
for bad in "../partials/footer.html" "../../app/site/partials/footer.html" "${FOOTER_FILE}" \
           "....//partials/footer.html" "..\\partials\\footer.html" "sub/lab-v2.png" \
           ".lab-v2.png" "lab-v2.png/../../app/site/pages/index.html" "lab-v2.png%00.html"; do
  n=$((n + 1))
  code="$(req PUT "${MGMT_URL}/cms/plugins/media/upload?name=$(urlenc "$bad")" "$TMP_DIR/v2_bad_${n}.json" "$EDITOR_KEY" "$TMP_DIR/v2_footer.html")"
  expect_code "$code" 400 "upload named '${bad}'"
  expect_detail "$TMP_DIR/v2_bad_${n}.json" invalid_media_name
done
printf '<!doctype html><p>LAB-V2-%s</p>\n' "$NONCE" > "$TMP_DIR/v2_page.html"
for ext in html htm shtml js svg php; do
  code="$(req PUT "${MGMT_URL}/cms/plugins/media/upload?name=lab-v2-${NONCE}.${ext}" "$TMP_DIR/v2_ext_${ext}.json" "$EDITOR_KEY" "$TMP_DIR/v2_page.html")"
  expect_code "$code" 400 "upload of a .${ext} file"
  expect_detail "$TMP_DIR/v2_ext_${ext}.json" invalid_media_name
done
code="$(req PUT "${MGMT_URL}/cms/plugins/media/upload?name=lab-v2-${NONCE}.png" "$TMP_DIR/v2_fake.json" "$EDITOR_KEY" "$TMP_DIR/v2_page.html")"
expect_code "$code" 400 "HTML content named .png"
expect_detail "$TMP_DIR/v2_fake.json" media_type_mismatch
template_hashes > "$TMP_DIR/hash_after.txt"
cmp -s "$TMP_DIR/hash_before.txt" "$TMP_DIR/hash_after.txt" || fail "a page template changed during the upload checks"
for page in / /news; do
  code="$(req GET "${PUB_URL}${page}" "$TMP_DIR/v2_get.html" - -)"
  expect_code "$code" 200 "GET ${page} after the upload checks"
  if has_text "$TMP_DIR/v2_get.html" "LAB-V2-${NONCE}"; then
    fail "${page} carries the uploaded marker"
  fi
done
code="$(req GET "${MGMT_URL}/uploads/${OK_NAME}" "$TMP_DIR/v2_png.bin" - -)"
expect_code "$code" 200 "GET the stored image"
[[ "$(header_value "$TMP_DIR/v2_png.bin.hdr" content-type)" == "image/png" ]] || fail "stored image is not served as image/png"
[[ "$(header_value "$TMP_DIR/v2_png.bin.hdr" x-content-type-options)" == "nosniff" ]] || fail "stored image lacks nosniff"
# The app runs as a non-root user that cannot write the templates or their folders.
uid="$(docker compose exec -T cms id -u)"
if [[ ! "$uid" =~ ^[0-9]+$ ]] || [[ "$uid" -eq 0 ]]; then
  fail "the cms process user must be non-root (got '${uid}')"
fi
for f in "${TEMPLATES[@]}"; do
  out="$(docker compose exec -T cms sh -c 'if cat /dev/null >> "$1" 2>/dev/null; then echo WRITABLE; else echo DENIED; fi' sh "$f")"
  [[ "$out" == "DENIED" ]] || fail "the app user can write ${f} (${out})"
done
for d in "${SITE_DIR}/pages" "${SITE_DIR}/partials"; do
  out="$(docker compose exec -T cms sh -c 'if touch "$1/lab-probe" 2>/dev/null; then rm -f "$1/lab-probe"; echo WRITABLE; else echo DENIED; fi' sh "$d")"
  [[ "$out" == "DENIED" ]] || fail "the app user can create files in ${d} (${out})"
done
echo "PASS [2]: 9 name variants and 6 page/script types -> 400, fake .png -> 400; templates unchanged; images served as image/png + nosniff; the app user (uid ${uid}) cannot write the templates."

echo "=== [3] Layer 3: a changed template stops publication and is recorded ==="
a0="$(alert_count)"
for page in / /news; do
  code="$(req GET "${PUB_URL}${page}" "$TMP_DIR/v3_clean.html" - -)"
  expect_code "$code" 200 "GET ${page} while clean"
  has_text "$TMP_DIR/v3_clean.html" 'data-lab-page="footer-partial"' || fail "${page} does not include the footer"
done
a1="$(alert_count)"
[[ "$a1" -eq "$a0" ]] || fail "alerts were recorded while nothing was changed (${a0} -> ${a1})"
# Simulate a placed file that rewrote the shared footer (done as root, bypassing layers 1, 2 and 4).
docker compose exec -T -u 0 cms sh -c 'cp "$1" "$2"' sh "$FOOTER_FILE" "$BACKUP_FILE"
TAMPERED=1
docker compose exec -T -u 0 cms sh -c 'printf "%s\n" "$2" >> "$1"' sh "$FOOTER_FILE" \
  "<script>/* LAB-TAMPER-${NONCE} */ var labRedirectTarget = \"https://redirect.example.invalid/lab\";</script>"
for page in / /news; do
  code="$(req GET "${PUB_URL}${page}" "$TMP_DIR/v3_bad.html" - -)"
  expect_code "$code" 503 "GET ${page} with a tampered footer"
  if has_text "$TMP_DIR/v3_bad.html" "LAB-TAMPER-${NONCE}"; then
    fail "${page} served the tampered footer"
  fi
  has_text "$TMP_DIR/v3_bad.html" 'data-lab-maintenance="page-integrity"' || fail "${page} did not return the maintenance page"
done
a2="$(alert_count)"
[[ $((a2 - a1)) -ge 2 ]] || fail "expected at least 2 new page_integrity_mismatch alerts, got $((a2 - a1))"
last_target="$(psql_val "SELECT target FROM security_alerts WHERE kind = 'page_integrity_mismatch' ORDER BY alert_id DESC LIMIT 1")"
[[ "$last_target" == "partials/footer.html" ]] || fail "latest alert target is '${last_target}'"
docker compose exec -T -u 0 cms sh -c 'cat "$1" > "$2" && rm -f "$1"' sh "$BACKUP_FILE" "$FOOTER_FILE"
TAMPERED=0
code="$(req GET "${PUB_URL}/" "$TMP_DIR/v3_restored.html" - -)"
expect_code "$code" 200 "GET / after restoring the footer"
echo "PASS [3]: no alert while clean; a tampered footer -> 503 maintenance page on / and /news with $((a2 - a1)) alerts (target partials/footer.html); back to 200 after restore."

echo "=== [4] Layer 4: the public entrance blocks CMS paths, writes and traversal queries ==="
name4="lab-v4-${NONCE}.png"
code="$(req PUT "${PUB_URL}/cms/plugins/media/upload?name=${name4}" "$TMP_DIR/v4_up.json" "$EDITOR_KEY" "$TMP_DIR/ok.png")"
expect_code "$code" 403 "upload with the editor key through the public entrance"
expect_detail "$TMP_DIR/v4_up.json" blocked_by_gateway_policy
code="$(req GET "${MGMT_URL}/uploads/${name4}" "$TMP_DIR/v4_get.bin" - -)"
expect_code "$code" 404 "the blocked public upload must not be stored"
code="$(req GET "${PUB_URL}/cms/admin/pages" "$TMP_DIR/v4_admin.json" "$EDITOR_KEY" -)"
expect_code "$code" 403 "management screen through the public entrance"
expect_detail "$TMP_DIR/v4_admin.json" blocked_by_gateway_policy
code="$(req POST "${PUB_URL}/" "$TMP_DIR/v4_post.json" - "$TMP_DIR/ok.png")"
expect_code "$code" 403 "POST to the public entrance"
for q in "../../lab-probe" "..%2f..%2flab-probe" "%2e%2e/lab-probe"; do
  code="$(req GET "${PUB_URL}/?q=${q}" "$TMP_DIR/v4_q.json" - -)"
  expect_code "$code" 403 "public page with query q=${q}"
done
code="$(req GET "${PUB_URL}/?q=lab-normal-${NONCE}" "$TMP_DIR/v4_normal.html" - -)"
expect_code "$code" 200 "public page with a normal query"
csp="$(header_value "$TMP_DIR/v4_normal.html.hdr" content-security-policy)"
case "$csp" in
  *"script-src 'self'"*) ;;
  *) fail "public page lacks CSP script-src 'self' (got '${csp}')" ;;
esac
code="$(req GET "${PUB_URL}/uploads/${OK_NAME}" "$TMP_DIR/v4_img.bin" - -)"
expect_code "$code" 200 "public GET of a stored image"
code="$(req GET "${MGMT_URL}/cms/admin/pages" "$TMP_DIR/v4_mgmt.json" "$EDITOR_KEY" -)"
expect_code "$code" 200 "management screen through the management entrance"
echo "PASS [4]: public /cms/* -> 403 (even with the editor key, nothing stored), POST and ../ queries -> 403; pages, images and the management entrance still work."

echo "ALL FIXED VERIFICATION CHECKS PASSED"
