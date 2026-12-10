;;; LibreWolf application unit：隐私加固 Firefox 分支 + 日本伪装 profile。
;;;
;;; 来源（pinned guix 审计）：librewolf 定义于 (gnu packages librewolf)，
;;; 版本由源构建（Firefox + LibreWolf 补丁），有官方 substitute（无需本地
;;; 编译）。它安装 bin/librewolf、share/applications/librewolf.desktop 和
;;; share/icons/hicolor/*/librewolf.png（install-icons 阶段）。
;;;
;;; 为什么需要 wrapper：LibreWolf 默认 profile 目录名是随机的
;;; （<random>.default-release），无法声明式投影 user.js。librewolf-jp
;;; 包装器固定 profile 到 $XDG_CONFIG_HOME/librewolf/profile（持久化），
;;; 每次启动把本目录的 user.js 复制进去（声明式 prefs 的单一 authority），
;;; 导出 TZ=Asia/Tokyo 后用 -profile 启动。
;;;
;;; 伪装策略（user.js；目标 IP 64.83.51.235 = Tokyo, JP）：
;;;   - intl.accept_languages = ja-JP,ja,en-US,en（站点看到的语言）；
;;;   - 时区 Asia/Tokyo：RFP 的 JSDateTimeUTC 会把时区硬编码成 UTC，
;;;     故改用 granular FPP（privacy.fingerprintingProtection）并
;;;     -JSDateTimeUTC 排除时区目标，让浏览器报告 TZ 指定的 JST；
;;;   - 定位 Tokyo（35.617, 139.7486）：geo.provider.network.url 用
;;;     data URL 静态返回，关掉 GeoClue；permissions.default.geo=1
;;;     让站点直接拿到伪装坐标；
;;;   - IPv6：network.dns.disableIPv6=true（不做 AAAA 解析 → 不建 IPv6 连接）。
;;;
;;; 持久化边界：只持久化 ~/.config/librewolf/profile（profile，重要用户
;;; 数据）；~/.config/librewolf/user.js 是 repo-owned store symlink（只读；
;;; 应用改写它会 fail closed，符合单 authority）。
;;;
;;; 职责边界（AGENT.md §Application layer）：本模块只声明“librewolf 是
;;; 什么”——package wrapper + 声明式 user.js + persistence；不实现第二套
;;; 部署逻辑。

(define-module (guixcfg apps librewolf definition)
  #:use-module (gnu home services) ;home-files-service-type
  #:use-module (gnu services) ;simple-service
  #:use-module (gnu packages bash) ;bash-minimal
  #:use-module (gnu packages librewolf) ;librewolf
  #:use-module (guix build-system trivial)
  #:use-module (guix gexp) ;local-file
  #:use-module ((guix licenses) #:prefix license:)
  #:use-module (guix packages)
  #:use-module (guix records)
  #:use-module (guixcfg apps model) ;application
  #:use-module (guixcfg system application-persistence) ;rule
  #:export (%librewolf))

;; LibreWolf wrapper：固定 profile + 声明式 user.js + TZ。
(define librewolf-jp
  (package
    (name "librewolf-jp")
    (version (package-version librewolf))
    (source #f)
    (build-system trivial-build-system)
    (arguments
     (list
      #:modules '((guix build utils))
      #:builder
      #~(begin
          (use-modules (guix build utils))
          (let* ((out (assoc-ref %outputs "out"))
                 (bin (string-append out "/bin"))
                 (apps (string-append out "/share/applications"))
                 (librewolf (assoc-ref %build-inputs "librewolf"))
                 (bash (assoc-ref %build-inputs "bash-minimal")))
            (mkdir-p bin)
            (call-with-output-file (string-append bin "/librewolf-jp")
              (lambda (port)
                (format port "#!~a/bin/bash~%" bash)
                (format port "PROFILE=\"${XDG_CONFIG_HOME:-$HOME/.config}/librewolf/profile\"~%")
                (format port "mkdir -p \"$PROFILE\"~%")
                (format port "USERJS=\"${XDG_CONFIG_HOME:-$HOME/.config}/librewolf/user.js\"~%")
                (format port "if [ -f \"$USERJS\" ]; then cp -f \"$USERJS\" \"$PROFILE/user.js\"; fi~%")
                (format port "export TZ=Asia/Tokyo~%")
                (format port "exec ~a/bin/librewolf -profile \"$PROFILE\" \"$@\"~%"
                        librewolf)))
            (chmod (string-append bin "/librewolf-jp") #o555)
            (mkdir-p apps)
            (call-with-output-file (string-append apps "/librewolf-jp.desktop")
              (lambda (port)
                (format port "[Desktop Entry]~%")
                (format port "Name=LibreWolf (Japan)~%")
                (format port "GenericName=Web Browser~%")
                (format port "Exec=~a/bin/librewolf-jp %u~%" out)
                (format port "Icon=librewolf~%")
                (format port "Type=Application~%")
                (format port "Categories=Network;WebBrowser;~%")))
            ;; Reuse LibreWolf's own themed icon (dependency output).
            (when (file-exists? (string-append librewolf "/share/icons"))
              (copy-recursively (string-append librewolf "/share/icons")
                                (string-append out "/share/icons")))))))
    (inputs (list librewolf bash-minimal))
    (synopsis "LibreWolf launcher with a fixed Japan-spoofing profile")
    (description
     "This wrapper launches LibreWolf with a fixed, persistent profile and
re-applies the declarative Japan-spoofing @file{user.js} on every start.")
    (license license:mpl2.0)
    (home-page "https://librewolf.net/")))

(define %librewolf
  (application
   (name 'librewolf)
   (home-packages (list librewolf-jp))
   (home-services
    (list (simple-service 'librewolf-user-js
                          home-files-service-type
                          `((".config/librewolf/user.js"
                             ,(local-file "user.js"))))))
   (persistence
    (list (application-persistence-rule
           (name 'profile)
           (backing "librewolf/profile")
           (consumer ".config/librewolf/profile")
           (exposure 'bind-directory)
           (lifecycle 'application-owned))))))
