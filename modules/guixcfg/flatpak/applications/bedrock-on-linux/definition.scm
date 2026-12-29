;;; BedrockOnLinux application definition（Flatpak；docs/architecture/flatpak.md
;;; （application model））。
;;;
;;; 自包含 definition：identity / Flatpak ref metadata / update policy /
;;; override policy / persistence intent 全部属于本文件；registry 只聚合，
;;; selection 只选择。上游以 FlatPark 发布 Flatpak（不是 Flathub），本仓库
;;; 已信任 (flatpark) remote。
;;;
;;; 选型事实：Minecraft Bedrock 没有官方 Linux 客户端。BedrockOnLinux 通过
;;; WineGDK/GDK-Proton 运行 Microsoft Store 的 Windows 版 Minecraft；flatpak
;;; 包安装上游 AppImage，运行时由用户自己的 Microsoft 账号完成 Store/Xbox
;;; 许可与游戏下载。它是社区封装，不是 Mojang/Microsoft 官方支持。
;;;
;;; update policy：'track-branch（上游按版本发布，launcher 自带引擎/修复
;;; 更新机制；仓库不 pin commit）。
;;;
;;; override policy：'external——上游 Flatpak manifest 已声明 X11 + Wayland、
;;; device=all、devel/multiarch 等运行 Wine/umu 所需的权限；GPU 选择由
;;; launcher 自身的 Settings > Advanced > Graphics card 管理，因此不需要
;;; NVIDIA adapter 或 repo-owned environment override。实机验证若发现额外
;;; 权限 delta，再按 flatpak.md 的 Flatseal 工作流转 managed-overrides。
;;;
;;; persistence：启动器、游戏和账号数据都在沙箱内
;;; ~/.var/app/io.github.wyze3306.BedrockOnLinux（data/bedrock-on-linux），
;;; 默认规则足够；无 extra-persistence、无 seeds。仓库不保存账号或许可密钥。

(define-module (guixcfg flatpak applications bedrock-on-linux definition)
  #:use-module (guixcfg flatpak model)
  #:export (%flatpak-bedrock-on-linux))

(define %flatpak-bedrock-on-linux
  (flatpak-application (name 'bedrock-on-linux)
                       (id "io.github.wyze3306.BedrockOnLinux")
                       (remote 'flatpark)
                       (branch "stable")
                       (update-policy 'track-branch)
                       (override-policy 'external)))
