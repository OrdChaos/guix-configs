;;; obs application unit：OBS Studio（录制/直播 GUI）。
;;;
;;; 桌面集成：.desktop 随 package 进 profile 的 share/applications
;;; （XDG_DATA_DIRS，launcher 自动发现）；不需要 app 侧 desktop entry
;;; 常量，也不自建 wrapper——Wayland/Qt5 platform、plugin 路径由
;;; pinned package 的 wrap-program（QT_PLUGIN_PATH/LD_LIBRARY_PATH）
;;; 负责。
;;;
;;; 屏幕采集链路（pinned obs 32.2.2 + niri 26.04 审计）：Wayland
;;; 下 OBS 的「屏幕采集 (PipeWire)」经 xdg-desktop-portal ScreenCast
;;; 走 niri 已实现的 org.gnome.Mutter.ScreenCast——portal 三件套与
;;; backend 策略由 apps/niri 提供（niri-portals.conf 的 gnome 默认
;;; 链），本模块不另起 portal。obs-wlrobs 对 niri 不适用
;;; （wlr-screencopy 是 wlroots 专用，niri 是 smithay），不声明。
;;;
;;; 虚拟摄像头不在此处：Linux 上的 OBS Virtual Camera 需要一个
;;; v4l2loopback 设备（宿主机内核能力），application 层只声明
;;; userspace contributions。模块/加载/选项归
;;; (guixcfg system virtual-camera)，由 host 组装消费。
;;;
;;; 持久化：~/.config/obs-studio 是纯用户可变状态（global.ini、
;;; user.ini、profiles/、scenes/、plugin_config/），OBS 运行时自行
;;; 改写——repo 不拥有其中任何文件，因此整目录 app-private bind 到
;;; /persist/data-app/obs-studio（不持久化整个 ~/.config）。
;;; 录像默认落 ~/Videos（user-persistence 已持久化），不做额外
;;; binding。

(define-module (guixcfg apps obs definition)
  #:use-module (gnu packages video) ;obs
  #:use-module (guix records)
  #:use-module (guixcfg apps model)
  #:use-module (guixcfg system application-persistence) ;rule
  #:export (%obs))

(define %obs
  (application (name 'obs)
               (home-packages (list obs))
               (persistence (list (application-persistence-rule
                                   (name 'config)
                                   (backing "obs-studio") ;backing root 相对
                                   (consumer ".config/obs-studio") ;HOME 相对
                                   (exposure 'bind-directory)
                                   (lifecycle 'application-owned))))))
