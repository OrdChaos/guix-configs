;;; Odin application unit：Odin 编译器与语言服务器（自建 virelith channel）。
;;;
;;; 来源（virelith dev-2026-12 / ols dev-2026-11 审计）：
;;;   - (virelith packages odin)：官方 Linux release，安装树在 lib/odin，
;;;     bin/odin launcher 设置 ODIN_ROOT 并把 clang/binutils 放进 PATH；
;;;   - (virelith packages ols)：官方 ols release（含 odinfmt 与 builtin
;;;     符号树），launcher 固定 OLS_BUILTIN_FOLDER、ODIN_ROOT 和 odin 的
;;;     PATH，供 LSP 客户端启动。
;;;
;;; VSCode 客户端是 apps/vscode 的 DanielGavin.ols 扩展；settings.json 用
;;; "ols.server.path": "ols" 经 profile PATH 解析本单元的 ols，扩展自身
;;; 的自动下载/更新检查被关闭（声明式、可复现）。
;;;
;;; 不做 persistence：Odin/ols 没有用户级可变状态；项目构建产物属于各
;;; 项目，不在应用层声明。也不声明 PATH/JAVA_HOME 一类环境变量——两个
;;; 包的 launcher 已把运行期依赖准备好，profile 只负责暴露可执行文件。
;;;
;;; 明确不做：修改 virelith 的 odin/ols 包；为 Odin 生成 shell 集成（它
;;; 没有类似 carapace 的补全/初始化脚本）。

(define-module (guixcfg apps odin definition)
  #:use-module (guix records)
  #:use-module (virelith packages odin) ;odin
  #:use-module (virelith packages ols)  ;ols
  #:use-module (guixcfg apps model)
  #:export (%odin))

(define %odin
  (application (name 'odin)
               (home-packages (list odin ols))))
