# Installation

安装生命周期（Blue 主路径）：

```text
LiveCD / installer environment
  ↓
blue -n install HOST DEVICE     # 只读 preflight + 完整安装计划（零 mutation）
blue install HOST DEVICE        # 破坏性确认后一次性完成可启动安装
  ↓
reboot（绝不自动 reboot）
  ↓
installed system（首次正常启动）
  ↓
blue -n firstboot HOST          # 只读：reconfigure 推导 plan
blue firstboot HOST             # 首次启动收敛：reconfigure（system + Home）
   ↓
reboot（启动 firstboot 收敛后的 UKI）
   ↓
blue enroll HOST                # enroll 相位 1：固件 PK/KEK/db
   ↓
reboot（Secure Boot 在此 boot 激活；LUKS 密码人工输入一次）
   ↓
blue enroll HOST                # enroll 相位 2：固件已注册（skip）→ TPM
  ↓
normal operation
```

- `blue install HOST DEVICE` = 从空白/可复用磁盘到「可启动、完整配置、
  已验证」的目标系统（含仓库 checkout 复制到
  `/persist/data-home/<user>/Projects/guix-configs`，首次启动后经现有
  `Projects` bind 显示为 `~/Projects/guix-configs`）；**不包含** TPM final
  enrollment 与固件 PK enrollment（归 `blue enroll`）。
- `blue firstboot HOST` = 首次正常启动后的收敛：只执行 `reconfigure`
  （把 system + Home 收敛到本 checkout）。它不写固件变量或 TPM；成功后
  必须重启，再显式执行 `blue enroll HOST`。
- `blue enroll HOST` = 机器绑定 enrollment，**两个相位、中间隔一次
  reboot**：相位 1（Setup Mode）由 `efi-updatevar` 写固件 db/KEK/PK（写 PK 退出 Setup
  Mode；写前对每个变量先 `chattr -i` 清 efivars immutable 标志——内核
  把非白名单变量一律标记 S_IMMUTABLE，immutable 文件的写打开连 root
  都被拒），exit 0 并要求 reboot——**TPM 在同一轮被跳过**（TPM policy
  必须对「以最终 Secure Boot 状态启动」的那次 boot 密封，SecureBoot
  恒在下次 boot 才置 1）；reboot 后（SecureBoot=1，LUKS 密码人工输入
  一次）再跑一次，固件 detected as enrolled → skip，TPM enrollment
  执行（PolicyPCR sha256:7）→ validate。完成后 `blue enroll` 被 lifecycle
  guard 阻断；policy 变化、`replace`、TPM 重建等恢复场景必须使用下方
  显式 `tools/tpm2-enroll.scm` 入口，不能误走正常生命周期命令。
- HOST 与 DEVICE 均显式：无 fallback、无 hostname/machine-id 自动检测。
- dry-run（`blue -n`）零 mutation、不 sudo、不要求确认。
- privilege handoff 通过 sudo 直接进入 pinned `tools/install-cli.scm`
  / `tools/enroll-cli.scm`，不以 root 重新加载完整 Blue blueprint。
- 完整 validate 成功后，pinned install CLI 自动在 `/root` 工作目录执行
  `herd stop cow-store` 与 `sync`，然后返回 installer shell；不自动
  unmount、poweroff 或 reboot。失败/中止/partial 状态不执行该清理。
- 退出码：`0` 成功；`1` 前置失败（含生命周期已完成，未 mutation）；`2` 部分
  mutation 无法安全自动继续；`3` 用户显式中止。
- resume：已完成的阶段按可观察事实检测并跳过；ambiguous /
  incompatible 部分状态 fail closed（绝不自动重新格式化）。
- lifecycle guard 使用现有持久化事实，不另建可能漂移的 marker：已启动系统
  的 `/persist/system/root-generations/state.scm` 阻断 `blue install`；本机
  PK 已写入（pending-reboot/enrolled）阻断 `blue firstboot`；固件已激活且
  `/persist/system/tpm2/state.scm` 与两侧 sealed artifacts compatible 时
  阻断 `blue enroll`。普通用户无法遍历 root-only `/persist/system` 时，
  guard 用固件已激活 + ESP sealed blob 副本完整作为只读完成佐证；root
  事务仍复核持久化 state 与两侧 artifacts。普通运行和 `blue -n` 都执行
  同一只读 guard。

本文档主体是 Blue 主路径；下方「手动 runbook」是同一流程的底层阶段
细节（专家 / 恢复参考，`blue install` 按此顺序编排），出问题时的手工
入口见 `recovery.md` 与各 tools（disk-install / secrets /
secure-boot-keygen / secure-boot-enroll / tpm2-enroll）。

## 前置

- **实机首次安装前必须在固件 UI 清除 Secure Boot keys、进入 Setup
  Mode**（`SecureBoot=0`, `SetupMode=1`），再启动 LiveCD。install 会生成
  新 key 并用新 `db` 签首次 UKI；若固件仍在 User Mode 且不信任该 key，
   安装结果将无法启动，也就无法执行后续 enrollment。preflight
  因此在任何磁盘 mutation 前 fail closed。仅当 resume 目标已有完整 key
  material，且固件 `PK` 被证明与目标的 `PK.crt` 完全一致时，已 enrolled
  或 pending-reboot 状态才可继续。`vm` host 的固件状态由测试 harness
  管理，刻意不套用这一实机 gate。
- 仓库位于 installer 环境可读位置（如 LiveCD 的 `/root/guix-configs`，
  VM 9p 共享或 clone）。Blue 经 development manifest 提供：
  `guix time-machine -C channels.lock.scm -- shell -m manifests/development.scm -- blue …`。
- 阶段 5（安装 stable identity 与 persistent password hash）必须先于 system init（
  `blue install` 的 secrets 阶段自动保证此顺序；AGENT.md §5）。
- `@persist-var-guix` 在 init 期间刻意不挂载（`mount-at-install? #f`）
  ——init 会删除目标的 /var/guix 重新注册，挂载点删不掉（EBUSY）；
  commit-root 在快照前把内容收进子卷。
- LiveCD 根是内存盘：`blue install` 的 system-init 阶段会自动检测
  `/gnu/store` 在 tmpfs 并先 `herd start cow-store /mnt`（herd 缺失
  即 fail closed）。
## Blue 主路径

```bash
# installer 环境（LiveCD）
guix time-machine -C channels.lock.scm -- \
  shell -m manifests/development.scm -- \
  blue -n install lenovo-legion-y7000p /dev/nvme0n1

guix time-machine -C channels.lock.scm -- \
  shell -m manifests/development.scm -- \
  blue install lenovo-legion-y7000p /dev/nvme0n1

# 关机重启进入已安装系统（安装完成绝不自动 reboot）

cd ~/Projects/guix-configs
blue -n firstboot lenovo-legion-y7000p
blue firstboot lenovo-legion-y7000p  # = reconfigure only

# reboot（Secure Boot 激活；LUKS 密码人工输入一次）

blue enroll lenovo-legion-y7000p     # enroll 相位 2：固件 skip → TPM enrollment
# 之后 policy 变化的 replace / TPM 重建使用显式底层恢复工具
```

`blue install` 的真实阶段（`blue -n install` 打印同一计划；已完成的
阶段自动 skip）：

```text
  preflight        installer 环境检查（root/工具/设备/host policy/UEFI；
                   实机要求 Setup Mode，或 own-PK 已证明的安全 resume）
  disk             GPT + LUKS2 + Btrfs 布局（fresh 才执行；
                   破坏性确认 = 逐字输入完整 DEVICE）
  mounts           resume：打开 LUKS + 重放 mount 步骤
  facts            /mnt/persist/system/facts/host.scm（幂等重写）
  sb-keys          Secure Boot keygen（db.key/db.crt 供 init 期 UKI 签名）
  secrets          stable identity + 用户密码 hash 安装到 /mnt/persist
   sb-keystore      authenticated-update keystore 构建（不写固件）
  system-init      GUIX_CONFIG_FACTS + guix system init → /mnt
  commit-root      @root-template 只读发布 + @root-0（幂等 + 中断恢复）
  repo             仓库 checkout 复制到 /mnt/persist/data-home/<user>/
                   Projects/guix-configs（runbook 阶段 8 机制化；tar 排除
                   vms/*.log + chown -R 归还 USER ownership）
  validate         /mnt 布局 / facts / system generation / ESP artifacts /
                   secrets / commit state / SB key material / repo copy
                   逐项复核
```

repo 阶段语义：检测 = `channels.lock.scm`/`modules`/`tools`/`docs`/
`manifests`/`.git` 全部在位 → complete（skip）；缺失/部分 → 幂等重放
tar 复制（resume 安全）。`.git` 刻意保留——已装系统上用户
`git pull` 更新仓库的入口；install 的 repo 复制只做 bootstrap，后续
更新走正常 git 流程。仓库没有独立 bind：user-persistence 只挂载
`Projects`，checkout 是其中普通子目录。AGENT.md §5 的 ownership
收尾语义在复制时一次性完成，boot 期 activation 只 chown `Projects`
顶层目录。

identity unlock（runbook 阶段 1 的语义已并入 `blue install`）：runtime
与 installed identity 都缺失时，事务前置会交互提示 master password
解锁 stable S（失败 exit 1、未 mutation）。LUKS passphrase 来源：
identity 已就位时走 `luks-recovery.age`（age 解密，不提示密码）；
否则交互两次确认（credential-source 的同一 resolver，绝不静默回退）。

`blue enroll` 的真实阶段（`blue -n enroll` 打印同一计划；部分完成的
阶段可安全 skip/resume，整个 enrollment 完成后命令被阻断）：

```text
  preflight        目标系统环境（/run/current-system、/persist、ESP、
                    TPM 设备、SB keys/keystore、efi-updatevar、facts）
   firmware         Setup Mode 时：显式确认 → 每变量先 chattr -i
                    （清 efivars immutable，否则 open 即 EPERM）→
                    efi-updatevar db/KEK → efi-updatevar PK.auth
                    （写 PK 退出 Setup Mode）
                   （SecureBoot=1 && SetupMode=0 时 skip；
                   PK 已写入但 SecureBoot 待 boot 激活时 skip）
  tpm              SecureBoot 已激活（本 boot）时：absent →
                   tpm2-enroll enroll --luks-secret（幂等自动）；
                   compatible 且固件未达到 final 状态时 skip；incomplete
                   → fail closed。final compatible 状态由 lifecycle guard
                   在事务前阻断。
                   SecureBoot 未激活（固件刚写完、尚未 reboot）时
                   跳过并 exit 0 提示 reboot——TPM 天然是第二阶段
  validate         TPM compatible + firmware 状态 + artifacts 复核
```

固件写入确认：打印当前固件状态、计划操作与回滚/恢复影响，逐字输入
`ENROLL-FIRMWARE` 才继续（其他输入/EOF 一律中止）。TPM enrollment
的底层步骤可恢复且自动执行，不额外确认；正常 `blue enroll` 生命周期
整体完成后不再以“幂等重跑”名义放行。

## 首次启动（blue firstboot）

第一次正常启动时**自动**发生的事情（无需手动步骤）：

- boot readiness 链（persistent-state-ready → account-state-ready →
  interactive-secrets-ready → home-ready → session-infra-ready）完成
  后 login gate 打开——首次 boot 即完整系统；
- **Guix Home 首次投影由官方 `guix-home-service-type` 在 boot 时
  自动激活**（pinned Guix gnu/services/guix.scm：shepherd 以 USER
  身份运行 Home generation 的 `/activate`，provision
  `guix-home-<user>`）。因此仓库派生的用户资源（assets/ 的
  avatar/wallpaper → `~/.local/share/avatars|backgrounds/`）在首次
  boot 就位——**既不在 `blue install` 里复制，也不需要手动
  reconfigure**；install 期它们被编入 system generation closure，
  boot 期投影到 $HOME（`(guixcfg home assets)` 的
  home-files-service-type 链接）。仓库内 assets 更新后走
  `blue firstboot` / `blue reconfigure`（Home 热激活）生效。

之后的一键收敛：

```bash
cd ~/Projects/guix-configs
blue -n firstboot lenovo-legion-y7000p   # 只读：reconfigure 推导 plan
blue firstboot lenovo-legion-y7000p
```

`firstboot` 是一次性入口：执行前先做只读 lifecycle guard。固件 PK 一旦
写入（包括同一 boot 的 pending-reboot 状态），后续 `blue firstboot` 和
`blue -n firstboot` 都会在 reconfigure 之前失败；日常更新必须使用
`blue reconfigure HOST`。

`firstboot` 只有一个相位：

1. **reconfigure 相位** = `blue reconfigure HOST` 的完整机制（doctor
   含 git clean gate → gate transaction：system reconfigure → Home
   热激活 → readiness 复查 → gate 重开）。作用：把系统收敛到当前
   checkout（安装后仓库如有新提交——如 `git pull` 之后——在这一步
   部署）。失败（exit 1/2）即整体失败，enroll 不执行。
   成功后重启到新的 UKI。随后显式运行 `blue enroll HOST`：Setup Mode
   时写 db/KEK/PK，重启使 Secure Boot 激活，再运行一次 `blue enroll`
   完成 TPM enrollment。

之后日常更新只用 `blue reconfigure`（也可显式指定 HOST）；机器绑定修复/重做使用下方
显式恢复工具，不能重跑已完成的 `blue enroll HOST`。

---

# 手动 runbook（专家 / 恢复参考）

以下阶段是 `blue install` 编排的底层细节（机制 authority 不变）；
主路径用户不需要手工执行，恢复/诊断时按需使用。

## 阶段 1：解锁 stable identity S

```bash
# master password 全程只输入一次（manifests/secrets.scm 提供 age/
# script/stty 工具链）
guix time-machine -C channels.lock.scm -- \
  shell -m manifests/secrets.scm -- \
  guile -L "$PWD/modules" -s tools/secrets.scm unlock
```

得到 `/run/guixcfg-age/stable-identity`（0600，tmpfs）。所有 install
secret 解密复用它。

## 阶段 2：磁盘安装

```bash
# inspect / plan 只读；apply 破坏性，只对测试 VM 的 /dev/vda
guix shell -m manifests/installer.scm -- \
  guix repl tools/disk-install.scm -- inspect /dev/vda
guix shell -m manifests/installer.scm -- \
  guix repl tools/disk-install.scm -- plan vm /dev/vda

# apply：destructive 确认输入完整设备路径；LUKS passphrase 两种来源
#  交互：默认两次确认
#  --luks-secret：从 stable S 解密 modules/guixcfg/security/secrets/luks-recovery.age
guix shell -m manifests/installer.scm -- \
  guix repl tools/disk-install.scm -- apply vm /dev/vda --luks-secret
```

成功标志：`Disk installation complete.`（GPT → ESP → LUKS2 → Btrfs
→ 持久子卷 → swapfile → @root-installing → /mnt 挂载 → facts 写入）。
LUKS UUID 记入 `/mnt/persist/system/facts/host.scm`，并同步写入
ESP `/efi`（目标侧 `/mnt/efi`）的 `EFI/Guix/luks-uuid`——initrd
运行时权威身份的载体（docs/architecture/boot.md）。

## 阶段 3：cow-store

```bash
herd start cow-store /mnt
```

## 阶段 4：Secure Boot keygen（system init 前，让首次 UKI 已签名）

```bash
guix time-machine -C channels.lock.scm -- \
  shell -m manifests/secure-boot-keygen.scm -- \
  guix repl -L "$PWD/modules" tools/secure-boot-keygen.scm /mnt/persist/system/keys/secure-boot
```
（`-L "$PWD/modules"` 必需：工具自身不带 load path，缺了报
`no code for module (guixcfg storage model)`——2026-08 实测。）

## 阶段 4.5：Nonguix 包 substitute/本地构建预检（首次 transition 必需）

本项目的 runtime kernel 是 Nonguix standard Linux 7.3
（docs/architecture/overview.md（Nonguix integration））。**Nonguix
substitute 已恢复（2026-10-04；key 已授权，nonguix.org 为 origin
兜底）**——nonguix 包（kernel/firmware/microcode）优先从 substitute
下载；substitute 缺失时 `system init` 才本地全量编译 kernel（数十分钟；
编译产物进 store，之后复用）。

**构建临时目录**：仓库系统的 guix-daemon 已显式声明
`TMPDIR=/var/tmp`（%common-services 的 guix-configuration tmpdir
字段；默认 /tmp 是 7.7GB tmpfs，装不下内核编译 ~11GB 中间产物——
2026-08-25 实测）。**主机**（Arch systemd daemon）需单独配置：
`/etc/systemd/system/guix-daemon.service` 的 Environment 行加
`TMPDIR=/var/tmp` 后 `systemctl daemon-reload && systemctl
restart guix-daemon`。

**昂贵构建预检**（development/testing.md）：`system init` 前先对
exact kernel 做 dry-run，确认产物已在 store（或接受本地编译时长）：

```bash
guix time-machine -C channels.lock.scm -- build --dry-run \
  -L "$PWD/modules" -e '(@ (guixcfg system kernel-platform) %kernel)'
```

输出为 store 路径 = 已缓存；`would be downloaded` = 可走 substitute；
`would be built` = 需要本地编译。

## 阶段 5：安装 stable identity、password hash 与 keystore

**必须先于 system init**：漏装/后装会导致首次启动的 secrets-deploy
无法解密（boot 后无 runtime identity，只用 installed identity），
interactive-secrets-ready 失败 → login barrier 卡死 → 无 login
prompt（已两次实测；secrets-deploy 与 commit-root 都会在缺失时
给出明确错误，但不要在第一次 boot 才暴露）。

```bash
install -d -m 700 /mnt/persist/system/keys/age
install -m 600 /run/guixcfg-age/stable-identity \
  /mnt/persist/system/keys/age/identity

GUIXCFG_ACCOUNTS_DIR=/mnt/persist/system/accounts \
  guix time-machine -C channels.lock.scm -- \
  shell -m manifests/secrets.scm -- \
  guile -L "$PWD/modules" -s tools/secrets.scm provision-password ordchaos \
  modules/guixcfg/users/secrets/user-password.hash.age

guix time-machine -C channels.lock.scm -- \
  shell -m manifests/secure-boot-enroll.scm -- \
  guix repl tools/secure-boot-enroll.scm /mnt/persist/system/keys/secure-boot
```

验证：目录 0700、identity 0600、root。

## 阶段 6：system init

```bash
GUIX_CONFIG_FACTS=/mnt/persist/system/facts/host.scm \
GUILE_LOAD_PATH="$PWD/modules" GUILE_LOAD_COMPILED_PATH="$PWD/modules" \
  guix time-machine -C channels.lock.scm -- system init \
  modules/guixcfg/hosts/vm.scm /mnt
```

成功标志：system-1-link、EFI/Guix/A/{CURRENT,RECOVERY}.EFI、
bootloader installed。有 db.key 则 UKI 已签名。

## 阶段 7：commit-root

```bash
guix repl tools/disk-install.scm -- commit-root /mnt
```

兜底：若阶段 5 漏装 identity，commit-root 会从 /run 自动安装
（stage 5 fallback）；无 runtime identity（未 unlock）则明确报错，
提示先 secrets unlock。

成功标志：/var/guix adopted、@root-template 只读发布、@root-0
committed、state = `(boot-status . first-boot)`、UKI 部署 B committed。
重复执行是安全 no-op。

固件 NVRAM 不在 installer 环境写入。进入目标系统后使用本文开头的
`blue firstboot` → reboot → `blue enroll` 流程。

## 阶段 8：仓库复制到 persistent user data

> `blue install` 的 repo 阶段已把本段自动化（检测/复制/chown/验证，
> 见 Blue 主路径）；以下为机制细节与恢复/专家参考。

```bash
mkdir -p /mnt/persist/data-home/ordchaos/Projects/guix-configs
cd /root/guix-configs
tar cf - --exclude='./vms' --exclude='*.log' . | \
  tar xf - -C /mnt/persist/data-home/ordchaos/Projects/guix-configs
# uid/gid 字面量：1000 = %primary-user uid；998 = LiveCD users 组 gid
# （chown 在 LiveCD 上执行，目标账户还不存在，只能用数字——目标系统
# 的 users 组 GID 可能不同，但 boot 时 user-persistence activation
# 会按 passwd 重新 chown 顶层目录）。
chown -R 1000:998 /mnt/persist/data-home/ordchaos
```

验证 channels.lock.scm/modules/tools/docs/manifests 存在、无 vms 泄漏。

> 变体（无人值守安装/后续在已启动系统上以 root clone 或 pull）：同样
> 必须以 `chown -R <user>:users <backing>/Projects/guix-configs` 收尾。
> user-persistence activation 只 chown 顶层目录、不递归——root 克隆
> 的内容会一直 root:root，用户侧 `git pull` 报
> "cannot open '.git/FETCH_HEAD': Permission denied"（已实测一次）。

### 已安装机器从旧独立 bind 迁移

旧版本使用 `/persist/data-home/<user>/guix-configs` 独立 bind 到
`~/guix-configs`。迁移保持显式，绝不在 activation 中自动 merge 两个
可能都存在的 checkout。部署移除旧 bind 的 generation 前，先在同一
`data-home` 文件系统内原子移动 canonical backing：

```bash
cd /
sudo test -d /persist/data-home/ordchaos/guix-configs/.git
sudo test ! -e /persist/data-home/ordchaos/Projects/guix-configs
sudo mkdir -p /persist/data-home/ordchaos/Projects
sudo mv /persist/data-home/ordchaos/guix-configs \
  /persist/data-home/ordchaos/Projects/guix-configs
sudo chown -R ordchaos:users \
  /persist/data-home/ordchaos/Projects/guix-configs

cd /home/ordchaos/Projects/guix-configs
blue doctor lenovo-legion-y7000p
blue reconfigure
```

移动后旧 bind 在本次 boot 可能仍指向同一目录对象；从新路径启动
reconfigure，避免 shell/CWD 占用旧 mount。reconfigure 后 reboot，再验收：

```bash
findmnt --mountpoint /home/ordchaos/Projects
! findmnt --mountpoint /home/ordchaos/Projects/guix-configs
! findmnt --mountpoint /home/ordchaos/guix-configs
test -d /persist/data-home/ordchaos/Projects/guix-configs/.git
```

## 收尾（自动停止 cow-store + sync，不自动关机）

`blue install` 仅在完整 validate 成功后自动等价执行：

```bash
cd /root
herd stop cow-store
sync
```

命令随后返回 installer shell，刻意不执行 `umount -R /mnt`、
`herd power-off root` 或 reboot，便于安装后检查。用户确认无误后自行
决定关机或重启。cleanup 任一步失败会停止并返回非零，绝不继续关机。

## TPM enrollment（Secure Boot 启用后，可选）

Secure Boot 已启用并完成一次带最终 NVRAM policy 的正常启动后：

```bash
guix shell tpm2-tools cryptsetup -- guix repl tools/tpm2-enroll.scm -- preflight
guix repl tools/tpm2-enroll.scm -- enroll      # 首次
guix repl tools/tpm2-enroll.scm -- status
guix repl tools/tpm2-enroll.scm -- replace     # Secure Boot policy 变化后
```

LUKS recovery passphrase 来源三选一（互斥；绝不静默回退）：

```bash
guix repl tools/tpm2-enroll.scm -- enroll                       # 交互读取
guix repl tools/tpm2-enroll.scm -- enroll --luks-secret         # age 解密
guix repl tools/tpm2-enroll.scm -- enroll --noninteractive      # stdin 直读
```

- `--luks-secret`：与 disk-install 的 apply 同一来源——stable S 解密
  `modules/guixcfg/security/secrets/luks-recovery.age`（需先 `secrets unlock`；
  安装流程见阶段 1）。runtime identity 缺失或解密失败立即中止，
  不会回退到交互输入；plaintext 不进 argv/env/log/store。
- `--noninteractive`：从 stdin 直读一行（脚本/自动化注入）。
- `enroll` / `replace` 在显示当前 PCR7 后仍会要求确认；输入 `yes`
  （大小写不敏感）才会修改 LUKS keyslot 或发布 TPM artifact。
- `status` / `preflight` 不接受任何 credential 来源 flag。
- 来源解析统一走 `(guixcfg security credential-source)`（与
  disk-install 共享同一 resolver；测试见 tests/test-credential-source.scm、
  tests/test-tpm2-enroll.scm 的 T7-T14）。
- **已装系统上 `--luks-secret` 不需要 unlock**：livecd 安装期用
  runtime identity（`/run/guixcfg-age/stable-identity`，需先
  `secrets unlock`）；已装系统自动改用 installed identity
  （`/persist/system/keys/age/identity`，日常可用）。两个 identity
  都缺失才中止（tests/test-credential-source.scm T1/T7）。

## 失败/重试边界

- 网络失败（channel fetch / substitute）：直接重跑该步。
- apply 在破坏磁盘后失败：按工具 fail/restart contract，测试 VM 可
  重建；绝不续跑中间态。
- commit-root 重复执行安全 no-op；enrollment 不重复写 PK。
