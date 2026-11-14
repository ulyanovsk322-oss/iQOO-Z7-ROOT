# KernelSU 越狱模式（late-load）— iQOO Z7 / PD2270 / 5.4.281

状态：**可用**。管理器显示「工作中 [越狱模式]」，`su` 可提权到 `uid=0`，管理器的「超级用户」列表正常显示并可授权 app。
重启后需重新执行一次（越狱模式天然只作用于当前启动会话）。

## 一键使用

```powershell
cd C:\Users\1\Desktop\ghostlock-handoff
pwsh -NoProfile -ExecutionPolicy Bypass -File pc\ksu_now.ps1 -Reboot
```

- `-Reboot`：先重启到干净状态（推荐，exploit 遗留状态每次开机都要重来）。
- 不带 `-Reboot`：假设设备已开机，脚本只做「拿 root 通道 → insmod → 重启管理器」。
- 验证输出应为：`uid=0(root) gid=0(root) groups=0(root) context=u:r:shell:s0`。

脚本做的事：
1. 若 rsh 根通道（127.0.0.1:4444）不通，先跑 `pc\root_now.ps1`（gl281 + rsh）。
2. push `ksu_one.ko`、`t41.sh`、`ksuadmin`、`assu`，`sync` 后通过根通道执行 `t41.sh`。
3. `t41.sh` = `echo 0 > kptr_restrict` + 取 `kallsyms_lookup_name` + `insmod ksu_one.ko kln=0x.. level=3 permissive=1 skiprules=1 allow_shell=1`。
4. `am force-stop / am start` 重启 KernelSU 管理器。

## 命令行管理授权（管理器 UI 之外的备用通道）

```sh
su -c '/data/local/tmp/ksuadmin list'             # 列出已授权 uid
su -c '/data/local/tmp/ksuadmin grant 10123'      # 授权某个 app uid
su -c '/data/local/tmp/ksuadmin revoke 10123'     # 取消授权
su -c '/data/local/tmp/ksuadmin get 10123'        # 查看该 uid 的 profile
```

- `ksuadmin` 源码 `wsl\ksuadmin.c`（freestanding aarch64，无 libc），产物 `ksuadmin`。
- 原理：stat `/data/data/me.weishu.kernelsu` 拿到管理器 appid → `setgid`+`setresuid` 到该 appid（触发 KSU 的 setresuid hook 装驱动 fd）→ 在该 fd 上跑 `KSU_IOCTL_SET_APP_PROFILE` / `GET_APP_PROFILE` / `NEW_GET_ALLOW_LIST`。
- **授权不跨重启**：late-load 的 allowlist 只在本次会话的内核内存里，重启后需重新 grant（管理器 UI 里点开关，或上面这条命令）。

## 构建来源

- 源码：`https://github.com/54gay/ghostlock54-OPPO-Reno7-5G`（kernelsu 目录，5.4 移植树），本地副本 `ghostlock54\...\kernelsu`，工作副本在 WSL `/tmp/ksu_src`。
- 内核头：设备 `/sys/kernel/kheaders.tar.xz`（已 pull 为 `kheaders.tar.xz`），配 kernel.org 5.4.281 + 设备 `.config`。
- 构建：`wsl\build8.sh`（clang-18 + CFI/SCS flags，**单步链接**，产物拷到 `ksu_one.ko`）。
  - CFI：`-fsanitize=cfi -fsanitize-cfi-cross-dso -fno-sanitize-cfi-canonical-jump-tables -flto=thin -fsplit-lto-unit -fvisibility=default`
  - SCS：`-fsanitize=shadow-call-stack -ffixed-x18`
  - 栈保护：`-mstack-protector-guard=sysreg -mstack-protector-guard-reg=sp_el0 -mstack-protector-guard-offset=1688`（1688 来自本机 kheaders 的 `TSK_STACK_CANARY`）
- 源码补丁脚本（build8.sh 里依次执行）：`patch_su5.py`（sucompat 直调真实 execveat）、`patch_domain.py`（SELinux 回退顺序，见根因 4）。

## 已修的四个根因（换内核/换版本时注意）

1. **模块必须带 CFI + SCS 插桩**：内核 `CONFIG_CFI_CLANG=y`，未插桩模块 insmod 即静默重启（无 oops，看门狗）。
2. **不能两段链接**：make 生成的中间 `kernelsu.o` 与 LTO 最终链接都会产出 `__cfi_check`，重复定义导致加载即崩。改为把全部 `.o` 一次 `ld.lld -r` 链接。
3. **sys_call_table 里放的是 `.cfi_jt` 跳板**：sucompat 收尾要用原始 execveat 执行 ksud，直接调表项会在 `__cfi_check` 里 oops（`ldr x9,[x0,#0x848]`，x0=8）。改为用 kallsyms 解析 `__arm64_sys_execveat` 真实入口再调（`wsl/patch_su5.py`）。
4. **vivo 的 servicemanager 按 SELinux 域过滤服务查询**：uid 0 但域为 `u:r:su:s0` 的进程 `service list` 只有 1 个服务（`service check package` → not found），于是 libsu 的 `app_process` 拿不到 PackageManager（`createPackageContextAsUser` → NPE → 进程 exit 1），管理器的「超级用户」列表永远转圈。根通道（`u:r:shell:s0`）能看到 327 个服务。修法：`wsl/patch_domain.py` 把 `setup_selinux()` 的回退顺序改成 `u:r:ksu:s0` → **`u:r:shell:s0`** → `u:r:su:s0`（本机没有 ksu 域，因为策略未注入）。修完后 su 的 context 是 `u:r:shell:s0`，管理器列表恢复正常。

## 已知限制

- **SELinux 策略未注入**（`skiprules=1`）。设备本身是 permissive，所以不影响使用。
  - 未注入的原因：本机 `security/selinux` 内部结构体布局与 vanilla 5.4.281 不一致，`policydb_read` 读出 `policyvers=0` 后崩。要修需拿到设备 SELinux 内部头文件。
  - 副作用：su 只能用 `u:r:shell:s0`（见根因 4），没有 `u:r:ksu:s0`。
- **授权不跨重启**（见上）。
- 模块**不能 rmmod**（sys_call_table 直钩并发命中会 panic），换模块只能重启。
- 越狱模式仅当前启动会话有效；重启后必须重跑一键脚本。

