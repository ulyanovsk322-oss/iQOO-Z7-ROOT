#!/system/bin/sh
# 给 late-load KernelSU 模块注入 SELinux 策略（生成 u:r:ksu:s0），并把全局切到 Enforcing。
# 用法：sh selinux_inject.sh [add_ksu 路径]（以 root 执行）
TMP=/data/local/tmp
SRC="$1"
[ -n "$SRC" ] || SRC=/sdcard/ghostlock-handoff/bin/add_ksu

if [ ! -x "$TMP/add_ksu" ]; then
  cp "$SRC" "$TMP/add_ksu" || { echo "缺少 add_ksu：$SRC"; exit 1; }
  chmod 755 "$TMP/add_ksu"
fi

dd if=/sys/fs/selinux/policy of="$TMP/policy_cur.bin" 2>/dev/null || { echo "读取当前策略失败"; exit 2; }
"$TMP/add_ksu" "$TMP/policy_cur.bin" "$TMP/policy_ksu2.bin" || { echo "策略生成失败"; exit 3; }
SIZE=$(wc -c < "$TMP/policy_ksu2.bin" | tr -d ' ')
dd if="$TMP/policy_ksu2.bin" of=/sys/fs/selinux/load bs=$SIZE count=1 2>/dev/null || { echo "策略加载失败"; exit 4; }
echo 1 > /sys/fs/selinux/enforce || { echo "切换 Enforcing 失败"; exit 5; }
echo "selinux inject ok: size=$SIZE enforce=$(cat /sys/fs/selinux/enforce)"
