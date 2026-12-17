#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
#
set -euo pipefail

PONWRT_DIR="${PONWRT_DIR:-.}"

OLD_FIX="popen('top -n1"
NEW_FIX="popen('sh /sbin/cpuusage')"
NEW_CALL="${NEW_FIX};"

if ! cd "$PONWRT_DIR" 2>/dev/null; then
	echo "::error::PONWRT_DIR 无效（$PONWRT_DIR）"
	exit 1
fi

echo "=========================================="
echo "概览页 CPU 使用率行：改指 /sbin/cpuusage"
echo "=========================================="

if [ ! -f files/sbin/cpuusage ]; then
	echo "::error::files/sbin/cpuusage 不存在；检查 workflow 的 files overlay 合并步骤"
	exit 1
fi
echo "✅ 数据源: files/sbin/cpuusage  ->  /sbin/cpuusage"

TARGETS=()
while IFS= read -r f; do
	[ -n "$f" ] && TARGETS+=("$f")
done < <(find -L feeds package -type f -path '*rpcd/ucode/luci' 2>/dev/null | sort)

if [ "${#TARGETS[@]}" -eq 0 ]; then
	echo "::error::feeds/ 和 package/ 下均找不到 rpcd/ucode/luci；无法安全修改概览页 CPU RPC"
	exit 1
fi

patched=0

for f in "${TARGETS[@]}"; do

	if ! grep -q 'getCPUUsage' "$f" 2>/dev/null; then
		echo "  -  跳过（无 getCPUUsage）: $f"
		continue
	fi

	if grep -qF "$NEW_FIX" "$f"; then
		echo "  =  已是目标状态，跳过: $f"
		patched=$((patched + 1))
		continue
	fi

	if ! grep -qF "$OLD_FIX" "$f"; then
		echo "::error::$f 里有 getCPUUsage，但没有预期的 top 命令行；拒绝静默跳过"
		exit 1
	fi

	echo "  目标: $f"
	echo "  修改前: $(grep -m1 -nF "$OLD_FIX" "$f" | sed 's/^[[:space:]]*//')"

	sed -i "s@popen('top -n1[^;]*;@${NEW_CALL}@" "$f"

	if grep -qF "$NEW_FIX" "$f"; then
		echo "  修改后: $(grep -m1 -nF "$NEW_FIX" "$f" | sed 's/^[[:space:]]*//')"
		echo "  ✅ 已改指"
		patched=$((patched + 1))
	else
		echo "::error::替换没有生效: $f"
		exit 1
	fi
done

if [ "$patched" -eq 0 ]; then
	echo "::error::没有任何 LuCI RPC 目标被修补，拒绝生成 CPU 显示未修复的固件"
	exit 1
fi

echo "------------------------------------------"
echo "共处理 $patched 处；概览页「CPU 使用率（%）」将显示："
echo "  USR: x% SYS: y% · C0 u%/s% C1 u%/s% ..."
echo "------------------------------------------"
echo "🎉 patch-luci-cpuusage.sh 执行完毕"

exit 0
