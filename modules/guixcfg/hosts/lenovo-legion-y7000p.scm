;;; Laptop 组装点（docs/README.md）。Host 负责组合硬件、存储 policy、
;;; boot 配置和服务。
;;;
;;; Host 是策略/选择层（inventory = facts / host = policy+selection /
;;; application = resource ownership+behavior / composition =
;;; resolution+assembly；docs/architecture/applications.md
;;; （Host-agnostic boundary））：对 application 只做 logical
;;; configuration variant selection——本模块不知道 variant 背后的
;;; 文件、目标路径或 source 位置（那些由 application 自己声明，
;;; generic (guixcfg apps selection) 解析）。application 层不读取
;;; 本模块，依赖方向保持 application ← host。
;;;
;;; 与 VM 的共享组装算法在 (guixcfg hosts common)。本模块只保留
;;; Laptop 的 policy 差异：
;;;   1. 网络：NetworkManager 默认 shepherd-requirement
;;;      '(wireless-daemon) + 显式 wpa-supplicant 实例（pinned Guix
;;;      不会自动实例化 wpa-supplicant-service-type）；
;;;   2. secrets：%lenovo-legion-y7000p-secrets = mihomo + applications；
;;;   3. home：%lenovo-legion-y7000p-guix-home（niri 'laptop variant selection +
;;;      laptop-only host capability %prime-run-wrapper + Flatpak PRIME
;;;      environment adapter）；
;;;   4. NVIDIA：最终 OS 套 nvidia-system-transformation（open kernel
;;;      module + dynamic boost；kernel 不被替换）。
;;;   5. Flatpak：selection 是全局用户软件 policy（所有设备一致）；
;;;      本 host 只叠加 NVIDIA PRIME managed override adapter。
;;;
;;; 构建（需要 machine facts，见 (guixcfg system file-systems) 头注释）：
;;;   GUIX_CONFIG_FACTS=<facts> GUILE_LOAD_PATH="$PWD/modules" \
;;;     GUILE_LOAD_COMPILED_PATH="$PWD/modules" \
;;;     guix time-machine -C channels.lock.scm -- system build \
;;;     -e '(@ (guixcfg hosts lenovo-legion-y7000p) %lenovo-legion-y7000p-os)'

(define-module (guixcfg hosts lenovo-legion-y7000p)
  #:use-module (gnu) ;operating-system、user-account、service 等
  #:use-module (gnu services base) ;pam-limits-service-type、guix-service-type、guix-configuration、modify-services
  #:use-module (gnu services desktop) ;upower-service-type
  #:use-module (gnu services linux) ;zram-device-service-type、zram-device-configuration
  #:use-module (gnu system pam) ;pam-limits-entry
  #:use-module (gnu home) ;home-environment（laptop home 组装）
  #:use-module (gnu services networking) ;network-manager-service-type、wpa-supplicant-service-type
  #:use-module (guixcfg storage model) ;host-storage-policy-keep-root-generations
  #:use-module ((guixcfg storage policies)
                #:prefix storage:)
  #:use-module (guixcfg hosts common) ;共享 host composition algorithm
  #:use-module (guixcfg inventory hosts) ;Host ID → hostname 单一映射
  #:use-module (guixcfg system graphics nvidia) ;nvidia-system-transformation（laptop 专属）
  #:use-module (guixcfg system power) ;TLP + tlp-pd（laptop 专属）
  #:use-module (guixcfg system bluetooth) ;BlueZ userspace + pairing state（laptop 专属）
  #:use-module (guixcfg system printing laptop) ;CUPS + physical-printer inventory（laptop 专属）
  #:use-module (guixcfg system firewall) ;host input firewall（laptop 专属）
  #:use-module (guixcfg users user) ;%primary-user（结构事实权威源）
  #:use-module (guixcfg home user) ;guix-home（挂入 system）
  #:use-module (guixcfg security secrets) ;secrets 部署机制
  #:use-module (guixcfg apps registry) ;%applications（secret composition root）
  #:use-module (guixcfg apps model) ;applications-secrets
  #:use-module (guixcfg apps selection) ;application-configuration-selection
  #:use-module (guixcfg system machine-state-persistence) ;machine-state binds
  #:use-module (guixcfg system network-manager-persistence) ;saved connection profiles
  #:use-module (guixcfg system mihomo service) ;%mihomo-secrets、%mihomo-data-persistence-rule
  #:use-module (guixcfg system tailscale service) ;Tailscale 客户端 + 首次入网
  #:use-module (guixcfg system tailscale config) ;%tailscale-login-server
  #:use-module (guixcfg system dns nm-dnsmasq) ;dnsmasq 专用账号配置
  #:export (%lenovo-legion-y7000p-storage-policy
            %lenovo-legion-y7000p-application-configuration-selections
            %lenovo-legion-y7000p-guix-home %lenovo-legion-y7000p-services
            %lenovo-legion-y7000p-user-services %lenovo-legion-y7000p-os))

;; 保留 host 模块原有导出名；实际 policy 放在纯存储模块中，避免早期
;; disk-install 为取 policy 而加载完整 OS/UKI/channel 依赖。
(define %lenovo-legion-y7000p-storage-policy
  storage:%lenovo-legion-y7000p-storage-policy)

;; laptop 对 application 的 logical variant selection。本模块只表达
;; "选什么"，不表达"装什么文件/装到哪里"——改变 niri 'laptop
;; variant 背后的文件或目标路径不要求修改这里。
(define %lenovo-legion-y7000p-application-configuration-selections
  (list (application-configuration-selection (application 'niri)
                                             (variant 'laptop))
        ;; 本机内屏的出厂 VCGT + niri session 启动片段；host 只选
        ;; logical variant，文件与 loader 包由 application 拥有。
        (application-configuration-selection (application 'display-color)
                                             (variant 'lenovo-legion-y7000p))))

;; seed 的 logical selection（同一 host-agnostic boundary）：Noctalia
;; 的锁屏 widget 布局绑定内屏 connector（eDP-1）与这块面板的尺寸，
;; 因此只在本机选 lenovo-legion-y7000p 变体（与 reconfigure 的 host
;; 标识一致）；未选中的 host（VM）用 app 声明的可移植 base seed。
(define %lenovo-legion-y7000p-seed-selections
  '((noctalia . lenovo-legion-y7000p)
    ;; laptop 有 Intel iGPU：编码走 VAAPI/iHD，避免 NVENC 拉升 dGPU 风扇。
    (sunshine . laptop)))

;; laptop 的 Guix Home 组合：默认 home + logical selections（由
;; generic resolver 解析为配置文件贡献）+ laptop-only host
;; capability：NVIDIA PRIME offload 的 host projection
;; （%prime-run-wrapper，Home profile 遮蔽 system profile 的
;; upstream nvidia-prime prime-run）与 Flatpak PRIME environment
;; adapter（%flatpak-prime-environment-overrides——只作用于
;; managed override，VM 传空 overlay 时不产生 __NV_* 变量）。
(define %lenovo-legion-y7000p-guix-home
  (let ((base (guix-home #:application-configuration-selections
               %lenovo-legion-y7000p-application-configuration-selections
               #:flatpak-environment-overrides
               %flatpak-prime-environment-overrides)))
    (home-environment
      (inherit base)
      (packages (cons %prime-run-wrapper
                      (home-environment-packages base))))))

;; laptop 的 runtime secrets：mihomo（模块持有，所有设备共用）+
;; tailscale（profile 级 reusable preauth key，仅首次入网）+
;; applications（registry 聚合）。无 VM 测试 sentinel（那是测试机专属）。
(define %lenovo-legion-y7000p-secrets
  (append %mihomo-secrets %tailscale-secrets
          (applications-secrets %applications)))

;; Machine-owned system state on the ephemeral root:
;;   - GUI-created NetworkManager keyfile profiles only (derived/volatile
;;     state under /var/lib/NetworkManager stays ephemeral);
;;   - BlueZ pairing state (/var/lib/bluetooth).
(define %laptop-additional-machine-state-rules
  (list %network-manager-connections-persistence-rule
        %laptop-bluetooth-persistence-rule %tailscale-data-persistence-rule))

(define %laptop-persistence
  (host-persistence #:additional-machine-state-rules
                    %laptop-additional-machine-state-rules
                    #:seed-selections %lenovo-legion-y7000p-seed-selections))

;; Wine may exceed the inherited 4096 descriptor limit while streaming game
;; resources.  Set both limits so the graphical PAM session passes 65536 to
;; Flatpak and its child Wine processes without requiring an app-specific hook.
(define %primary-user-pam-limits
  (list (pam-limits-entry (user-profile-name %primary-user)
                          'both
                          'nofile 65536)))

;; A single derivation gets useful compiler parallelism without exhausting the
;; laptop's memory during Qt and other large C++ builds.
(define %local-build-options
  '("--cores=6" "--max-jobs=1"))

(define %laptop-zram-configuration
  (zram-device-configuration (size "8G")
                             (compression-algorithm 'zstd)
                             (priority 100)))

(define %lenovo-legion-y7000p-services
  (modify-services (append (make-host-services
                            ;; 实机网络：NetworkManager（dnsmasq backend）+ 显式 wpa-supplicant。
                            ;; DNS 语义同 VM（docs/architecture/dns.md）：mihomo 占 127.0.0.1:53，
                            ;; NM dnsmasq 听 127.0.0.1:15353 提供 DHCP fallback；dnsmasq 以专用
                            ;; 稳定 UID 运行（mihomo TUN exclude-uid 引用）。
                            #:network-services (list (service
                                                      network-manager-service-type
                                                      (network-manager-configuration
                                                       (dns "dnsmasq")
                                                       (dnsmasq-configuration-files
                                                        (nm-dnsmasq-dnsmasq-configuration-files))))
                                                     (service
                                                      wpa-supplicant-service-type))
                            #:keep-root-generations (host-storage-policy-keep-root-generations
                                                     %lenovo-legion-y7000p-storage-policy)
                            #:persistence %laptop-persistence
                            ;; UPower publishes battery and charging state on the system bus for
                            ;; Noctalia.  It is a physical-laptop capability, not a VM service.
                            #:additional-system-services (append (list (service
                                                                        upower-service-type)
                                                                       (service
                                                                        pam-limits-service-type
                                                                        %primary-user-pam-limits)
                                                                       (service
                                                                        zram-device-service-type
                                                                        %laptop-zram-configuration))
                                                          ;; TLP + tlp-pd（离电功耗控制 + PPD 兼容 D-Bus 接口）。
                                                          %laptop-power-services
                                                          ;; BlueZ userspace（bluetoothd + org.bluez + udev）。
                                                          %laptop-bluetooth-services
                                                          ;; CUPS queue + HP LaserJet 1020 USB firmware loader.
                                                          %laptop-printing-services
                                                          ;; Host input firewall（default-deny + tailnet
                                                          ;; allow-all + LAN discovery；docs/architecture/
                                                          ;; network.md §8）。
                                                          (list (firewall-service))
                                                          ;; Tailscale 客户端 + 首次入网（profile 级 key）。
                                                          (tailscale-services
                                                           #:login-server
                                                           %tailscale-login-server
                                                           #:operator (user-profile-name
                                                                       %primary-user))))
                           ;; Activation precedes Shepherd's mounts and NetworkManager startup.
                           (list (network-manager-connections-persistence-service)))
    (guix-service-type config =>
                       (guix-configuration (inherit config)
                                           (extra-options %local-build-options)))))

;; 完整 user services（不含 account-databases 投影本身）。
(define %lenovo-legion-y7000p-user-services
  (make-host-user-services #:system-services %lenovo-legion-y7000p-services
                           #:persistence %laptop-persistence
                           #:secrets %lenovo-legion-y7000p-secrets
                           #:home-environment %lenovo-legion-y7000p-guix-home))

;; 基础 OS：与最终 %lenovo-legion-y7000p-os 完全相同，只是不含 account-databases
;; 投影与 NVIDIA transformation。仅用于折叠 account 列表。
(define %os-without-account-databases
  (make-base-host-operating-system #:host-name (host-name-for-id
                                                "lenovo-legion-y7000p")
                                   #:persistence %laptop-persistence
                                   #:user-services
                                   %lenovo-legion-y7000p-user-services))

;; 最终 OS：account fold + machine-identity + account-databases 投影，
;; 最后套 NVIDIA adapter（只改 kernel-arguments/packages/services，
;; kernel/initrd/firmware 原样保留——%kernel 仍是被选内核）。
(define %lenovo-legion-y7000p-os
  (make-host-operating-system %os-without-account-databases
                              #:final-transformation
                              nvidia-system-transformation))

;; 末尾裸表达式：让本文件同时是 guix system 的入口文件——
;; guix system init/reconfigure 加载文件时取最后一个顶层表达式的值
;; （daviwil 模式）。因此本文件既是模块
;; (guixcfg hosts lenovo-legion-y7000p)，又是入口：
;;   GUILE_LOAD_PATH="$PWD/modules" guix system init modules/guixcfg/hosts/lenovo-legion-y7000p.scm /mnt
%lenovo-legion-y7000p-os
