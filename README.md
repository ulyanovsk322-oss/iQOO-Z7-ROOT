# 提权助手（RootHelper）项目总结

> 把 dsh-go 插件能力独立成安卓 App 的项目：iQOO Z7 本地提权、KSU 越狱模式、Shizuku 无线调试提权。

## 一、项目简介

- 项目名称：提权助手（RootHelper），包名 `com.dsh.roothelper`。
- 目标设备：iQOO Z7（V2270A），OriginOS 4 / Android 14，内核 `5.4.281-qgki-gac6c36982390`。
- 核心原理：利用内核漏洞 CVE-2026-43499（GhostLock，gl281）在设备本地获取 root，启动本地 root 通道 rsh（`127.0.0.1:4444`），再按需加载 KernelSU 模块（`ksu_one.ko`）与 SELinux 策略。
- 起源：从 dsh-go 原生插件 `local-root-now`（状态条 + 胶囊 + 面板）演进为独立 APK，并加入 Shizuku 无线调试授权提权，不再依赖电脑。
- 声明：**DSH 制作 · 完全免费 · 禁止二改 · 严禁任何商业行为**。
- 详细记录：`/sdcard/ghostlock-handoff/HANDOFF.md` 第 13–23 节。

## 二、技术架构

### 2.1 提权链路

1. **root 通道在线**：直接使用 root 通道。
2. **离线先试 su**：通过 KernelSU 的 su 执行 Bootstrap 脚本（拷贝 rsh 到 `/data/local/tmp` 并 setsid 启动）。
3. **仍离线且 Shizuku 可用并已授权**：用 Shizuku（uid 2000，等同无线调试 adb shell）执行——按当前「内核偏移」选择拷贝内置 `gl281_14` 或 `gl281_15`（落盘为 `gl281`）及 `rsh`、`root_payload.sh` 到 `/data/local/tmp`，setsid 运行 gl281（可按自定义核心 taskset 绑核），等待 `/data/local/tmp/root_ok` 生成，root_payload 执行 `rsh 4444`。
4. **都失败**：提示用户启动 Shizuku 或用 DSH/电脑重新提权。

### 2.2 模块结构

| 文件 | 作用 |
|---|---|
| `MainActivity.java` | UI 与全部流程控制 |
| `RootChannel.java` | root 通道客户端（AUTH token 握手、probe、exec） |
| `Su.java` | 调 su 执行命令 |
| `Bootstrap.java` | su 启动 rsh 的脚本 |
| `Ksu.java` | 拷贝 KSU 载荷、加载模块、检测模块、重启管理器 |
| `ShizukuShell.java` | Shizuku 授权与命令执行 |
| `Trace.java` | 崩溃追踪日志（fsync 落盘） |

### 2.3 通道与安全

- rsh 监听 `127.0.0.1:4444`，先 AUTH token 握手才允许执行命令，防止端口扫描直接拿 root。
- Shizuku 集成：内嵌 Shizuku API 13.0（api / provider / shared / aidl 四个 AAR），`ShizukuProvider` authority 为 `com.dsh.roothelper.shizuku`，声明权限 `moe.shizuku.manager.permission.API_V23`。
- 内嵌资源：`assets/bin/{gl281_14,gl281_15,rsh,root_payload.sh}`、`assets/ksu/{ksu_one.ko,t41.sh,ksuadmin,assu}`、`assets/fix/{add_ksu,selinux_inject.sh}`。

## 三、App 功能

- **状态卡**：root 通道、提权方式、KSU 模块、rsh 进程、Shizuku、SELinux、gl281 核心、内核偏移，每 15 秒刷新。
- **一键提权**：自动按链路尝试；失败时给出原因与指引。
- **打开 App 自动恢复**：默认开启，启动时若通道离线自动尝试一次。
- **越狱模式**：二次确认后执行——拷贝 KSU 文件 → 加载 `ksu_one.ko` → 注入 SELinux 策略（生成 `u:r:ksu:s0`）→ 重启 KernelSU 管理器并验证 su。
- **验证**：显示 uid、getenforce、kernelsu 模块状态、uptime。
- **刷新 / 清理 / 清屏**：清理删除 `/data/local/tmp` 的 gl281、rsh 副本、root_payload.sh、root_ok、exp.log、ksu 文件等（不 kill 运行中 rsh，模块已加载需重启才消失）；长按清屏复制日志。
- **SELinux 模式**：点状态行切换——全局宽松（setenforce 0）、全局严格（setenforce 1）、仅 ksu 宽松（注入策略，全局保持 Enforcing）。
- **gl281 绑核**：输入自定义核心列表（如 `0-3,7`），内部转 taskset 位掩码；无 taskset 自动跳过；保存到 `gl281_cores`，日志记录 `Cpus_allowed_list`。
- **内核偏移**：内置两套 gl281 偏移并默认自带——「14 全量包」（PD2270C_A_14.1.10.0.W10.V000L1 / 5.4.281-qgki-gac6c36982390，`gl281_14`）与「15 最新版」（PD2270C_A_15.2.10.0.W10.V000L1 / 5.4.281-qgki-g78438d68463e，`gl281_15`）。未手动选择时按当前 `os.version` 自动匹配；点状态卡「内核偏移」可切换并保存到 `kernel_profile`，选择会显示详细符号偏移；执行 Shizuku 提权时按选择拷贝对应 gl281，若与设备内核不一致会告警。
- **崩溃追踪**：关键步骤 fsync 写入 `/sdcard/Android/data/com.dsh.roothelper/files/trace.log`；下次启动回显上次最后动作。
- **关于/声明**：界面中部新增醒目声明卡片与底部常驻「DSH 制作 · 完全免费 · 禁止二改 · 严禁任何商业行为」，点击查看说明与追踪日志路径；关于弹窗标题动态读取版本号。

## 四、版本演进

| 版本 | 日期 | 主要更新 |
|---|---|---|
| v1.0 | 11-14 | 独立 App 首个版本：状态卡、一键提权（su → Shizuku/gl281）、越狱模式、验证/刷新/清屏、自动恢复、日志 |
| v1.1 | 11-14 | 将 KSU 载荷（ksu_one.ko/t41.sh/ksuadmin/assu）打进 assets，不再依赖 /sdcard 路径 |
| v1.2 | 11-14 | 界面底部添加「DSH 制作 · 完全免费 · 禁止二改商用」声明与关于弹窗，启动日志打印声明 |
| v1.3 | 11-14 | 日志去除 ANSI 颜色码；识别 `SELinux state leak failed` / KASLR 并提前提示机型或内核不匹配；记录运行环境；长按「清屏」复制日志；关于页注明适配范围 |
| v1.4 | 11-14 | 集成 SELinux 策略注入（fix/add_ksu + selinux_inject.sh），越狱模式注入 `u:r:ksu:s0` 并保持 Enforcing |
| v1.5 | 11-14 | 新增崩溃追踪 Trace（fsync），启动回显「上次重启前的最后动作」；APP_START 动态读取版本号 |
| v1.6 | 11-15 | 设备侧禁用 `zygisksu` / `zygisk_lsposed`；越狱模式二次确认（提示软重启风险等）；新增「清理」按钮 |
| v1.7 | 11-15 | 状态卡新增 SELinux 行与三模式切换（全局宽松 / 全局严格 / 仅 ksu 宽松） |
| v1.8 | 11-27 | 状态卡新增「gl281 核心」自定义绑核（taskset 位掩码，支持 `0-3,7` 等格式） |
| v2.0 | 12-17 | 版本号升至 2.0（versionCode 11）；新增免费声明卡片，页脚/启动日志/关于弹窗着重声明「完全免费 · 禁止二改 · 严禁任何商业行为」；关于弹窗标题动态读取版本号；状态卡新增「内核偏移」行，默认自带并可切换 14 全量包（gl281_14）与 15 最新版（gl281_15）两套内核偏移 |

## 五、已知限制与风险

1. **仅适配 iQOO Z7 + 内核 5.4.281**：内置 14 全量包（`OFF_SELINUX_STATE=0x2a98000`、`OFF_SEL_READ_ENFORCE=0x729924` 等）与 15 最新版（`OFF_SELINUX_STATE=0x2a99000`、`OFF_SEL_READ_ENFORCE=0x72dde8` 等）两套偏移，可在 App 内切换；其他机型/内核会停在 `SELinux state leak failed` / `KASLR leak failed`。15 最新版偏移由安装包 boot.img/vmlinux 静态计算，`STAMP_VREG_OFF` 尚未在 15 系统真机实测。
2. **模块不可 rmmod**：KSU 模块直接 hook `sys_call_table`，并发命中或卸载可能 panic → 内核硬重启；换模块只能重启手机。
3. **禁止 KSU 软重启**：late-load + 手动 insmod 下，软重启只重启框架、保留旧内核模块与 Zygisk 挂载状态，可能卡死/黑屏，需长按电源或扣电池硬复位。
4. **不跨重启**：KSU 模块、rsh 通道、Shizuku 服务、SELinux 注入/全局宽松、sulogd 均不持久；重启后需重新启动 Shizuku → App 一键提权 →（可选）越狱模式。
5. **Shizuku 每次重启必须手动用无线调试启动**；App 中 Shizuku 不可用时点击状态行会打开 Shizuku App。
6. **KSU 管理器可能转圈**：ksud 非常驻（由内核按需 bootstrap），超级用户页依赖常驻服务；加载模块后建议加入后台白名单；SELinux 全局 Enforcing 时需对应注入/放宽。
7. **曾出现自动重启**（11-14 23:02/23:04/23:06，bootreason HARD_RESET/PS_HOLD）与开不了机，推测与策略注入/模块及软重启相关；无 pstore/ramoops 日志无法确认 panic 栈；v1.5 起的 trace 可辅助定位。
8. **Zygisk 模块已禁用**：`zygisksu`、`zygisk_lsposed` 已写入 disable 标记（11-15），减少框架重启崩溃。
9. **SELinux 策略注入方式**：用户态 libsepol 改写运行中策略（读 `/sys/fs/selinux/policy`，添加 `ksu`/`ksu_file` 类型、ksu+shell permissive，再写回 `/sys/fs/selinux/load`）；模块 skiprules=1 时 su 只在 `shell:s0`。
10. **免责**：仅限本人设备使用，风险自负；完全免费，禁止二改，严禁任何商业行为。

## 六、构建与产物

- 环境：JDK 17、Android SDK platform 34、build-tools 34（d8/apksigner）、Termux 版 aapt2、apt 的 `/usr/bin/zipalign`、python3。
- 命令：`cd /root/workspace/roothelper && bash build.sh`（步骤：aapt2 编译/链接 → javac → d8（含 Shizuku 四个 jar）→ 注入 dex → zipalign → apksigner（debug.keystore））。
- gl281：`gl281_14` 沿用旧版静态二进制（源 `/root/workspace/port/ghostlock54_v281.c`）；`gl281_15` 由 `/root/workspace/port/ghostlock54_v281_15.c` 用 `aarch64-linux-gnu-gcc -O2 -pthread -static` 编译。
- 源码：`/root/workspace/roothelper/src/com/dsh/roothelper/`
- 资源：`assets/`、`res/`、`libs/`（Shizuku 13.0 AAR 解压出的 classes.jar）
- APK：`/sdcard/Download/roothelper.apk`、`/sdcard/Download/DSH-Go/roothelper.apk`（v2.0，versionCode 11，MD5 `06a2ff81c28764350cb5450c8bf190c7`，debug 签名，已覆盖安装到手机）。
- 安装：覆盖安装即可（同包名同签名保留数据与 Shizuku 授权）；vivo 可能需账号密码确认；建议亮屏确认安装。

## 七、使用流程

1. 首次：启动 Shizuku（无线调试或 adb 启动 libshizuku.so）→ 打开提权助手 → 点 Shizuku 行授权「始终允许」。
2. 提权：点「一键提权」（离线时自动按 su → Shizuku/gl281 尝试；开启自动恢复则打开 App 自动尝试）。
3. 越狱模式：确认弹窗后加载 KSU 模块并注入策略；加载后不要用 KSU 软重启。
4. SELinux：点状态卡 SELinux 行切换模式。
5. 绑核：点「gl281 核心」行输入核心列表保存，下次启动 gl281 时生效。
5.1 内核偏移：点状态卡「内核偏移」行，在「14 全量包 / 15 最新版」间切换并保存；需与当前系统内核版本对应，默认按当前内核自动匹配。
6. 清理：点「清理」清除 `/data/local/tmp` 残留（需要 root 通道）。
7. 重启后恢复：正常重启 → 启动 Shizuku → 打开 App（自动恢复或点一键提权）→ 需要 su 再点越狱模式 → 按需设置 SELinux 模式。

## 八、文件索引

- `HANDOFF.md`（`/sdcard/ghostlock-handoff/HANDOFF.md`）：第 13–23 节记录插件、Root 管理器、独立 App、策略注入修复、v1.5–v1.8 更新与实测。
- 旧插件 `local-root-now`：`/root/.dsh/dsh-go/plugins/local-root-now`（与 App 共用 root 通道）。
- Root 管理器 App（`com.dsh.rootmgr`）：提供 su 启动 rsh / Binder root API（白名单）。
