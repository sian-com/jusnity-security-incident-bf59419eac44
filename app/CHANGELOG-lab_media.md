# lab_media plugin changelog (fictional, for teaching only)

This plugin, its versions and the advisory ID below are made up for the lab.
They do not describe any real product.

## 1.0.4 — security fix (fictional advisory LAB-ADV-2026-001)

- The upload endpoint `PUT /cms/plugins/media/upload` now requires the editor key
  (`Authorization: Bearer ...`); missing or wrong keys get `401`.
- File names are limited to `[A-Za-z0-9][A-Za-z0-9_-]{0,63}` plus one of
  `.png` `.jpg` `.jpeg` `.gif` `.pdf`. Path separators, `..` and absolute paths are rejected (`400`).
- The first bytes of the file must match the extension (`400 media_type_mismatch`).

## 1.0.3

- Media upload for site editors.
