
## 19. 2026-11-14 17:17 独立 App「提权助手」（com.dsh.roothelper）

把原来的 dsh-go 插件能力做成独立安卓应用，并加入 Shizuku（无线调试）提权链路。

- 源码：`/root/workspace/roothelper`；APK：`/sdcard/Download/DSH-Go/roothelper.apk`（约 750 KB，debug 签名，v1.0）
- 界面：状态卡（root 通道 / 提权方式 / KSU 模块 / rsh 进程 / Shizuku）、一键提权、越狱模式、验证 / 刷新 / 清屏、打开 App 自动恢复开关、实时日志
- 提权链：root 通道在线则直接用；离线先试 KernelSU 的 su 启动 rsh；仍离线且 Shizuku 在运行并已授权时，用 Shizuku（uid 2000，等同无线调试 adb shell）把内置的 gl281 / rsh / root_payload.sh 拷到 /data/local/tmp 执行 gl281，等待 root_ok 后通道恢复。
- Shizuku 集成：内嵌 Shizuku API 13.0（api / provider / shared / aidl 四个 AAR），manifest 声明 ShizukuProvider（authority `com.dsh.roothelper.shizuku`）与权限 `moe.shizuku.manager.permission.API_V23`。启动 Shizuku 用：
  `adb shell <shizuku apk 同目录>/lib/arm64/libshizuku.so --apk=<base.apk>`
- 实测（17:15–17:17）：点 Shizuku 行 →「始终允许」→ 一键提权走 Shizuku 跑 gl281 成功，root 通道 127.0.0.1:4444 恢复（uid=0、Permissive）；越狱模式加载 kernelsu 模块（/proc/modules 显示 Live，su 可用）；验证返回 uid=0(root)、kernelsu Live。
- 注意：Shizuku 每次手机重启要重新用无线调试启动一次；重启后内核模块会丢，顺序是先起 Shizuku（或电脑/DSH 重新提权），再在 App 里点一键提权。dsh-go 插件 local-root-now 保留，两者共用同一个 root 通道。
- 构建：`cd /root/workspace/roothelper && bash build.sh`（JDK 17；zipalign 用 apt 的 /usr/bin/zipalign；aapt2 用 termux 版；d8 用 build-tools jar）。
- v1.2（2026-11-14 18:41）：把 KSU 四个文件（ksu_one.ko / t41.sh / ksuadmin / assu）也打进 APK（assets/ksu），越狱模式不再依赖 /sdcard 路径；界面底部加「DSH 制作 · 完全免费 · 禁止二改商用」声明（点开有关于弹窗）。APK 同时在 /sdcard/Download/roothelper.apk 和 /sdcard/Download/DSH-Go/roothelper.apk，versionCode=3。
## 20. 2026-11-14 20:10 SELinux 策略注入修复（u:r:ksu:s0，Enforcing）

### 结果
- `su` 拿到 **u:r:ksu:s0**，`getenforce` = **Enforcing**
- root 通道、KSU 模块、App 全部正常
- 验证：`adb shell '/system/bin/su -c "cat /proc/self/attr/current; getenforce"'` -> `u:r:ksu:s0` / `Enforcing`

### 为什么之前注入失败
`KSU-JAILBREAK.md` 已记录：本机 `security/selinux` 内部结构体布局与 vanilla 5.4.281 不一致，
模块的 `security_read_policy -> policydb_read` 读出 `policyvers=0` 后崩；设备 kheaders 里也没有
`security/selinux` 内部头，无法用 vanilla 头重建。所以之前用 `skiprules=1` 跳过。

### 这次的做法（不改模块、不重建）
用 **libsepol（用户态）** 直接改运行中的策略文件，再经 root 通道写回内核：

1. 读 `/sys/fs/selinux/policy`（1356342 字节，policyvers=30）
2. 用 libsepol 解析并追加：
   - 类型 `ksu`（属性 domain / mlstrustedsubject / netdomain / bluetoothdomain）
   - 类型 `ksu_file`（file_type / mlstrustedobject）
   - `ksu` 与 **`shell`** 都设为 permissive
   - 角色 r 关联 ksu
（`shell` 必须 permissive：KSU 的 sucompat 用 `ksu_cred`（shell 域）打开 ksud，Enforcing 下不放行）
3. `policydb_write` 生成新策略（1356505 字节）
4. 经 root 通道 `dd ... of=/sys/fs/selinux/load bs=<size> count=1` 单次写入（只接受整包一次写）
5. `echo 1 > /sys/fs/selinux/enforce`

### 文件
- `/sdcard/ghostlock-handoff/bin/add_ksu`：aarch64 **静态** 工具（读策略 -> 加 ksu 域 -> 写策略）
- `/sdcard/ghostlock-handoff/bin/add_ksu.c`：源码（libsepol，静态链接）
- `/sdcard/ghostlock-handoff/selinux_inject.sh`：一键脚本（root 执行，可重复跑）
- App「提权助手」的「越狱模式」已在加载模块后自动执行该脚本（第 3/4 步）

### 每次开机后的完整顺序
1. 重新提权（无线调试 / Shizuku / 电脑，看当时条件）
2. 加载 KSU 模块（`t41.sh`，仍是 skiprules=1）
3. 执行 `sh /sdcard/ghostlock-handoff/selinux_inject.sh`（App 越狱模式会自动做）
4. `su` 即得 `u:r:ksu:s0`，全局 Enforcing

### 注意
- 注入只存在于内核内存，重启即消失，每次开机要重做第 3 步
- `shell` 域被设为 permissive（root 通道、adb shell 及 KSU 内部凭证依赖它）；`ksu` 域也是 permissive（KernelSU 设计如此）
- 策略加载必须整包一次写入；分块写会 EINVAL（已验证）
- 写入错误数据会被内核拒绝（magic 校验），不会损坏系统；出问题重启即可
- 备份：原始策略在 `/data/local/tmp/policy_now.bin`（重启后失效，但可从 `/sys/fs/selinux/policy` 重新导出）
### 追加（20:11）：App v1.3 已集成
- App 现在自带 ksu_one.ko / t41.sh / ksuadmin / assu（assets），新机/重启后「越狱模式」= 释放模块 -> 加载 -> **自动执行 selinux_inject.sh** -> 重启管理器
- 本次验证用的就是 App v1.3（versionCode 4）+ 设备端脚本，su = u:r:ksu:s0、getenforce = Enforcing
### 追加（20:20）：App v1.4 完全自包含
APK assets 现在包含：
- assets/ksu/：ksu_one.ko、t41.sh、ksuadmin、assu（越狱模块）
- assets/bin/：gl281、rsh、root_payload.sh（提权 payload）
- assets/fix/：add_ksu（静态）、selinux_inject.sh（SELinux 注入）

「越狱模式」流程：释放 KSU -> stage 到 /data/local/tmp -> 加载模块 -> 释放 fix -> 执行注入 -> 重启管理器 -> su 验证。版本 v1.4 / versionCode 5，APK 在 /sdcard/Download/DSH-Go/roothelper.apk。
