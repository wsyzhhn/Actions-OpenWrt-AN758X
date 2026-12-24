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

# Find only the LuCI core copies installed by feeds/package trees.
find_one() {
  local suffix="$1" f
  while IFS= read -r f; do
    [ -n "$f" ] && { printf '%s\n' "$f"; return 0; }
  done < <(find -L feeds package -type f -path "*/$suffix" 2>/dev/null | sort -u)
  return 1
}

UTIL="$(find_one 'luci-lib-base/luasrc/util.lua' || true)"
UTILDOC="$(find_one 'luci-lib-base/luasrc/util.luadoc' || true)"
WEBADMIN="$(find_one 'luci-compat/luasrc/tools/webadmin.lua' || true)"

python3 - "$UTIL" "$UTILDOC" "$WEBADMIN" <<'PY'
import pathlib, re, sys

util, doc, webadmin = [pathlib.Path(p) if p else None for p in sys.argv[1:]]
errors = []

if util and util.is_file():
    s = util.read_text()
    old = """\t\t-- storage sizes
\t\tkb  = 1024,
\t\tmb  = 1024 * 1024,
\t\tgb  = 1024 * 1024 * 1024,

\t\t-- storage sizes (si)
\t\tkib = 1000,
\t\tmib = 1000 * 1000,
\t\tgib = 1000 * 1000 * 1000"""
    new = """\t\t-- storage sizes (SI, decimal)
\t\tkb  = 1000,
\t\tmb  = 1000 * 1000,
\t\tgb  = 1000 * 1000 * 1000,

\t\t-- storage sizes (IEC, binary)
\t\tkib = 1024,
\t\tmib = 1024 * 1024,
\t\tgib = 1024 * 1024 * 1024"""
    if old in s:
        s = s.replace(old, new, 1)
        util.write_text(s)
        print("FIXED", util)
    elif new in s:
        print("OK", util)
    else:
        errors.append(f"Unrecognized parse_units map: {util}")

if doc and doc.is_file():
    s = doc.read_text()
    old = ''' o "kb"  - one kilobyte (1024)
 o "mb"\t- one megabyte (1024*1024)
 o "gb"\t- one gigabyte (1024*1024*1024)
 o "kib" - one si kilobyte (1000)
 o "mib"\t- one si megabyte (1000*1000)
 o "gib"\t- one si gigabyte (1000*1000*1000)'''
    new = ''' o "kb"  - one kilobyte (1000)
 o "mb"\t- one megabyte (1000*1000)
 o "gb"\t- one gigabyte (1000*1000*1000)
 o "kib" - one kibibyte (1024)
 o "mib"\t- one mebibyte (1024*1024)
 o "gib"\t- one gibibyte (1024*1024*1024)'''
    if old in s:
        doc.write_text(s.replace(old, new, 1))
        print("FIXED", doc)
    elif new in s:
        print("OK", doc)
    else:
        errors.append(f"Unrecognized parse_units documentation: {doc}")

if webadmin and webadmin.is_file():
    s = webadmin.read_text()
    old = '''local suff = {"B", "KB", "MB", "GB", "TB"}
\tfor i=1, 5 do
\t\tif byte > 1024 and i < 5 then
\t\t\tbyte = byte / 1024'''
    new = '''local suff = {"B", "KiB", "MiB", "GiB", "TiB"}
\tfor i=1, 5 do
\t\tif byte >= 1024 and i < 5 then
\t\t\tbyte = byte / 1024'''
    if old in s:
        webadmin.write_text(s.replace(old, new, 1))
        print("FIXED", webadmin)
    elif new in s:
        print("OK", webadmin)
    else:
        errors.append(f"Unrecognized byte_format implementation: {webadmin}")

if errors:
    for e in errors:
        print("::error::" + e)
    sys.exit(1)

if not util and not webadmin:
    print("::error::LuCI core util.lua / webadmin.lua not found in feeds or package")
    sys.exit(1)
PY

# Verify the formatter contract and audit remaining explicit byte-format patterns.
# LuCI's %m formatter appends 'i' exactly when the divisor is 1024; do not
# rewrite all 1024 values to 1000 because that would silently change semantics.
if [ -n "$UTIL" ]; then
  grep -qE 'kb[[:space:]]*=[[:space:]]*1000' "$UTIL"
  grep -qE 'kib[[:space:]]*=[[:space:]]*1024' "$UTIL"
fi
if [ -n "$WEBADMIN" ]; then
  grep -q 'KiB.*MiB.*GiB.*TiB' "$WEBADMIN"
fi

echo "--- LuCI 字节格式调用点（供构建日志审计）---"
grep -RInE '%(1000|1024)(\.[0-9]+)?mB|KiB|MiB|GiB|TiB|byte_format' feeds/luci feeds package 2>/dev/null | head -n 160 || true
echo "✅ SI / IEC 核心映射检查通过；未对 1024 格式化调用做机械替换"
