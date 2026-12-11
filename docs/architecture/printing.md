# Printing

HP LaserJet 1020 的 CUPS 队列、foo2zjs 驱动和 USB firmware lifecycle。

## Owner 与范围

- **唯一 CUPS owner**：`(guixcfg system printing service)` 管理 CUPS 与
  declarative queue projection。`(guixcfg system printing laptop)` 是 Laptop
  的唯一 composition/inventory：它将型号模块导出的 queue facts 与 device
  services 一次性交给 `printing-services`，因此只有一个 cupsd instance。
- **型号 owner**：`(guixcfg system printing hp-laserjet-1020)` 只管理该型号的
  USB identity、PPD、firmware loader 与 udev rule，不创建 CUPS service。
- **host gating**：只有 Laptop host
  （`(guixcfg hosts lenovo-legion-y7000p)`）消费
  `%laptop-printing-services`。VM 不导入打印模块，因而没有 CUPS、foo2zjs
  或 HP firmware closure。
- **官方机制**：pinned Guix 的 `cups-service-type` 运行 cupsd 并将
  `foo2zjs` 加入其 ServerBin/DataDir union；本仓库不重写 CUPS。

## Firmware

LaserJet 1020 是 host-based printer，每次断电都会丢失 firmware。
`hp-laserjet-1020-firmware` 由 Virelith 提供：它固定下载 HP 官方 Windows
installer，提取唯一必要的 `hp1020.img`，再用 free `foo2zjs` 的
`arm2hpdl` 转换成 `sihp1020.dl`。Windows driver 本身不进入 output。

USB `03f0:2b17` 出现时，`80-hp-laserjet-1020-firmware.rules` 运行一个
store-backed `program-file`：短暂等待 USB settle，然后通过 CUPS 的 USB
backend 上传 `sihp1020.dl`。这是设备 lifecycle，不是 CUPS queue state；
它不依赖 cupsd 已启动。

上传在 fork 出的子进程里执行（udev 只等规则的直接子进程）。子进程把
0/1/2 重定向到 `/dev/null` 而**不是** `close-fdes`：Guile 的 `system*`
在标准 fd 关闭时返回 127（exec 失败），上传会静默失败——此前每次打印机
上电固件都没上去就是这个原因。

## Queue Projection

`hp-laserjet-1020-queue` 是单一 queue inventory，声明：

- queue name：`hp-laserjet-1020`；
- URI：`usb://HP/LaserJet%201020`；
- PPD：foo2zjs 的 `HP-LaserJet_1020.ppd.gz`；
- default：`media-default=A4`。

`printing-queues` 是依赖 `cups` 的 Shepherd one-shot service。每次 boot
或 reconfigure 都调用 `lpadmin`，把上述 inventory 投影到运行中的 cupsd。
因此 `/etc/cups/printers.conf` 和 CUPS 复制的 PPD 是 ephemeral root 上的
derived state，绝不加入 persistent storage，也不存在第二个 queue writer。

cups service 以 `make-forkexec-constructor` 启动 cupsd，进程一 fork 出来就
返回，此时 socket 尚未监听。投影程序先用 `lpstat -o` 轮询调度器（连接失败
时它退出码非零；最多等 60 秒，`%cups-ready-timeout-seconds`），就绪后再
执行 `lpadmin`；否则 `lpadmin` 会与 cupsd 启动竞态，失败后 one-shot 不重试，
开机后可能一个队列都没有。

## Device Node Group

CUPS 用 `files-configuration` 的 `group` 身份执行 filter 与 backend。本仓库
的 DupriMan 队列需要 CUPS 进程组等于 bridge 组（`dupriman-<user>`），
才能读写 `/run/dupriman/<user>/responses`。但内核把 `/dev/usb/lp*` 建成
`root:lp` 0660：当 CUPS 组不是 `lp` 时，usb backend 打不开设备，
`lpinfo -v` 不显示打印机，打印作业永远停在 `connecting-to-device` 的
设备匹配重试里（usb-unix backend 匹配不到 URI 时每 5 秒无限重试）。

`printing-services` 因此安装 `70-cups-printer-device-group.rules`：把
`usbmisc` 的 `lp[0-9]*` 节点 `GROUP=` 设成同一个 CUPS 组、`MODE=0660`。
组名从传入的 `files-configuration` 派生（`(guixcfg system printing
service)` 的 `files-configuration-group`），不硬编码。

## DupriMan 弹窗（图形会话进程）

`dupriman prompt` 是手动双面打印的确认弹窗守护进程，属于**图形会话内的
长期进程**，由 niri session 拥有（`apps/niri/common.kdl` 的
`spawn-at-startup "dupriman" "prompt"`；上游 `dupriman prompt --help`
也写明由会话管理器监管）。GTK 窗口需要会话的 `WAYLAND_DISPLAY` 与
D-Bus 会话环境；Home Shepherd 进程没有这些变量，做成 Home Shepherd
服务时守护进程会启动即失败（`~/.local/state/shepherd/
dupriman-prompt.log` 里的 "GTK initialization failed"），发到
`dupriman-duplex` 的作业就会一直等待翻页确认。

## Queue Projection Authentication

`printing-queues` invokes `lpadmin` through `/var/run/cups/cups.sock`, never
through a TCP listener.  CUPS authenticates the root-owned one-shot using its
local authorization certificate or Unix-socket peer credentials, then applies
the normal `@SYSTEM` administrator policy.  Other local processes can prove
only their own identity and remain subject to that policy.

Keep Guix's default CUPS policy.  In particular, do not use `Satisfy any` to
work around authentication and do not add a network `Listen` directive unless
remote printing is an explicit, separately reviewed requirement.

## Filter Helpers

The HP PPD's legacy `foomatic-rip` filter invokes CUPS's six-argument
`pdftops` ABI filter and the `foo2zjs-wrapper` by name.  The pinned Guix
`cups-filters` package hard-codes `/usr/bin/pdftops` inside that ABI filter,
which does not exist on Guix.  The printing service replaces the package with
a narrow variant that uses Poppler's immutable store path and gives
`foomatic-rip` CUPS's filter union through `CUPS_SERVERBIN`.  It does not set
the daemon-wide `PATH`, preserving CUPS's ServerBin filter and backend lookup
paths.

## Adding A Model

新增型号时，在 `modules/guixcfg/system/printing/<vendor>-<model>.scm` 导出：

- 一个或多个 `<printer-queue>`；
- 可选的 `%<model>-device-services`，仅用于 USB firmware、udev 或其他
  型号特有硬件 lifecycle。

然后只修改 `modules/guixcfg/system/printing/laptop.scm`，将 queues 加入其
唯一 `printing-services` 调用，并合并可选 device services。不得从型号模块
再次调用 `printing-services`，否则会产生第二个 CUPS owner。queue 名称、PPD、
driver packages 和默认选项都由 model module 声明；generic service 会校验 queue
名称唯一性并去重 driver packages。

可自由打印的 firmware/driver 使用 Guix package；厂商专有 firmware 或需从
官方 installer 提取的 blob 放在 Virelith 的 vendor/model package module（当前为
`(virelith packages hp-printers)`），由型号模块以 `file-append` 引用。这样
来源、hash、license 和转换逻辑属于 package channel，CUPS 配置仓库只保留硬件
integration 事实。

## 运行期验证

实机接上打印机后：

```sh
lsusb
lpinfo -v
lpstat -p -d
lp -d hp-laserjet-1020 /path/to/test.pdf
```

`lpinfo -v` 应确认 CUPS 实际发现的 URI 与 inventory 一致；若硬件报告的
URI 不同，应只修改型号模块中的 `%hp-laserjet-1020-device-uri`，不改
generic queue mechanism。`ls -l /dev/usb/lp*` 应显示节点组等于 CUPS 的
`files-configuration` 组（Laptop 上是 `dupriman-<user>`）；若仍是
`root:lp`，说明 `70-cups-printer-device-group.rules` 没有生效，打印会
卡在 `connecting-to-device`。`/var/log/messages`（syslogd）可用于检查
udev firmware loader 的执行与报错。

## 非目标

- 网络、IPP 或共享打印机；CUPS 仅保留 pinned service 的默认本地监听；
- 打印作业历史与配置持久化；
- 非 HP LaserJet 1020 型号。新型号应新增自己的 model module，并复用
  `printing-services` 与 `<printer-queue>`。
