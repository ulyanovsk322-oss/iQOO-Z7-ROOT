# ADB 命令清单（KSU 越狱模式 · iQOO Z7 / PD2270）

工作目录：`C:\Users\1\Desktop\ghostlock-handoff`（下列命令都在此目录执行，pwsh）
设备序列号：`10AD7T01TR0021Y`

## 0. 状态检查（先看这三条）
```powershell
adb devices                                   # 设备在线
adb shell 'grep kernelsu /proc/modules'       # 空=未加载；有行=模块 Live
adb shell "/system/bin/su -c 'id'"            # uid=0(root) ... context=u:r:shell:s0
```
SELinux：`adb shell getenforce`（exploit 后为 Permissive，重启后回到 Enforcing）

## 1. 只拿 root 通道（不加载 KSU，最快）
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\pc\root_now.ps1
python tools\root_cmd.py "id; getenforce"       # 单条 root 命令
python tools\root_cmd.py "sh /data/local/tmp/x.sh"
```
重启手机后 root 必定丢失，重跑 `root_now.ps1` 即可（约 20-40 秒）。

## 2. 加载 KSU 越狱模式（在已有 root 通道基础上）
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\pc\ksu_now.ps1            # 不重启，直接加载
powershell -NoProfile -ExecutionPolicy Bypass -File .\pc\ksu_now.ps1 -Reboot    # 先重启再全流程
```
脚本做的事：确认 root 通道 → 推 `ksu_one.ko` + `t41.sh` → insmod（`level=3 permissive=1 skiprules=1 allow_shell=1`）→ 重启管理器 → 验证 su。
加载成功判据：`kernelsu 245760 1 - Live 0x...(O)` 且 `su -c id` 输出 uid=0。

## 3. 使用 su
```powershell
adb shell "/system/bin/su -c 'id'"
adb shell "/system/bin/su -c 'cat /proc/self/attr/current'"   # u:r:shell:s0
adb shell "/system/bin/su -v"                                 # 3.3.1:KernelSU
adb shell "su -c 'ls /data/adb/ksu/bin'"                       # ksud / busybox / resetprop / bootctl
```
注意：未加载模块时 `su` 报 `inaccessible or not found`；`su -c` 里的命令建议写绝对路径（`/system/bin/id`），因为 KSU 逃逸后的环境没有 PATH。

## 4. 授权管理（ksuadmin，写 App Profile）
```powershell
adb shell "su -c '/data/local/tmp/ksuadmin list'"                 # allowed uids (N + 列表
adb shell "su -c '/data/local/tmp/ksuadmin get <uid>'"
adb shell "su -c '/data/local/tmp/ksuadmin grant <uid>'"           # 允许该 uid 拿 root
adb shell "su -c '/data/local/tmp/ksuadmin grant <uid> u:r:shell:s0"
adb shell "su -c '/data/local/tmp/ksuadmin revoke <uid>'"
```
等价操作：管理器 App →「超级用户」→ 点 App 打开开关。
授权会写入 `/data/adb/ksu/.allowlist`，**跨重启有效**（实测重启后 list 仍能看到之前 grant 的 uid）。

## 5. 验证「某个 app uid 能拿 root」
```powershell
adb shell "su -c '/data/local/tmp/ksuadmin grant 10123'"
adb shell "su -c '/data/local/tmp/uidrun 10123 /system/bin/su -c /system/bin/id'"
# → uid=0(root) gid=0(root) groups=0(root) context=u:r:shell:s0
adb shell "su -c '/data/local/tmp/ksuadmin revoke 10123'"
adb shell "su -c '/data/local/tmp/uidrun 10123 /system/bin/su -c /system/bin/id'"
# → exec=-2（未授权时 /system/bin/su 在该 uid 命名空间里不存在，符合预期）
```

## 6. 管理器 UI
```powershell
adb shell 'am force-stop me.weishu.kernelsu; am start -n me.weishu.kernelsu/.ui.MainActivity'
adb shell 'input tap 460 2280'      # 超级用户 tab（主页 140 / 模块 780 / 设置 1015，y≈2280）
adb shell 'screencap -p /sdcard/s.png'; adb pull /sdcard/s.png .
```
首页应显示「工作中 [越狱模式] 版本 32680-5」。

## 7. 日志与排障
```powershell
adb shell "su -c 'dmesg'" | Select-String -Pattern 'kernelsu|ksu54|Crowning'
adb logcat -d -s KsuCli
adb shell 'cat /data/local/tmp/ksudbg.log'        # 模块 init 打点日志（root）
adb shell 'cat /proc/modules | findstr kernelsu'
```

## 8. 铁律 / 已知限制
- **不要 `rmmod kernelsu`，不要 kill gl281/rsh**：前者会让直钩的 sys_call_table 命中已释放内存直接 panic，后者会让内核 panic。恢复干净状态的唯一方式 = `adb reboot`。
- 每次重启：`root_now.ps1` 重新提权（SELinux 回到 Enforcing，exploit 会再设 Permissive）。
- KSU 模块本身不持久：重启后要重跑 `ksu_now.ps1`。
- SELinux 策略未注入（`skiprules=1`），所以 su 域是 `u:r:shell:s0` 而不是 `u:r:ksu:s0`；这反而是让管理器「超级用户」列表能刷出来的前提（vivo servicemanager 按域过滤服务）。
- 授权落在 `/data/adb/ksu/.allowlist`，跨重启有效；但模块本身要重启后重新加载。
## 9. 纯手机操作（Termux，不接电脑）

### 已验证（2026-11-07 17:40 实机重启后跑通，身份为 shell 域）
重启后**完全不用 PC 脚本**，仅用设备端二进制即可：
```sh
cd /data/local/tmp
setsid ./gl281 </dev/null >$HOME/exp.log 2>&1 &     # 等 ~8-30 秒
# 看到 rsh listening on 127.0.0.1:4444 uid=0 即成功
printf 'sh /data/local/tmp/t41.sh\necho __EOF__\n' | nc 127.0.0.1 4444
# → RC=0，kernelsu 245760 0 - Live ... (O)
su -c id                                            # uid=0(root) context=u:r:shell:s0
```
实测输出（重启后）：`boot=1 enforce=Enforcing` → gl281 → `root_ok` → nc 加载 t41.sh → `RC=0` / `kernelsu ... Live` → `uid=0(root)`。

### Termux 直接跑的限制（已查清，未实机验证）
- Termux 的 uid = **10317**，已在 KSU 白名单；它**能**读 `/data/local/tmp/root_ok`、**能**执行 `gl281`、**能**读 `ksu_one.ko`（实测 `uidrun 10317` 验证）。
- 但 **`/data/local/tmp` 是 `drwxrwx--x shell shell`，Termux 无法在里面创建/删除文件**：日志要重定向到 `$HOME`，也不要指望 `rm -f root_ok`。
- **最大风险**：Termux 进程的 SELinux 域是 `u:r:untrusted_app_27`，而本机策略里 **没有任何 untrusted_app* 的 `perf_event` allow 规则**（有 perf_event 的只有 dumpstate/gpuservice/init/runas_app/shell/simpleperf/system_server/traced_perf 等），而 gl281 走的就是 perf 泄漏。所以 Termux 里直接跑 gl281 **很可能被拒**——这条路径没有实机验证。

### 推荐：Termux 里用自带 adb 自连（身份 = shell 域，已验证可用）
```sh
pkg install -y android-tools
adb pair 127.0.0.1:<配对端口> <6 位配对码>   # 设置→开发者选项→无线调试→使用配对码配对
adb connect 127.0.0.1:<调试端口>
adb shell 'cd /data/local/tmp; setsid ./gl281 </dev/null >/data/local/tmp/exp.log 2>&1 &'
# 等 10 秒后：
adb shell 'printf "sh /data/local/tmp/t41.sh\necho __EOF__\n" | nc 127.0.0.1 4444'
adb shell "/system/bin/su -c 'id'"
```
因为 adb shell 固定是 `u:r:shell:s0`，这条路和上面验证过的流程等价。

### PowerShell
Termux 原生跑不了 pwsh（官方 linux-arm64 依赖 glibc，Termux 是 bionic）；要用得 `pkg install proot-distro` → `proot-distro install ubuntu` → Ubuntu 内装 powershell。本套流程全是 shell 命令 + 设备二进制，不需要 pwsh。
