;;; display-color application unit: per-host display calibration.
;;;
;;; 单一 gamma owner：niri session 经 wlr-gamma-control 启动
;;; wlr-vcgt-loader，加载本机面板的出厂 ICC VCGT。Noctalia night light
;;; 必须保持 disabled——同一个 output 只能有一个 gamma-control client。
;;;
;;; ICC 是 Lenovo ColorCalibration 下发的逐面板出厂校准数据
;;; （AUO C1A5 / B160QAN03.L），不是通用软件资源；留在本仓库的 host
;;; variant，不进 virelith 共享频道。host 层只做 logical selection；本
;;; application 拥有 variant 文件，loader 包由 virelith 提供（package
;;; pin、source/hash/license 在 virelith 维护）。
;;;
;;; prior-art 审计：niri 26.04 没有 color-management 协议，只有
;;; wlr-gamma-control（PR #240）；Noctalia 的 night light 是仓库里现有
;;; 的唯一 gamma-control owner，但它只支持 Kelvin。这里复用同一协议，
;;; 用显示器的出厂 VCGT 替代 7000K 近似。若未来 niri 支持
;;; wp_color_management / ICC profile，再评估官方化。
;;;
;;; lifecycle：fragment 由 niri config.kdl include，经
;;; spawn-sh-at-startup 启动；loader 常驻，退出时 shell 循环重启（覆盖
;;; 输出重新枚举/热插拔）。app 本身不注册 Home Shepherd service、不写
;;; persistence、不持有 secret。

(define-module (guixcfg apps display-color definition)
  #:use-module (guix gexp) ;local-file
  #:use-module (guixcfg apps model) ;application
  #:use-module (virelith packages wlr-vcgt-loader)
  #:export (%display-color))

(define %display-color
  (application (name 'display-color)
               (home-packages (list wlr-vcgt-loader))
               (configuration-variants
                (list (application-configuration-variant
                       (name 'lenovo-legion-y7000p)
                       (files
                        `(("niri/display-color.kdl"
                           ,(local-file
                             "variants/lenovo-legion-y7000p.kdl"
                             "niri-display-color.kdl"))
                          ("display-color/lenovo-legion-y7000p.icm"
                           ,(local-file
                             "variants/lenovo-legion-y7000p.icm"
                             "display-color-lenovo-legion-y7000p.icm")))))))))
