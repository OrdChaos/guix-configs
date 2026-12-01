;;; VM 最终 <operating-system> 组装点（docs/README.md）。
;;;
;;; 构建：GUILE_LOAD_PATH="$PWD/modules" GUILE_LOAD_COMPILED_PATH="$PWD/modules" \
;;;         guix time-machine -C channels.lock.scm -- system build \
;;;         -e '(@ (guixcfg hosts vm) %vm-os)'
;;;
;;; 与 Laptop 的共享组装算法在 (guixcfg hosts common)（services /
;;; user-services / 基础 OS / account fold + 最终 OS）。本模块只
;;; 保留 VM 的 policy 差异：
;;;   1. 网络：NetworkManager 空 shepherd-requirement（无 WiFi——
;;;      pinned 默认 requirement '(wireless-daemon) 会因缺服务
;;;      fail-fast），无 wpa-supplicant；
;;;   2. secrets：含 %vm-test-secrets（本测试机的机制 sentinel）；
;;;   3. home：默认 %guix-home（无 host variant selection、无 Flatpak
;;;      environment adapter——全局 Flatpak selection 跨设备一致）；
;;;   4. 无 NVIDIA/PRIME capability（nvidia-service-type 零贡献，
;;;      tests/test-nvidia.scm N6 断言）。

(define-module (guixcfg hosts vm)
  #:use-module (gnu) ;operating-system、user-account、service 等
  #:use-module (gnu services networking) ;network-manager-service-type
  #:use-module (guixcfg storage model) ;host-storage-policy-keep-root-generations
  #:use-module ((guixcfg storage policies)
                #:prefix storage:)
  #:use-module (guixcfg hosts common) ;共享 host composition algorithm
  #:use-module (guixcfg inventory hosts) ;Host ID → hostname 单一映射
  #:use-module (guixcfg users user) ;%primary-user（结构事实权威源）
  #:use-module (guixcfg home user) ;%guix-home（挂入 system）
  #:use-module (guixcfg security secrets) ;secret-decl
  #:use-module (guixcfg utils repository-source) ;repository-file（VM 测试 sentinel 密文）
  #:use-module (guixcfg apps registry) ;%applications（secret composition root）
  #:use-module (guixcfg apps model) ;applications-secrets
  #:use-module (guixcfg system mihomo service) ;%mihomo-secrets、%mihomo-data-persistence-rule
  #:use-module (guixcfg system tailscale service) ;Tailscale 客户端 + 首次入网
  #:use-module (guixcfg system tailscale config) ;%tailscale-login-server
  #:use-module (guixcfg system dns nm-dnsmasq) ;dnsmasq 专用账号配置
  #:export (%vm-storage-policy %vm-services %vm-test-secrets %vm-persistence
                               %vm-os))

;; 保留 host 模块原有导出名；实际 policy 放在纯存储模块中，避免早期
;; disk-install 为取 policy 而加载完整 OS/UKI/channel 依赖。
(define %vm-storage-policy
  storage:%vm-storage-policy)

;; VM 测试机的 secrets 机制 sentinel（不是 host-owned secret 层——
;; 只是这台测试机要部署的测试密文；密文归 tests/fixtures/secrets/，
;; 经 repository-file（仓库根相对）解析。laptop 等真实 host 不需要。
(define %vm-test-secrets
  (list (secret-decl (name 'test-system)
                     (scope 'system)
                     (domain 'login-critical)
                     (source (repository-file
                              "tests/fixtures/secrets/test-system.age"))
                     (target-name "test-system")
                     (owner-user "root")
                     (mode 256))
        (secret-decl (name 'test-user)
                     (scope 'user)
                     (domain 'login-critical)
                     (source (repository-file
                              "tests/fixtures/secrets/test-user.age"))
                     (target-name "test-user")
                     (owner-user (user-profile-name %primary-user))
                     (mode 384))))

;; seed 的 logical selection：VM 的锁屏 widget 绑定 Virtual-1 输出，
;; 因此选 Noctalia 的 'vm 变体；base seed 保持无 connector 字样。
(define %vm-seed-selections
  '((noctalia . vm)))

(define %vm-persistence
  (host-persistence #:seed-selections %vm-seed-selections
                    #:additional-machine-state-rules (list
                                                      %tailscale-data-persistence-rule)))

(define %vm-services
  (make-host-services
   ;; QEMU user-mode 网络（SLIRP：DHCP 10.0.2.15 / DNS 10.0.2.3）。
   ;; DNS 语义见 docs/architecture/dns.md：mihomo 占 127.0.0.1:53，
   ;; NM dnsmasq 听 127.0.0.1:15353 提供 DHCP fallback；以专用稳定 UID 运行。
   #:network-services (list (service network-manager-service-type
                                     (network-manager-configuration (dns
                                                                     "dnsmasq")
                                                                    (dnsmasq-configuration-files
                                                                     (nm-dnsmasq-dnsmasq-configuration-files))
                                                                    (shepherd-requirement '()))))
   #:keep-root-generations (host-storage-policy-keep-root-generations
                            %vm-storage-policy)
   #:persistence %vm-persistence
   ;; VM profile 也启用 Tailscale：首次启动自动入网；入网后行为与
   ;; laptop 一致（node identity 持久化 + 用户 up/down 开关）。
   #:additional-system-services (tailscale-services #:login-server
                                                    %tailscale-login-server
                                                    #:operator (user-profile-name
                                                                %primary-user))))

;; 完整 user services（不含 account-databases 投影本身）。
(define %vm-user-services
  (make-host-user-services #:system-services %vm-services
                           #:persistence %vm-persistence
                           #:secrets (append %vm-test-secrets %mihomo-secrets
                                             %tailscale-secrets
                                             (applications-secrets
                                              %applications))
                           #:home-environment (guix-home)))

;; 基础 OS：与最终 %vm-os 完全相同，只是不含 account-databases 投影。
;; 仅用于折叠 account 列表；真正启动用 %vm-os。
(define %os-without-account-databases
  (make-base-host-operating-system #:host-name (host-name-for-id "vm")
                                   #:persistence %vm-persistence
                                   #:user-services %vm-user-services))

;; 最终 OS：account fold + machine-identity + account-databases 投影
;; （共享组装算法，无 final transformation——VM 无 NVIDIA）。
(define %vm-os
  (make-host-operating-system %os-without-account-databases))

;; 末尾裸表达式：让本文件同时是 guix system 的入口文件——
;; guix system init/reconfigure 加载文件时取最后一个顶层表达式的值
;; （daviwil 模式）。因此本文件既是模块 (guixcfg hosts vm)，又是入口：
;;   GUILE_LOAD_PATH="$PWD/modules" guix system init modules/guixcfg/hosts/vm.scm /mnt
%vm-os
