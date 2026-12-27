;;; Application registry：显式启用列表。目录存在 != 应用启用——
;;; 启用/禁用应用只能改这里。不自动扫描 apps/*/definition.scm。
;;;
;;; Host/Home assembly 经 (guixcfg apps model) 的 aggregation
;;; functions 消费 %applications：
;;;   applications-home-packages / applications-home-services /
;;;   applications-system-services / applications-persistence /
;;;   applications-secrets

(define-module (guixcfg apps registry)
  #:use-module (srfi srfi-1) ;delete-duplicates
  #:use-module (guixcfg apps model)
  #:use-module (guixcfg apps bash definition)
  #:use-module (guixcfg apps fastfetch definition)
  #:use-module (guixcfg apps git definition)
  #:use-module (guixcfg apps dbus definition)
  #:use-module (guixcfg apps niri definition)
  #:use-module (guixcfg apps display-color definition)
  #:use-module (guixcfg apps noctalia definition)
  #:use-module (guixcfg apps pipewire definition)
  #:use-module (guixcfg apps ghostty definition)
  #:use-module (guixcfg apps nautilus definition)
  #:use-module (guixcfg apps wl-clipboard definition)
  #:use-module (guixcfg apps polkit-gnome definition)
  #:use-module (guixcfg apps ripgrep definition)
  #:use-module (guixcfg apps fd definition)
  #:use-module (guixcfg apps tree definition)
  #:use-module (guixcfg apps jq definition)
  #:use-module (guixcfg apps curl definition)
  #:use-module (guixcfg apps wget definition)
  #:use-module (guixcfg apps zip definition)
  #:use-module (guixcfg apps less definition)
  #:use-module (guixcfg apps file definition)
  #:use-module (guixcfg apps mesa-utils definition)
  #:use-module (guixcfg apps gnu-build-tools definition)
  #:use-module (guixcfg apps clang definition)
  #:use-module (guixcfg apps qemu definition)
  #:use-module (guixcfg apps cmake definition)
  #:use-module (guixcfg apps ninja definition)
  #:use-module (guixcfg apps gdb definition)
  #:use-module (guixcfg apps godot definition)
  #:use-module (guixcfg apps strace definition)
  #:use-module (guixcfg apps nodejs definition)
  #:use-module (guixcfg apps java definition)
  #:use-module (guixcfg apps rust definition)
  #:use-module (guixcfg apps odin definition)
  #:use-module (guixcfg apps gnome-keyring definition)
  #:use-module (guixcfg apps mpv definition)
  #:use-module (guixcfg apps obs definition)
  #:use-module (guixcfg apps google-chrome-stable definition)
  #:use-module (guixcfg apps antigravity definition)
  #:use-module (guixcfg apps gnupg definition)
  #:use-module (guixcfg apps seahorse definition)
  #:use-module (guixcfg apps ssh definition)
  #:use-module (guixcfg apps fcitx5 definition)
  #:use-module (guixcfg apps gtk definition)
  #:use-module (guixcfg apps amberol definition)
  #:use-module (guixcfg apps celluloid definition)
  #:use-module (guixcfg apps loupe definition)
  #:use-module (guixcfg apps file-roller definition)
  #:use-module (guixcfg apps gnome-text-editor definition)
  #:use-module (guixcfg apps gnome-characters definition)
  #:use-module (guixcfg apps mission-center definition)
  #:use-module (guixcfg apps vscode definition)
  #:use-module (guixcfg apps nushell definition)
  #:use-module (guixcfg apps carapace definition)
  #:use-module (guixcfg apps dsh definition)
  #:use-module (guixcfg apps starship definition)
  #:use-module (guixcfg apps blue definition)
  #:use-module (guixcfg apps xdg-utils definition)
  #:use-module (guixcfg apps prismlauncher definition)
  #:use-module (guixcfg apps musescore definition)
  #:use-module (guixcfg apps satty definition)
  #:use-module (guixcfg apps dupriman definition)
  #:use-module (guixcfg apps papers definition)
  #:use-module (guixcfg apps sunshine definition)
  #:export (%applications))

(define %applications
  ;; 桌面/会话生命周期（官方 Home services 贡献其 profile 包，
  ;; 不要重复声明 package）。
  (list %bash
        %git
        %dbus
        %niri
        %display-color
        %noctalia
        %pipewire
        %ghostty
        %nautilus
        %wl-clipboard
        %polkit-gnome
        %ripgrep
        %fd
        %tree
        %jq
        %curl
        %wget
        %zip
        %less
        %file
        %mesa-utils
        %gnu-build-tools
        %clang
        %qemu
        %cmake
        %ninja
        %gdb
        %godot
        %strace
        %nodejs
        %java
        %rust
        %odin
        %fastfetch
        %mpv
        %obs
        %google-chrome-stable
        %antigravity
        %gnome-keyring
        %gnupg
        %seahorse
        %ssh
        %fcitx5
        %gtk
        %amberol
        %celluloid
        %loupe
        %file-roller
        %gnome-text-editor
        %gnome-characters
        %mission-center
        %vscode
        %nushell
        %carapace
        %dsh
        %starship
        %blue
        %xdg-utils
        %prismlauncher
        %musescore
        %papers
        %sunshine
        %satty
        %dupriman))

;; 完整性检查：启用集合的名字必须唯一（fail fast，加载即报错）。
(define %application-names
  (map application-name %applications))
(unless (= (length %application-names)
           (length (delete-duplicates %application-names)))
  (error "duplicate application name in registry" %application-names))
