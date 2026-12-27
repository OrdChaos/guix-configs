;;; niri 配置拆分测试（任务架构调整落地）：config.kdl 薄入口、
;;; common.kdl application-owned 通用配置、host.kdl 由 niri 的
;;; 'laptop configuration variant 解析安装（host 只做 logical
;;; selection）、VM 无 selection 语义、noctalia.kdl ownership 唯一、
;;; 主机/FHS 硬编码审计，以及（store 中存在 pinned niri 二进制时）
;;; niri validate 对最终配置树的真实解析验证。

(use-modules (guix store) ;open-connection
             (guix monads)
             (guix derivations)
             (guix packages) ;package-name、package?
             (guix gexp) ;plain-file
             (guix build utils) ;find-files
             (gnu home) ;home-environment
             (gnu home services) ;home-files-service-type
             (gnu services) ;service-kind、service-value
             (guixcfg apps model)
             (guixcfg apps niri definition)
             (guixcfg apps selection)
             (guixcfg home user)
             (guixcfg hosts lenovo-legion-y7000p)
             (ice-9 rdelim) ;read-string
             (ice-9 ftw) ;scandir
             (srfi srfi-1)
             (srfi srfi-64))

(test-runner-current (test-runner-simple))

(test-begin "niri-config")

;; ── 读取 helper ─────────────────────────────────────────────
(define (read-file p)
  (call-with-input-file p
    (lambda (port)
      (read-string port))))

(define %config-kdl
  (read-file "modules/guixcfg/apps/niri/config.kdl"))
(define %common-kdl
  (read-file "modules/guixcfg/apps/niri/common.kdl"))
;; laptop-specific KDL 由 niri application colocate（variants/）。
(define %host-kdl
  (read-file "modules/guixcfg/apps/niri/variants/laptop.kdl"))

(define (text-contains-any? text words)
  (any (lambda (w)
         (string-contains text w)) words))

;; ── 1. config.kdl 是薄入口：include 三件套、无行为内容 ───────
(test-assert "config.kdl includes common.kdl"
             (string-contains %config-kdl "include \"common.kdl\""))
(test-assert "config.kdl includes host.kdl as optional"
             (string-contains %config-kdl "include \"host.kdl\" optional=true"))
(test-assert "config.kdl includes noctalia.kdl as optional"
             (string-contains %config-kdl
                              "include \"noctalia.kdl\" optional=true"))
(test-assert "config.kdl includes display-color.kdl as optional"
             (string-contains %config-kdl
                              "include \"display-color.kdl\" optional=true"))
(test-assert "config.kdl contains no behavior nodes (thin entrypoint)"
             ;; 检查顶层节点形态（注释中的说明文字不算）。
             (not (text-contains-any? %config-kdl
                                      '("binds {" "spawn-at-startup"
                                        "layout {" "input {" "output {"
                                        "debug {"))))

;; ── 2. common.kdl：无机器事实残留 ───────────────────────────
(test-assert "common.kdl has no DRM device references"
             (not (text-contains-any? %common-kdl
                                      '("render-drm-device"
                                        "ignore-drm-device" "/dev/dri"))))
(test-assert "common.kdl has no fixed output name"
             (not (text-contains-any? %common-kdl
                                      '("eDP-1" "Virtual-1" "DP-1" "HDMI-A-1"))))
(test-assert "common.kdl has no host identifier"
             (not (string-contains %common-kdl "laptop")))

;; ── 3. host.kdl（laptop 源文件）：机器事实、无通用行为 ───────
(test-assert "host.kdl forces the Intel render node"
             (string-contains %host-kdl
              "render-drm-device \"/dev/dri/by-path/pci-0000:00:02.0-render\""))
(test-assert "host.kdl ignores the NVIDIA dGPU"
             (string-contains %host-kdl
              "ignore-drm-device \"/dev/dri/by-path/pci-0000:01:00.0-card\""))
(test-assert "host.kdl pins the internal display output"
             (and (string-contains %host-kdl "output \"eDP-1\"")
                  (string-contains %host-kdl "mode \"2560x1600@165.040\"")
                  (string-contains %host-kdl "scale 1.4")))
(test-assert "host.kdl has no application-generic behavior"
             ;; 检查顶层节点形态（注释里的单词不算）。
             (not (text-contains-any? %host-kdl
                                      '("binds {" "input {" "layout {"
                                        "animations {" "spawn-at-startup"))))

;; ── 4. 主机/FHS 硬编码审计（任务测试 13）────────────────────
(define %all-niri-kdl
  (map read-file
       (find-files "modules/guixcfg/apps/niri" "\\.kdl$")))

(test-assert "no /home/ literal in any niri config or host kdl"
             (not (any (lambda (s)
                         (string-contains s "/home/"))
                       (append %all-niri-kdl
                               (list %host-kdl)))))
(test-assert "no /usr/lib literal in any niri config or host kdl"
             (not (any (lambda (s)
                         (string-contains s "/usr/lib"))
                       (append %all-niri-kdl
                               (list %host-kdl)))))
(test-assert "no developer username in any niri config or host kdl"
             (not (any (lambda (s)
                         (string-contains s "ordchaos"))
                       (append %all-niri-kdl
                               (list %host-kdl)))))

;; ── 5. common.kdl 无 gnome-keyring（GK5 语义延伸）───────────
(test-assert "common.kdl has no gnome-keyring spawn"
             ;; GK5 语义：keyring daemon 的 owner 是 Home Shepherd
             ;; 服务，niri 不得 spawn（头注释中"已移除"记录不算）。
             (not (string-contains %common-kdl
                                   "spawn-at-startup \"gnome-keyring")))

;; ── 5b. sunshine 的 session owner 是 niri spawn-at-startup ──
(test-assert "common.kdl spawns sunshine (session-owned streaming host)"
             (string-contains %common-kdl "spawn-at-startup \"sunshine\""))

;; ── 6. noctalia.kdl ownership：entrypoint 只 include，不安装 ─
(test-assert "config.kdl includes noctalia.kdl (entrypoint contract)"
             (string-contains %config-kdl "include \"noctalia.kdl\""))

;; ── 7. niri application 贡献：config.kdl + common.kdl ───────
(define %niri-config-value
  (service-value (find (lambda (s)
                         (eq? 'niri-config
                              (service-type-name (service-kind s))))
                       (application-home-services %niri))))

(test-assert "niri application installs no host.kdl (variant-resolved)"
             (not (assoc ".config/niri/host.kdl" %niri-config-value)))

;; ── 8. host 层组合：laptop 只做 logical selection，generic
;;     resolver 把 niri 'laptop variant 解析进 home ───────────
(test-assert "laptop selects niri/laptop and display-color/lenovo-legion-y7000p (logical only)"
             (equal? '((niri laptop)
                       (display-color lenovo-legion-y7000p))
                     (map (lambda (s)
                            (list (application-configuration-selection-application
                                   s)
                                  (application-configuration-selection-variant
                                   s)))
                      %lenovo-legion-y7000p-application-configuration-selections)))
(test-assert
 "laptop home includes the application-configuration-files extension"
 (any (lambda (s)
        (eq? 'application-configuration-files
             (service-type-name (service-kind s))))
      (home-environment-services %lenovo-legion-y7000p-guix-home)))
(test-assert
 "default home (VM) has no application-configuration-files extension"
 (not (any (lambda (s)
             (eq? 'application-configuration-files
                  (service-type-name (service-kind s))))
           (home-environment-services %guix-home))))

;; ── 9. lower 验证：laptop 与 VM 的最终配置目录 ──────────────
(define (lower-xdg-home selection-services)
  "lower 含 niri-config + SELECTION-SERVICES（resolver 输出）的
合成 home（无包，只装配置文件），返回输出目录。"
  (let* ((store (open-connection))
         (home (home-environment
                 (packages '())
                 (services
                  (append selection-services
                          (list (find (lambda (s)
                                        (eq? 'niri-config
                                             (service-type-name (service-kind
                                                                 s))))
                                      (application-home-services %niri)))))))
         (drv (run-with-store store
                              (lower-object home))))
    (build-derivations store
                       (list drv))
    (derivation->output-path drv)))

(define %laptop-config-dir
  (string-append (lower-xdg-home (application-configuration-selections->home-services
                                  %lenovo-legion-y7000p-application-configuration-selections))
                 "/files/.config/niri"))

(define %vm-config-dir
  (string-append (lower-xdg-home '()) "/files/.config/niri"))

(test-assert "laptop config dir contains config.kdl + common.kdl + host.kdl"
             (and (file-exists? (string-append %laptop-config-dir
                                               "/config.kdl"))
                  (file-exists? (string-append %laptop-config-dir
                                               "/common.kdl"))
                  (file-exists? (string-append %laptop-config-dir "/host.kdl"))))

(test-assert
 "laptop config dir contains display-color.kdl and the panel ICC"
 (and (file-exists? (string-append %laptop-config-dir
                                   "/display-color.kdl"))
      (file-exists? (string-append (dirname %laptop-config-dir)
                                   "/display-color/lenovo-legion-y7000p.icm"))))

;; ── 10. niri portal backend policy（niri-portals.conf）────────
;; FileChooser 不覆盖、走 default=gnome;gtk 的 gnome 后端：
;; xdg-desktop-portal-gnome 把 FileChooser 委托给 Nautilus（对话框
;; present 前设置 xdg-foreign 父窗口 → niri 浮窗）。此前
;; FileChooser=gtk 的 loupe "对象上没有接口"根因是会话环境
;; XDG_SESSION_TYPE=tty（greetd source_profile=true 让
;; on-first-login/会话 dbus 先于官方 wrapper 的 wayland 生效，
;; gnome 后端 settings-only）——根因已由系统层 desktop.scm
;; source-profile? #f 修复（tests/test-desktop.scm D1b）；gtk 后端
;; 的 GTK3 对话框父窗口晚于映射，niri 初始分类看不到父窗口 →
;; 平铺成整列，因此不再显式 gtk。default 保持 Niri upstream 的
;; gnome;gtk；Secret 保持 gnome-keyring。文件落在
;; ~/.config/xdg-desktop-portal/niri-portals.conf
;; （XDG_CURRENT_DESKTOP=niri 时最高优先级）。
(define %niri-portals-file-like
  ;; home-files service value 条目是 (target file-like) 两元素列表；
  ;; assoc-ref 返回 cdr = (file-like) 单元素列表。
  (car (assoc-ref (service-value (find (lambda (s)
                                         (eq? 'niri-config
                                              (service-type-name (service-kind
                                                                  s))))
                                       (application-home-services %niri)))
                  ".config/xdg-desktop-portal/niri-portals.conf")))

(define %niri-portals-text
  (let* ((store (open-connection))
         (out (run-with-store store
                              (lower-object %niri-portals-file-like))))
    ;; plain-file lower 直接得到 store 路径字符串（无 derivation）。
    (read-file (if (string? out) out
                   (begin
                     (build-derivations store
                                        (list out))
                     (derivation->output-path out))))))

(test-assert "niri-portals.conf is declared in niri home-files config"
             (and %niri-portals-file-like #t))

(test-assert "niri-portals.conf default stays gnome;gtk"
             (string-contains %niri-portals-text "default=gnome;gtk;"))

(test-assert "niri-portals.conf FileChooser is NOT overridden to gtk"
             ;; gnome 后端 → Nautilus 委托链（present 前设父窗口，
             ;; niri 正常浮窗）；gtk 覆盖只在 XDG_SESSION_TYPE=tty
             ;; 根因（desktop.scm D1b）存在时是权宜，且其 GTK3 对话框
             ;; 会平铺成整列。根因修复后不再需要。
             (not (string-contains %niri-portals-text
                   "org.freedesktop.impl.portal.FileChooser=gtk;")))

(test-assert "niri-portals.conf Secret stays gnome-keyring"
             (string-contains %niri-portals-text
              "org.freedesktop.impl.portal.Secret=gnome-keyring;"))

(test-assert "niri-portals.conf routes Print to the GTK3 backend"
             ;; Guix 的 gtk4 未编 CUPS print backend：gnome 后端的 GTK4
             ;; 打印对话框列不出打印机。gtk 后端是 GTK3 + CUPS backend。
             (string-contains %niri-portals-text
                              "org.freedesktop.impl.portal.Print=gtk;"))

(test-assert "niri-portals.conf keeps ScreenCast on gnome (default chain)"
             ;; 没有把 default 收窄为 gtk——ScreenCast/Screenshot
             ;; 继续由 default=gnome;gtk; 的 gnome 优先承担。
             (not (string-contains %niri-portals-text "default=gtk")))

(test-assert "VM config dir contains config.kdl + common.kdl, no host.kdl"
             (and (file-exists? (string-append %vm-config-dir "/config.kdl"))
                  (file-exists? (string-append %vm-config-dir "/common.kdl"))
                  (not (file-exists? (string-append %vm-config-dir "/host.kdl")))))

(test-assert
 "VM config dir has no display-color fragment or panel ICC"
 (and (not (file-exists? (string-append %vm-config-dir
                                        "/display-color.kdl")))
      (not (file-exists? (string-append (dirname %vm-config-dir)
                                        "/display-color/lenovo-legion-y7000p.icm")))))

(test-assert "neither config dir installs noctalia.kdl (runtime-owned)"
             (and (not (file-exists? (string-append %laptop-config-dir
                                                    "/noctalia.kdl")))
                  (not (file-exists? (string-append %vm-config-dir
                                                    "/noctalia.kdl")))))

(test-assert
 "installed host.kdl content matches the repo source byte-for-byte"
 (equal? %host-kdl
         (read-file (string-append %laptop-config-dir "/host.kdl"))))

;; ── 9b. Xwayland satellite 前置条件（2026-09 根因修复）───────
;; niri 26.x 对已存在的 /tmp/.X11-unix 要求 group+other 可写 +
;; sticky；自己创建时 mkdir(1777) & ~umask = 1755 → 重登录循环
;; 禁用 Xwayland。session wrapper 每次启动前幂等收敛 1777。
(test-assert
 "niri session wrapper converges /tmp/.X11-unix to 1777 before exec (Xwayland satellite prerequisite)"
 (let ((s (read-file "modules/guixcfg/apps/niri/definition.scm")))
   (and (string-contains s "\"/tmp/.X11-unix\"")
        (string-contains s "chmod")
        (string-contains s "#o1777"))))

;; ── 10. niri validate：真实解析最终配置树（store 有二进制时）─
(define (store-dirs-containing needle)
  (or (false-if-exception (scandir "/gnu/store"
                                   (lambda (d)
                                     (string-contains d needle))))
      '()))

(define (find-niri-binary)
  "store 中 niri 的可执行路径；优先派生包 niri-virtual-output（含
create-virtual 支持），其次 pinned niri-26.04。都不存在时返回 #f
（测试跳过 validate 组，不依赖公网/构建）。"
  (find (lambda (d)
          (file-exists? (string-append "/gnu/store/" d "/bin/niri")))
        (append (store-dirs-containing "-niri-virtual-output-26.04")
                (store-dirs-containing "-niri-26.04"))))

(define %niri-binary
  (and=> (find-niri-binary)
         (lambda (d)
           (string-append "/gnu/store/" d "/bin/niri"))))

(define (command-success? cmd)
  "system 的退出状态解码（兼容 wait status 与直接退出码两种形态）。"
  (let ((st (system cmd)))
    (cond
      ((eq? st #f)
       #f)
      ((not (number? st))
       #f)
      ((zero? st)
       #t)
      (else (let ((v (false-if-exception (status:exit-val st))))
              (and v
                   (zero? v)))))))

(if %niri-binary
    (begin
      (test-assert "niri validate: laptop config tree parses"
                   (command-success? (string-append %niri-binary
                                                    " validate -c "
                                                    %laptop-config-dir
                                                    "/config.kdl")))
      (test-assert "niri validate: VM config tree parses (no host.kdl)"
                   (command-success? (string-append %niri-binary
                                                    " validate -c "
                                                    %vm-config-dir
                                                    "/config.kdl"))))
    (test-skip "pinned niri binary not in store; validate skipped"))

;; ── 11. 单一 niri：profile 只装派生包 ───────────────────────
(define %niri-profile-packages
  (let* ((exts (service-type-extensions home-niri-session-service-type))
         (ext (find (lambda (e)
                      (eq? (service-extension-target e)
                           home-profile-service-type)) exts)))
    (and ext
         ((service-extension-compute ext)
          #t))))

(test-assert
 "niri session profile carries niri-virtual-output and no plain niri"
 (and %niri-profile-packages
      (find (lambda (p)
              (and (package? p)
                   (string=? (package-name p) "niri-virtual-output")))
            %niri-profile-packages)
      (not (find (lambda (p)
                   (and (package? p)
                        (string=? (package-name p) "niri")))
                 %niri-profile-packages))))

;; ── 12. 虚拟输出由 Sunshine 管理（不持久化）────────────────
(test-assert
 "niri config declares no virtual output (Sunshine owns its lifecycle)"
 (and (not (string-contains %common-kdl "output \"virtual\""))
      (not (string-contains %common-kdl "create-virtual"))
      (not (string-contains %host-kdl "output \"virtual\""))))

;; ── 13. 截图：先定格（wayfreeze 合成器 overlay），再在冻结帧上选区 ──
;; Print / Mod+Shift+S 让 wayfreeze 冻结屏幕，并在冻结完成后调用
;; satty-shot（apps/satty）做选区/截图/标注交接。不得回到「在活动画面上用
;; slurp 拖选」，也不得再把全屏 satty 当取景器（普通窗口会触发 niri 的
;; window-open/全屏过渡动画，而 overlay 不会）。
(define (count-substring needle haystack)
  (let loop
    ((start 0)
     (count 0))
    (let ((idx (string-contains haystack needle start)))
      (if idx
          (loop (+ idx
                   (string-length needle))
                (+ count 1)) count))))

(test-equal
 "region screenshot binds (Print, Mod+Shift+S) freeze via wayfreeze" 2
 (count-substring "--after-freeze-cmd" %common-kdl))
(test-equal "region screenshot binds hand off to the satty-shot helper" 2
            (count-substring "\"exec satty-shot $PPID\"" %common-kdl))
(test-assert
 "region screenshot does not open satty fullscreen as the viewfinder"
 (and (not (string-contains %common-kdl "--initial-tool crop"))
      (not (string-contains %common-kdl "--fullscreen current-screen"))))
(test-assert "region screenshot no longer drags on the live screen via slurp"
             (not (string-contains %common-kdl "region=\"$(slurp)\"")))
(test-end "niri-config")
