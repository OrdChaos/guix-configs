;;; Antigravity application unit：Google Antigravity 桌面应用（自建
;;; virelith channel 提供的官方 Electron/Chromium 二进制包）。
;;;
;;; 来源（pinned virelith bc7cf49 审计）：antigravity 定义于
;;; (virelith packages antigravity)，v2.34.0，chromium-binary-build-
;;; system（nonguix 提供：注入 Electron runtime input 集、按
;;; wrapper-plan 做 patchelf、包入口包装）。包层自带：
;;;   - /bin/antigravity（install-entrypoint symlink →
;;;     opt/antigravity/Antigravity-x64/antigravity）；
;;;   - share/applications/antigravity.desktop（install-resources 阶段
;;;     make-desktop-entry-file）。desktop entry 由包层职责，配置层
;;;     不重写。
;;;
;;; 数据目录（pinned 2.34.0 app.asar 字符串 + 二进制实测审计）：应用有
;;; 两个数据根——
;;;   1. $HOME/.gemini/：TypeScript language server 的 brain/
;;;      conversations/daemon 状态（app_data_dir=antigravity），以及
;;;      antigravity-ide/ 迁移目录；受 $HOME 控制；
;;;   2. $XDG_CONFIG_HOME/Antigravity/（即 ~/.config/Antigravity/）：
;;;      Electron 外壳的 User Data（Cookies、app_storage.json、
;;;      blob_storage 等）。实测它以 passwd home 解析，不跟随 $HOME。
;;;
;;; 插件系统（本轮不 pin，见 docs 引用）：
;;;   - 全局插件目录 ~/.gemini/config/plugins/（工作区级
;;;     <project>/.agents/plugins/）；
;;;   - 另有 MCP / Skills / Rules / subagents 等扩展面；
;;;   - 管理入口 /plugin 交互式管理器、agy plugin install、手动放目录。
;;; 与 vscode 不同：插件是纯目录、无 --extensions-dir 机制、virelith
;;; 也没有 antigravity 插件包基础设施。本轮只持久化数据根（plugins/
;;; 作为 app-owned mutable state 一并持久化）；将来确需某插件时再决定
;;; 走 home-files 投影还是 virelith 包。
;;;
;;; 持久化边界：两个数据根各自 bind-directory——
;;;   - ~/.gemini → backing antigravity/data；
;;;   - ~/.config/Antigravity → backing antigravity/electron-data。
;;; agy CLI 未安装，无共享根冲突；oauth_creds.json 属 app-owned
;;; mutable credential state（非 repo secret，不投影 /run）。
;;;
;;; 职责边界（AGENT.md §Application layer）：本模块只声明“antigravity
;;; 是什么”——package + persistence；desktop entry/图标/Wayland 提示
;;; 属包层，不自建 wrapper、不处理 chrome-sandbox/patchelf/LD_LIBRARY_
;;; PATH/FHS。

(define-module (guixcfg apps antigravity definition)
  #:use-module (guix records)
  #:use-module (virelith packages antigravity) ;antigravity
  #:use-module (guixcfg apps model)
  #:use-module (guixcfg system application-persistence) ;application-persistence-rule
  #:export (%antigravity))

(define %antigravity
  (application (name 'antigravity)
               (home-packages (list antigravity))
               (persistence
                (list ;; The TypeScript language server keeps its brain,
                      ;; conversations and daemon state under $HOME/.gemini/.
                      (application-persistence-rule
                       (name 'data)
                       (backing "antigravity/data")
                       (consumer ".gemini")
                       (exposure 'bind-directory)
                       (lifecycle 'application-owned))
                      ;; The Electron shell keeps its User Data (cookies,
                      ;; login, app_storage) under $XDG_CONFIG_HOME/Antigravity
                      ;; (the app resolves it from the passwd home).
                      (application-persistence-rule
                       (name 'electron-data)
                       (backing "antigravity/electron-data")
                       (consumer ".config/Antigravity")
                       (exposure 'bind-directory)
                       (lifecycle 'application-owned))))))
