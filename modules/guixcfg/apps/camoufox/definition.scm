;;; Camoufox application unit：隐身 Firefox 浏览器（自建 virelith
;;; channel 提供的官方 Linux 预编译 release）。
;;;
;;; 来源（pinned virelith bc7cf49 审计）：camoufox 定义于
;;; (virelith packages camoufox)，v159.0-beta.43，copy-build-system。
;;; 包层职责：
;;;   - 解包官方 release zip（Firefox dist layout，根目录 camoufox-bin
;;;     等）到 lib/camoufox/；
;;;   - patch 出 camuffox-bin / gfxtest / updater 的 FHS interpreter
;;;     （/lib64/ld-linux-x86-64.so.2 → glibc），rpath 到 glibc + gcc
;;;     C++ runtime + $ORIGIN；
;;;   - 安装 bin/camoufox launcher，LD_LIBRARY_PATH 指向 bundled
;;;     Gecko libs + GTK/X11/ALSA/GLib 运行时。
;;; 配置层不自建 wrapper、不处理 patchelf/字体/运行时库。
;;;
;;; 数据目录（实测 release 冷启动写盘）：~/.camoufox/ 是 Firefox
;;; profile 根（profiles.ini、installs.ini、Profile Groups/、
;;; <profile>.default/）；~/.cache/camoufox/ 是 cache（startupCache/
;;; cache2/ 等可重建缓存）。
;;;
;;; 持久化边界：只持久化 ~/.camoufox/（profile，重要用户数据）；不
;;; 持久化 ~/.cache/camoufox/（derived cache，随 ephemeral HOME 消失）。
;;;
;;; 桌面集成：不安装 .desktop。Camoufox 面向浏览器自动化/AI agent，
;;; 典型由 camoufox-cli（Python/TypeScript driver）经 --profile 指定
;;; profile 启动，不是用户手动点开桌面的 GUI 浏览器；确需手动启动
;;; 时用 bin/camoufox。

(define-module (guixcfg apps camoufox definition)
  #:use-module (guix records)
  #:use-module (virelith packages camoufox) ;camoufox
  #:use-module (guixcfg apps model)
  #:use-module (guixcfg system application-persistence) ;application-persistence-rule
  #:export (%camoufox))

(define %camoufox
  (application (name 'camoufox)
               (home-packages (list camoufox))
               (persistence
                (list (application-persistence-rule
                       (name 'profile)
                       (backing "camoufox/profile")
                       (consumer ".camoufox")
                       (exposure 'bind-directory)
                       (lifecycle 'application-owned))))))
