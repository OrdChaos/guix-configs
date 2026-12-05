# Flatpak Architecture

Flatpak 是本仓库的**外部桌面软件子系统**：Guix 声明 policy /
integration / desired applications，Flatpak 自己拥有 mutable per-user
installation state。**Flatpak 不是第二套 Guix package abstraction，
不被伪装成 Guix package。**

核心边界（必须诚实接受）：

```text
Guix generation ≠ Flatpak installation generation
```

不存在统一的 rollback 语义：Guix rollback 只回滚声明侧（session env、
override 文件、desired state）；已安装 refs 与 `~/.var/app` 数据是
mutable external state，不随 generation 回滚。`flatpak status` 如实
报告 divergence。

## 五层模型

```text
1. Global Selection        所有设备共享的用户软件 policy（logical names）
2. Flatpak Applications    Catalog：identity + resource ownership
                           （hardware-neutral definition）
3. Flatpak Platform        remote / desired-state / reconcile /
                           overrides / validation（generic，不知具体 app）
4. Guix Home + System      package / session env / persistence 接线
   └─ Host driver adapter  硬件差异在此叠加（如 NVIDIA PRIME environment
                           overlay），不进入 selection / catalog
5. Persistent Runtime      /persist/data-app/flatpak/{installation,apps/<id>}
```

## Application model（definition / registry / selection / projection）

Flatpak 应用与仓库原生应用同构：**自包含 definition + 纯聚合
registry + logical selection + generic projection**。

```text
applications/<name>/definition.scm
                                 definition = 应用是什么（全部业务事实）
    ├── identity                logical name、Flatpak app-id
    ├── ref metadata            remote、branch
    ├── update policy           'track-branch | (flatpak-commit-pin "<hex>")
    ├── override policy         'external | (managed-overrides <flatpak-override>)
    ├── persistence intent      默认 ~/.var/app/<id>（ID 推导）+ extra-persistence 例外
    └── seeds                   默认 backing 内的首次初始化文件（(target source)，
                                seed-once；见 persistence.md）
extensions/<name>/definition.scm auxiliary ref（非 application）：Vulkan layer
                                 （org.freedesktop.Platform.VulkanLayer.*）、
                                 compatibility tool
                                 （com.valvesoftware.Steam.CompatibilityTool.*）
                                  ——无 desktop 入口、无 ~/.var state、无
                                  override；branch 与消费方 runtime ABI 绑定；
                                  update policy 仅 track-branch
registry.scm                     纯 aggregation：applications →
                                 %flatpak-applications / %flatpak-selection；
                                 extensions → %flatpak-extensions /
                                 %flatpak-extension-selection；
                                 %flatpak-remotes；统一校验
service projection（offline）    selected definitions → persistence rules + managed override 文件
reconcile projection（mutable）  selected definitions + extensions → install/update plan
```

- **definition 是事实的唯一归属**：打开
  `applications/qq/definition.scm` 就能
  读完一个应用的全部声明；registry 只是索引，不含任何 inline
  `flatpak-application` 记录。definition 保持 **hardware-neutral**
  （identity / ref metadata / update policy / 通用 override /
  persistence intent），不直接导入 NVIDIA 或其他硬件模块。
- **selection 只选择**：`%flatpak-selection` / `%flatpak-extension-selection`
  只含 logical names，不复制 id/branch/persistence；resolver
  （`flatpak-select-applications` / `flatpak-select-extensions`）做
  catalog lookup（未知 name fail-fast 并列出可用名）。**selection
  是全局用户软件 policy**（所有设备一致），不再由 host 模块声明。

### Global selection 与 host driver adapter

用户态 Flatpak 集合跨设备一致：应用 selection 含 `qq wechat
an-anime-game-launcher sleepy-launcher steam`，extension selection 含
`gamescope proton-ge`。两个消费方：

- **Home/System 投影**（offline）：`guix-home` 与
  `host-persistence` 的 persistence set 直接使用 registry 的全局
  selection——override 文件与 persistence mounts 在所有设备相同；
- **`blue flatpak`**：直接使用 registry 的全局 selection，不再按
  hostname 反查 host 模块或动态加载 host inventory。

**硬件差异不通过 selection 表达**——唯一允许的设备差异是显式
driver adapter（如 NVIDIA PRIME environment overlay）：

- NVIDIA adapter（`(guixcfg system graphics nvidia)` 的
  `%flatpak-prime-environment-overrides`）声明 target logical names
  与 `VAR=VALUE` 环境条目（变量语义仍归 NVIDIA 单一 authority）；
- Lenovo Guix Home 把该 adapter 传给 `guix-home` 的
  `#:flatpak-environment-overrides`，经
  `(flatpak-applications-with-environments)` 对 **managed-overrides**
  app 追加环境并生成单一完整 override 文件（complete-file single
  owner 不变）；VM 传空 overlay，An Anime Game Launcher、Sleepy Launcher、
  Steam override 不含 `__NV_*`；
- external app（user/Flatseal owns）拒绝环境 overlay（fail
  fast）；未知 app、重复变量、非法条目同样 fail closed。
- **extension selection 与硬件驱动**：gamescope / proton-ge 是
  全局用户能力（不是驱动）；真正的 NVIDIA GL/GL32 extension 由
  Flatpak 依据 active GL driver 自动匹配（见下文 GL driver 一致性），
  不进入本 selection。
- **persistence 从 selected definitions 投影**：未选中的 catalog
  app 不产生 persistence mount；默认 `~/.var/app/<id>` 由 application
  ID 推导（definition 无需重复拼写），例外用 extra-persistence
  （(consumer backing) 两元素列表，与 seeds 约定同构）。
- **新增应用 = 一个 application 目录（`definition.scm` + 可选同置
  资源）+ registry aggregation 一行 + selection 一行**；service/
  persistence/host 表格零改动。模板：
  `templates/flatpak-application/definition.scm`（生产参考
  `applications/qq/definition.scm`）。
- **默认应用/MIME 关联不属于 definition**："是否被选作默认"是用户级
  策略，与仓库原生应用同构地由统一 XDG 模块 `(guixcfg home xdg)`
  声明（依赖方向 policy → app metadata，definition 不反向依赖 xdg）。
  需要文件关联的应用在 definition 导出 desktop-entry 纯数据
  常量——Flatpak exports 固定命名 `<app-id>.desktop`——策略模块消费它
  生成 mimeapps.list 的 [Default Applications] 与 [Added Associations]。
  每个默认项同时显式关联，符合 XDG MIME Applications 规范，且 GIO 不再
  依赖 Flatpak exports 的 `mimeinfo.cache` 才能发现 handler。当前覆盖
  Telegram、Discord、Steam、Tuba、NewsFlash 的专属协议，Thunderbird ESR
  的邮件/日历/联系人与协议，以及 Ely Office 的文字/表格/演示文档类型
  （ElyDoc/ElyTable/ElyShow 各自只声明自己支持的 MIME）。QQ/WeChat 当前导出的
  desktop entry 不声明 MIME/protocol handler，不凭协议名称猜测支持。

### 生命周期（Case A–D）

| Case | Catalog | Selection | Installed | Persistence bind |
|---|---|---|---|---|
| A 正常态 | 有 | 有 | 有 | 有 |
| B 从 selection 删除 | 有 | **无** | **仍在** | **随 reconfigure 消失**（selection 投影——用户明确表示"本设备不再要它"，新写入不再持久化；backing 内旧数据保留到显式 purge） |
| C 显式 remove | 有 | 无 | 无 | 仍在（userdata 保留，owner 清晰） |
| D 显式 purge | 有 | 无 | 无 | 内容清空、规则仍在；**之后**才允许从 Catalog 删除定义 |

```text
selection removal = 非破坏性（sync 不再 ensure；ref 不卸载；旧数据不删除；
                     仅新 generation 不再投影其 mount——行为变化记录见 git 历史）
catalog definition removal = lifecycle teardown 的最后一步（purge 之后）
declaration removal 不是"永久销毁用户数据"的充分授权
```

## Persistence

```text
/persist/data-app/flatpak/installation     → ~/.local/share/flatpak   （平台拥有）
/persist/data-app/flatpak/apps/<app-id>    → ~/.var/app/<app-id>      （selected app 的 definition 拥有）
```

- **persistence intent 属于 application definition**：默认
  `~/.var/app/<id>` 由 application ID 推导（service 投影显式实现，
  definition 无需重复拼写）；例外经 `extra-persistence`
  （(consumer backing) 两元素列表）在 definition 里声明。投影从
  **selected** definitions 派生（`flatpak-persistence-rules` =
  installation + selected apps 的 intent）——未选中的 catalog app
  不产生 mount。
- 全部经 `(guixcfg system application-persistence)` generic engine
  （bind-directory + activation backing/owner + home-path helper）——
  **零 Flatpak 专属 mount 代码**；共享 host 组装点
  （`hosts/common.scm`）把 `flatpak-persistence-rules` 与
  `applications-persistence` 一起交给 engine，所有 host 消费同一
  projection。
- installation 是**一个完整 persistence unit**：repo/remotes/
  exports/overrides 内部结构由 Flatpak 自己管理，不拆。
- `~/.var/app/<id>` 整体持久化（含 sandbox 内 cache——不做目录
  白名单，reliability 优先）。
- **不**持久化整个 `~/.var/app`；**不**使用 data-nobackup（它保持
  direct-access-only 语义，"能否重新下载"不等于"进哪个 persistence
  mechanism"——installation 需要 canonical bind，属 data-app）。
- `flatpak/installation` 与 `flatpak/apps/<id>` 是**平级** backing，
  禁止 parent/child mount 嵌套（`tests/test-flatpak-persistence.scm`
  回归固定）。
- **seeds 是首次初始状态，不是持续同步**：definition 可声明
  `(target source)`（target 相对该 app 的默认 backing，如
  `data/ElyOffice/settings.json`），由 generic engine 在 activation
  以 seed-once 写入并写 `.seed-provided` marker。目标已存在（用户
  自己改过、备份恢复）时完全保留；seed 之后仓库对该文件零写入——
  应用设置仍由应用拥有，仓库只提供一次初始默认值。

## Remotes 与 trust（identity / bootstrap authority / transport）

```scheme
(flatpak-remote
  (name 'flathub)                                                  ; identity
  (descriptor-url "https://dl.flathub.org/repo/flathub.flatpakrepo") ; bootstrap + trust authority
  (repository-url "https://mirror.sjtu.edu.cn/flathub")              ; desired transport
  (comment "Flathub via SJTU mirror"))
```

- **我们完全信任官方 descriptor**：`descriptor-url` 指向的官方
  `.flatpakrepo` 是该 remote 的权威 trust material（内嵌 GPGKey）。
  **trust lifecycle 由 upstream 持有**——官方续期/轮换密钥后，下次
  bootstrap / remote-replace 自然获取最新 key；仓库不 vendor key
  文件、不 pin fingerprint、不维护过期日期、不做轮换人工审批。
- **repository-url 是唯一 transport 事实**（drift 检查基线 +
  canonicalize 目标）；SJTU 镜像只改变 transport，不改变 identity
  与 trust。
- 换源 = 改 `repository-url` → `blue flatpak remote-replace
  <name>`（显式）；换 trust authority = 改 `descriptor-url`。
- **当前 declarative remote 契约要求官方提供 bootstrap descriptor**
  （Case A/B）；无 `.flatpakrepo` 的 remote（Case C）不在模型内，
  实际遇到时再扩展 bootstrap strategy sum type——不提前设计。

### Bootstrap（封装为领域操作，见 reconcile.scm）

`flatpak-bootstrap-remote!` 封装 pinned Flatpak 1.18.2 的 bootstrap
语义，调用方不需要理解：

```text
remote-add --user --if-not-exists --from NAME <descriptor-url>
                         ← flatpak 下载官方 descriptor、导入其当前
                           GPGKey（--from 直接接受 URL，1.18.2 实测；
                           descriptor 下载失败 = bootstrap 失败，
                           绝不 fallback 到镜像 descriptor / 缓存 /
                           --no-gpg-verify / 裸 URL）
remote-modify --user --url=<repository-url> NAME
                         ← canonicalize：add 阶段抓取 summary 时会
                           【无条件】应用其 xa.redirect-url（Flathub
                           的 summary 指回官方——镜像 URL 被改写；
                           --no-follow_redirect flag 在 --from 路径
                           上无效，VM -vv 实测）；modify 不抓 summary、
                           redirect 是显式 opt-in；落定后 install/
                           update/remote-ls 的 summary 抓取不再改写
                           URL（VM 实测）
partial-failure rollback ← modify 失败时只删除【本次调用创建】的
                           remote（调用前提 = check-remote! 为 #f），
                           不留半配置状态
```

### Remote reconciliation（sync 的 check）

```text
remote 不存在          → flatpak-bootstrap-remote!（建立 + canonicalize）
remote 存在且 url 一致   → no-op（不重新 bootstrap、不重新取 descriptor）
remote 存在但 url 不一致 → FAIL + actionable diagnostic
                        （绝不自动 remote-modify/delete，不静默改 trust root）
```

**trust rotation 与 transport drift 是两个不同问题**：前者在显式
bootstrap 时静默接受（官方 descriptor 是权威）；后者在普通 sync
永远 fail-loud（transport 是仓库声明，换源必须显式
`remote-replace`）。镜像注意：国内镜像通常智能缓存——未缓存文件
重定向回官方源、NVIDIA 等受限内容必须走官方服务器；镜像站发布的
`.flatpakrepo` 可能是官方 descriptor 原样转发（`Url=` 仍指向官方），
因此 bootstrap 一律使用**官方** descriptor-url，绝不从镜像建立
trust。

## Overrides：complete-file ownership

有 repo declaration 的 app：`(guixcfg flatpak service)` 在 system
activation 将 deterministic GKeyFile 原子写入 canonical backing 的
`overrides/<app-id>`，再由 installation bind 投影为
`~/.local/share/flatpak/overrides/<app-id>`。它记录仅 repo-owned app ID
的 manifest，以便 selection 移除时只删除原先由 repo 管理的文件。无
declaration：仓库不产生文件，user / Flatseal owns。**repo 与 Flatseal
永不 merge-write。**
普通权限写入 `[Context]`；环境变量按 Flatpak keyfile 规范逐项写入
`[Environment]`（不是 `[Context] environment=...` 列表）。

repo-owned override 是 **read-only declarative state**，不建议直接
用 Flatseal 修改（下一次 system activation 会原子恢复声明内容）。实验流程：

```text
1. overrides declaration → #f
2. reconfigure（cleanup-symlinks 删除旧 store symlink，路径回归 user-owned）
3. Flatseal / flatpak override 实验
4. flatpak override --show --user <id>
5. 整理真正需要的 delta
6. 写回 Scheme declaration（带注释说明原因）
7. reconfigure（repo 重新取得 authority）
```

### Global override（overrides/global）：图标/光标资源闭包

除 per-app 文件外，system activation 还写 Flatpak 的全局 override
`overrides/global`（作用于**全部**应用，含 `'external`/user-owned——
后者没有 managed override 文件，故只有 global 能覆盖它们）。它由
`(guixcfg flatpak service)` 的 `%flatpak-global-override-file` 渲染。

**字体不走这里**：由 **pinned Guix 的 `flatpak-fix-fonts-icons.patch`**
处理——只要宿主存在 `/run/current-system/profile/share/fonts`（`%fonts`
在 system profile），Flatpak 启动时就把该目录绑到沙箱 `/run/host/fonts`，
并遍历其中符号链收集字体包的 `/gnu/store` 闭包一并只读绑定。这是上游
（NixOS PR #262462 → Guix，commit `9590fa7617c`）与安装器/GDM 的同款
机制，因此 system profile 保有 `%fonts`（`system/packages.scm`）。

其余两处需要全局 override：

- **图标**：宿主 `~/.local/share/icons/<theme>`（`apps/gtk` 的
  `gtk-icon-theme-xdg-link`，指向 `fluent-icon-theme` **包目录**而非
  profile）经 Flatpak **原生**通道挂到沙箱
  `/run/host/user-share/icons`（该路径已在 `XDG_DATA_DIRS`），但其中的
  符号链指向 `/gnu/store`，而沙箱没有。
- **光标**：无原生通道；Flatpak 丢弃 `XCURSOR_PATH`，libXcursor 也不看
  `XDG_DATA_DIRS`。

于是 override 做四件事：

1. `[Context] filesystems`：把图标/光标**包**的 store 目录只读绑进沙箱
   （`fluent-icon-theme`、`fluent-cursor-theme`），让原生通道里的符号链
   可解析——**最小闭包**，**绝不**绑整个 `/gnu/store`；
2. `[Environment]`：固定 `XCURSOR_THEME` / `XCURSOR_SIZE`，并把
   `XCURSOR_PATH` 指向光标包的 `share/icons`（libXcursor 的唯一生效通道）；
3. `[Context] unset-environment`：宿主登录会话由 profile `etc/profile`
   导出一批指向 `/run/current-system/profile` 的变量（`SSL_CERT_FILE`、
   `SSL_CERT_DIR`、`CURL_CA_BUNDLE` 等），而 Flatpak 默认把宿主环境
   **原样透传**进沙箱（只有 `flatpak run --clear-env` 才清）——沙箱里这些
   路径不存在，认它们的应用（OpenSSL/curl 等）TLS 失败。这里 unset 掉
   标准库会读、且指向宿主 profile 的那批（CA、GI、git、node、输入法、
   terminfo、VA-API/VDPAU/GBM 驱动路径），回落到 runtime 自带默认值。
   `JAVA_HOME` 有意**不** unset——需要 JVM 的应用另行透传对应 store
   （upstream Guix issue #9150；本仓库选择 unset，不绑 `/gnu/store`）。
4. `[Context] sockets`：追加 `cups`——沙箱经 `/run/cups/cups.sock` 访问
   宿主调度器。manifest 默认不带 cups socket 时，沙箱里既没有 `/run/cups`
   也没有 CUPS 客户端通道，打印对话框列不出任何打印机（office 套件、
   聊天软件等都无法打印）。只给 socket，不绑 `/run/cups` 目录、不改
   CUPS 配置。

不写 `XDG_DATA_DIRS` / `FONTCONFIG_FILE`：图标走原生 `/run/host` 通道、
字体走补丁，避免覆盖 Flatpak 默认值（override 的 env 值不做 `$VAR`
展开）。包的 store 路径是本 override 文件的 derivation input（随 lock /
主题升级自动刷新且 GC 安全）。

> 备选（未采用）：把主题按 Flatpak runtime extension
> （`org.freedesktop.Platform.Icontheme.*`）装入 installation。因 Guix 的
> 图标主题是 symlink farm，自包含需解引用成真文件（实测 ~47MB / 7 万
> 文件），故不采用；本方案零持久副本。

## Operations（唯一联网入口 = Blue flatpak 命令）

```bash
guix time-machine -C channels.lock.scm -- \
  shell -m manifests/development.scm -- blue flatpak sync
... blue flatpak status [--refresh]
... blue flatpak update
... blue flatpak update-runtimes
... blue flatpak remove <logical-name>
... blue flatpak remote-replace <remote-name>
... blue flatpak gc
```

| 命令 | 语义 |
|---|---|
| `sync` | ensure remotes + ensure selected apps 与 selected extensions（**只增不删**：不 update 已装、不 uninstall 未声明、不 gc）。pinned app：install 后 `update --commit=<H> <ref>`（pinned 1.18.2 的 install 无 `--commit`）。selected extension 只支持 track-branch，并通过 `flatpak pin --user <ref>` 防止 gc/autoprune 删除 |
| `status` | 完全离线：logical name / app-id / selected? / installed? / branch / declared commit / installed commit + extension 表 + **GL driver doctor**（发散检测，见下）。`--refresh` 才 remote-info（失败显示 unknown，不破坏本地输出） |
| `update` | 目标 = **selection ∩ installed ∩ unpinned** 的 app + 已装选中 extension，显式 ref 列表；绝无无参全 installation update；commit pinned app 默认不进目标 |
| `update-runtimes` | 枚举 installed runtimes → 显式 ref 更新（app pin 不隐含 runtime pin） |
| `remove` | 显式 uninstall ref（logical name，catalog fail-fast 解析）；**userdata 与 persistence rule 保留（remove ≠ purge）** |
| `remote-replace <name>` | **唯一换源入口**：显式 destructive acknowledgment——remote-delete + 按声明 bootstrap 重建（生成的 descriptor + keyring）；sync 的 drift 检查永远 fail-loud，绝不自动改 trust root |
| `gc` | 显式维护：先解除 catalog 中已取消选择或已更换 branch 的旧 extension pin，再执行 `uninstall --unused --user` + `repair --user`；不挂任何 hook。selected extension 的 pin 保留，不会作为 unused 被删除 |
| `purge` | Phase 4（seam 已定义）：remove ref + 清空 userdata **内容**（绝不 `rm -rf` 仍 bind-mounted 的 backing root）；之后才允许从 Catalog 删除定义 |

### GL driver 一致性（NVIDIA）

NVIDIA GL/GL32 extension（`org.freedesktop.Platform.GL.nvidia-<version>`）
是 runtime 的 related ref：`download-if: active-gl-driver` 使**任何
包含 runtime op 的 install/update 事务自动拉取与
`/sys/module/nvidia/version` 匹配的新 extension**（上游自动机制，
distro 均无额外钩子）；旧版本由 autoprune 清理（`gc` / 无参
update）。本仓库的增量只有一个：**离线发散检测**——`blue
flatpak status` 对比 active GL driver 与已装 nvidia extension，
失配时输出可操作的修复提示。

运维仪式（驱动升级后）：`blue reconfigure` → **reboot**（
`/sys/module/nvidia/version` 反映运行中模块——必须先加载新模块，
否则装的是旧驱动的 extension）→ `blue flatpak update-runtimes`。
发散症状：stale extension 不被挂载（`enable-if`），GL/Vulkan
初始化失败。

### Gaming（steam / an-anime-game-launcher / sleepy-launcher）

Steam、An Anime Game Launcher 与 Sleepy Launcher 是全局用户软件（所有
设备 selection 一致）；其
host-level system 集成（controller udev rules + 游戏库目录
activation，`(guixcfg system gaming)`）也在 `(guixcfg hosts
common)` 共享组装。Steam 全线 Flatpak 化（2026-09 调研结论：
Guix/Nonguix 均无 gamescope，Flatpak gamescope 是上游官方支持
路径，且与两个 anime launcher 共用同一 extension）：

- **NVIDIA PRIME（唯一 host driver adapter）**：steam、
  an-anime-game-launcher、sleepy-launcher 的
  definition 保持 hardware-neutral；NVIDIA host 的 Guix Home 把
  `%flatpak-prime-environment-overrides` 传给
  `(flatpak-applications-with-environments)`，对 managed override
  追加 `%prime-offload-environment-strings`（变量语义归
  `(guixcfg system graphics nvidia)`）。游戏库
  `/persist/data-nobackup/{steam,an-anime-game-launcher,sleepy-launcher}`
  （路径 authority 在
  `(guixcfg system gaming)`，目录由其 activation 创建）与手柄
  udev rules 是全局共享的 gaming host infrastructure。
- **An Anime Game Launcher config 不从仓库派生**：Flatpak 内
  `$XDG_DATA_HOME` 对应宿主 `~/.var/app/moe.launcher.an-anime-game-launcher/data`，
  完整配置因而位于其下的 `anime-game-launcher/config.json`。上游 schema 把
  launcher 偏好与游戏路径、Wine prefix/build、DXVK/component 下载
  状态放在同一 JSON，并在 preferences/main window 关闭及组件变化时
  整文件重写。Home store symlink 会与应用形成双 owner；seed-once 又会
  提前创建配置并改变 first-run 初始化。因此该文件继续作为整个
  `~/.var/app/<id>` persistence unit 内的 app-owned mutable state。
  此结论核对过 An Anime Game Launcher 3.19.8 / anime-launcher-sdk 1.36.11；本仓库跟踪
  stable branch，未来若上游拆出只读 policy/schema，需重新审计后再接入。
- **An Anime Game Launcher 使用包内 Git helpers**：Guix 会话会导出宿主
  profile 的 `GIT_EXEC_PATH`，而 Flatpak sandbox 不可访问该路径。组件索引
  同步调用 Flathub 包内 `/app/bin/git`，因此 managed override 将
  `GIT_EXEC_PATH` 固定为 `/app/libexec/git-core`；否则 `git clone` 失败，
  上游 3.19.8 又会把该退出状态掩盖成组件目录 `ENOENT`。Sleepy Launcher
  使用相同的 Git helper 与游戏库 override policy，其 app-private state 由
  `moe.launcher.sleepy-launcher` 自动投影。
- **Gamescope 逐游戏**（如 niri 兼容性差的游戏）：游戏属性
  Launch Options 写 `gamescope -f -- %command%`（多显示器指针
  逃逸时用 `gamescope --backend sdl -f -- %command%`）；**不要**
  加 `--steam`（上游黑屏报告）。需要 gamescope 的游戏在
  Compatibility 里选 `GE-Proton (Flatpak)`（官方 Proton 的嵌套
  Pressure Vessel 与 Flatpak gamescope 不兼容）；
- **Gamescope extension 分支绑定 runtime ABI**（当前 25.08）：
  steam runtime 大版本迁移时同步更换
  `extensions/gamescope/definition.scm` 的 branch——唯一事实源。

**网络边界（硬不变量）**：reconfigure / boot / home activation /
login gate 不做任何联网 flatpak 操作（remote-add/install/update/
remote-info/repair）。`(guixcfg flatpak service)`、`(guixcfg flatpak model)`
与 `(guixcfg flatpak registry)` 不
import `(guixcfg flatpak reconcile)`、不含 CLI 调用面
（`tests/test-flatpak-service.scm` 静态回归固定）。所有操作显式
`--user`（无 system installation、无 `/var/lib/flatpak`）。

## System / Home integration 归属

| 集成点 | Owner | 说明 |
|---|---|---|
| flatpak executable | Guix System（`system/packages.scm`） | 一切安装走 `--user`；入口经 `flatpak-binary` 显式解析（PATH 优先覆盖，随后回退 `/run/current-system/profile/bin/flatpak` 与 `~/.guix-profile/bin/flatpak`，并把其目录前置进 PATH 供全部子调用）——**不依赖 login shell 的 `/etc/profile`**（ssh 非 login shell 不 source profile）。Flatpak 子系统对所有 host 提供（2026-09：persistence 平台规则提升到 common 层）；`blue flatpak …` 在目标机本地运行、绝不 sudo（本机缺 flatpak 二进制时 fail fast） |
| XDG_DATA_DIRS | Flatpak 平台 Home service | `$XDG_DATA_DIRS:$HOME/.local/share/flatpak/exports/share`（追加不覆盖；launcher 经此发现 desktop entries） |
| desktop shadows | selected Flatpak definition → Home files | optional 完整文件投影到 `~/.local/share/applications/<id>.desktop`，经 XDG precedence 覆盖 Flatpak export；只用于已审计为低变更率的 metadata 修正，完整文件 single-owner、不做字段 merge；当前 Steam 基线为 launcher 1.0.0.87，仅把多 main category 收敛为 `Game;` |
| fonts | `(guixcfg fonts model)` 单一事实源 | `%fonts` 进 Home（用户会话）与 System（greeter + Flatpak）profile；Flatpak 由 pinned `flatpak-fix-fonts-icons.patch` 把 system profile 的 `share/fonts` + store 闭包绑到沙箱 `/run/host/fonts` |
| portal | 现有 niri 栈（零新增） | niri home profile 三件套 + repo-owned `niri-portals.conf`；Flatpak 只是 portal client |
| Secret Service | 现有 gnome-keyring 栈 | Flatpak 应用默认无 secrets 权限；portal Secret 或 per-app override `session-bus` |

## Update policy（显式领域语义，弱于 Guix pin）

definition 的 update-policy 显式表达：

```scheme
(update-policy 'track-branch)                 ; 默认：跟随 branch
(update-policy (flatpak-commit-pin "<hex>"))  ; optional pin（必须注释理由）
```

该 commit pin 仅用于 application。extension 会进入 runtime 批量更新
路径，当前只允许 `track-branch`；声明 extension commit pin 会在 catalog
校验时 fail closed，而不是提供无法兑现的锁定语义。

只有 regression 规避 / 特殊版本要求 / 排查期才 pin。pin 不等价
Guix source pin：remote 可 prune 历史 commit、无自建 mirror——因此
**不设 mandatory lockfile、不自动记录 installed commit**。app pin
不隐含 runtime pin；不实现 Flatpak dependency lock。

## Non-goals

```text
不把 Flatpak 做成 Guix package / generation
不做 system-wide Flatpak（/var/lib/flatpak）
不做 transactional staging installation
不默认 pin 全部 OSTree commits、不建 mandatory lockfile
reconfigure 不联网；不自动 update / remove / purge
不持久化整个 ~/.var/app；data-nobackup 不承担 canonical bind
不写第二套 persistence engine；不另起 portal/keyring 栈
Flatseal 与 repo 不 merge-write 同一 declared override
不为主题一致写 per-app filesystem hacks
```

## 测试与验收

- 离线 suite：`tests/test-flatpak-{model,persistence,service,
  reconcile-exec}.scm`（模型/校验/plan/renderer fixture、persistence
  规则与命名空间回归、composition + 零 CLI 静态回归、fake binary
  运行时 argv 断言——全部 `--user`、sync 只增、drift fail、pin 两步、
  update 显式 refs、status 默认离线、network failure 干净传播）。
- VM acceptance（manual/online，不进默认套件）：reconfigure →
  binary 可用 → sync 加 remote → 装一个 app → Noctalia launcher
  可见 → reboot 零重下载 → `~/.var/app/<id>` 存活 → 中文字体可接受
  → portal（FileChooser/OpenURI/Screenshot 可行项）→ renderer 输出
  与 `flatpak override --show` 交叉验证。Flathub 因 proxy/CA 失败时
  记录 TLS 错误，不误判为架构失败，不关闭 GPG/TLS 验证。
