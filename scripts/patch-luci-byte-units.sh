#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Keep LuCI byte-unit labels aligned with their actual conversion bases:
#   kB/MB/GB = SI (1000), KiB/MiB/GiB = IEC (1024).
set -euo pipefail

ROOT="${PONWRT_DIR:-.}"
cd "$ROOT"

echo "=========================================="
echo "LuCI 字节单位审计与修正（SI / IEC）"
echo "=========================================="

mapfile -d '' UTILS < <(find -L feeds package -type f -path '*/luci-lib-base/luasrc/util.lua' -print0 2>/dev/null | sort -z)
mapfile -d '' DOCS < <(find -L feeds package -type f -path '*/luci-lib-base/luasrc/util.luadoc' -print0 2>/dev/null | sort -z)
mapfile -d '' WEBADMINS < <(find -L feeds package -type f -path '*/luci-compat/luasrc/tools/webadmin.lua' -print0 2>/dev/null | sort -z)
mapfile -d '' DISKMAN < <(find -L feeds package -type f -path '*/luci-app-diskman/luasrc/model/diskman.lua' -print0 2>/dev/null | sort -z)
mapfile -d '' CBIS < <(find -L feeds package -type f -path '*/luci-base/htdocs/luci-static/resources/cbi.js' -print0 2>/dev/null | sort -z)

python3 - "${UTILS[@]}" --DOCS-- "${DOCS[@]}" --WEBADMINS-- "${WEBADMINS[@]}" --DISKMAN-- "${DISKMAN[@]}" <<'PY'
import pathlib, sys

args = sys.argv[1:]
def take_until(marker):
    global args
    try:
        i = args.index(marker)
    except ValueError:
        raise SystemExit(f"::error::Missing argument marker {marker}")
    values, args = args[:i], args[i + 1:]
    return [pathlib.Path(p) for p in values if p]

utils = take_until("--DOCS--")
docs = take_until("--WEBADMINS--")
webadmins = take_until("--DISKMAN--")
diskman = [pathlib.Path(p) for p in args if p]
errors = []

old_map = """\t\t-- storage sizes
\t\tkb  = 1024,
\t\tmb  = 1024 * 1024,
\t\tgb  = 1024 * 1024 * 1024,

\t\t-- storage sizes (si)
\t\tkib = 1000,
\t\tmib = 1000 * 1000,
\t\tgib = 1000 * 1000 * 1000"""
new_map = """\t\t-- storage sizes (SI, decimal)
\t\tkb  = 1000,
\t\tmb  = 1000 * 1000,
\t\tgb  = 1000 * 1000 * 1000,

\t\t-- storage sizes (IEC, binary)
\t\tkib = 1024,
\t\tmib = 1024 * 1024,
\t\tgib = 1024 * 1024 * 1024"""

for path in utils:
    s = path.read_text()
    old_comment = """--  o "kb"  - one kilobyte (1024)
--  o "mb"\t- one megabyte (1024*1024)
--  o "gb"\t- one gigabyte (1024*1024*1024)
--  o "kib" - one si kilobyte (1000)
--  o "mib"\t- one si megabyte (1000*1000)
--  o "gib"\t- one si gigabyte (1000*1000*1000)"""
    new_comment = """--  o "kb"  - one kilobyte (1000)
--  o "mb"\t- one megabyte (1000*1000)
--  o "gb"\t- one gigabyte (1000*1000*1000)
--  o "kib" - one kibibyte (1024)
--  o "mib"\t- one mebibyte (1024*1024)
--  o "gib"\t- one gibibyte (1024*1024*1024)"""
    if old_comment in s:
        s = s.replace(old_comment, new_comment, 1)
    if old_map in s:
        path.write_text(s.replace(old_map, new_map, 1))
        print("FIXED", path)
    elif new_map in s:
        print("OK", path)
    else:
        errors.append(f"Unrecognized parse_units map: {path}")

old_doc = ''' o "kb"  - one kilobyte (1024)
 o "mb"\t- one megabyte (1024*1024)
 o "gb"\t- one gigabyte (1024*1024*1024)
 o "kib" - one si kilobyte (1000)
 o "mib"\t- one si megabyte (1000*1000)
 o "gib"\t- one si gigabyte (1000*1000*1000)'''
new_doc = ''' o "kb"  - one kilobyte (1000)
 o "mb"\t- one megabyte (1000*1000)
 o "gb"\t- one gigabyte (1000*1000*1000)
 o "kib" - one kibibyte (1024)
 o "mib"\t- one mebibyte (1024*1024)
 o "gib"\t- one gibibyte (1024*1024*1024)'''

for path in docs:
    s = path.read_text()
    if old_doc in s:
        path.write_text(s.replace(old_doc, new_doc, 1))
        print("FIXED", path)
    elif new_doc in s:
        print("OK", path)
    else:
        errors.append(f"Unrecognized parse_units documentation: {path}")

old_byte = '''local suff = {"B", "KB", "MB", "GB", "TB"}
\tfor i=1, 5 do
\t\tif byte > 1024 and i < 5 then
\t\t\tbyte = byte / 1024'''
new_byte = '''local suff = {"B", "KiB", "MiB", "GiB", "TiB"}
\tfor i=1, 5 do
\t\tif byte >= 1024 and i < 5 then
\t\t\tbyte = byte / 1024'''

for path in webadmins + diskman:
    s = path.read_text()
    # Accept the indentation variants used by luci-compat and luci-app-diskman.
    s2 = s.replace('{"B", "KB", "MB", "GB", "TB"}',
                   '{"B", "KiB", "MiB", "GiB", "TiB"}', 1)
    s2 = s2.replace('if byte > 1024 and i < 5 then',
                    'if byte >= 1024 and i < 5 then', 1)
    if s2 != s:
        path.write_text(s2)
        print("FIXED", path)
    elif '{"B", "KiB", "MiB", "GiB", "TiB"}' in s and 'if byte >= 1024 and i < 5 then' in s:
        print("OK", path)
    else:
        errors.append(f"Unrecognized byte_format implementation: {path}")

if not utils:
    errors.append("LuCI luci-lib-base util.lua not found")
if not webadmins:
    print("INFO: luci-compat webadmin.lua not present; legacy compatibility helper not built")

if errors:
    for error in errors:
        print("::error::" + error)
    sys.exit(1)
PY

# LuCI's %m formatter appends 'i' exactly when the divisor is 1024.
# Keep explicit 1024 calls binary; never mass-replace them with 1000.
for f in "${UTILS[@]}"; do
  grep -qE 'kb[[:space:]]*=[[:space:]]*1000' "$f"
  grep -qE 'kib[[:space:]]*=[[:space:]]*1024' "$f"
done
for f in "${WEBADMINS[@]}" "${DISKMAN[@]}"; do
  [ -n "$f" ] || continue
  grep -q 'KiB.*MiB.*GiB.*TiB' "$f"
  grep -q 'byte >= 1024' "$f"
done
if [ "${#CBIS[@]}" -eq 0 ]; then
  echo "::error::LuCI cbi.js formatter not found; cannot verify SI/IEC suffix handling"
  exit 1
fi
for f in "${CBIS[@]}"; do
  grep -q "mf == 1024 ? 'i' : ''" "$f" || {
    echo "::error::Unexpected LuCI byte formatter in $f; refusing to assume IEC suffix behavior"
    exit 1
  }
done

echo "--- LuCI 字节格式调用点（供构建日志审计）---"
grep -RInE '%(1000|1024)(\.[0-9]+)?mB|KiB|MiB|GiB|TiB|byte_format' feeds/luci feeds package 2>/dev/null | head -n 160 || true
echo "✅ SI / IEC 核心映射检查通过；未对 1024 格式化调用做机械替换"
