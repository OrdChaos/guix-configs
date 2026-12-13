;;; Virtual camera 内核能力（OBS Virtual Camera 的宿主机侧前提）。
;;;
;;; 事实（pinned obs 32.2.2，plugins/linux-v4l2/v4l2-output.c）：
;;; OBS 的虚拟摄像头不是用户态模拟，它要一个 v4l2loopback 设备：
;;;   loopback_module_loaded()    → /proc/modules 含 v4l2loopback；
;;;   loopback_module_available() → 已加载，或 `modinfo v4l2loopback'
;;;                                 成功；
;;;   loopback_module_load()      → pkexec modprobe v4l2loopback
;;;                                 exclusive_caps=1
;;;                                 card_label='OBS Virtual Camera'。
;;; 即模块已加载时 OBS 根本不调用 pkexec，直接用设备；只有未加载
;;; 时才尝试提权加载。Guix 下 pkexec 这条路径不可靠（pkexec 清空
;;; 环境后 modprobe 未必在 PATH，也没有 FHS /sbin），所以这里走
;;; 确定路径：
;;;   1. operating-system 的 kernel-loadable-modules 提供模块（由
;;;      linux-builder-service-type 以 #:linux kernel 实例化——针对
;;;      runtime kernel 编译，不是 upstream substitute 的版本）；
;;;   2. kernel-module-loader（host 的唯一实例，清单在
;;;      (guixcfg hosts common)）在 boot 时 modprobe v4l2loopback；
;;;   3. 加载选项经 /etc/modprobe.d/v4l2loopback.conf 固定为 OBS 自己
;;;      期望的那组（exclusive_caps=1 + card_label）。Guix 的 modprobe
;;;      wrapper 以 MODPROBE_OPTIONS="-C /etc/modprobe.d" 运行，
;;;      与 zram 的 options 机制同一条路径（pinned Guix 行为）。
;;;
;;; 为什么预加载而不是让 OBS 按需加载：OBS 按需路径依赖 pkexec +
;;; polkit 授权交互，且 modprobe 的可执行文件位置在提权环境里不可
;;; 假定；boot 预加载后 OBS 的 loopback_module_available() 直接为真。
;;; v4l2loopback 在 boot 时创建 /dev/videoN（无 producer 时因
;;; exclusive_caps=1 对 consumer 隐藏），对相机枚举无副作用。

(define-module (guixcfg system virtual-camera)
  #:use-module (gnu packages linux) ;v4l2loopback-linux-module
  #:use-module (gnu services) ;etc-service-type、simple-service
  #:use-module (guix gexp) ;plain-file
  #:export (%v4l2loopback-kernel-modules
            %v4l2loopback-module-names
            %v4l2loopback-modprobe-service))

;; operating-system 的 kernel-loadable-modules 字段值（模块本身）。
(define %v4l2loopback-kernel-modules
  (list v4l2loopback-linux-module))

;; kernel-module-loader 的模块名清单（host 组装进唯一实例）。
(define %v4l2loopback-module-names
  '("v4l2loopback"))

;; 加载选项：与 OBS 自己的 modprobe argv 一致（exclusive_caps 让设备
;; 只在 producer 激活时对 consumer 可见）。
(define %v4l2loopback-modprobe-service
  (simple-service 'v4l2loopback-modprobe-options
                  etc-service-type
                  `(("modprobe.d/v4l2loopback.conf"
                     ,(plain-file "v4l2loopback.conf"
                                  (string-append "options v4l2loopback "
                                                 "exclusive_caps=1 "
                                                 "card_label=\"OBS Virtual Camera\"\n"))))))
