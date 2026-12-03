;;; Odin application unit：Odin 编译器（自建 virelith channel）。
;;;
;;; 来源（virelith dev-2026-12 审计）：(virelith packages odin) 打包官方
;;; Linux release，x86_64 与 aarch64 均有；安装树在 lib/odin，bin/odin
;;; launcher 负责设置 ODIN_ROOT 并把 clang/binutils 放进 PATH（Odin 链接
;;; 阶段会 exec clang）。
;;;
;;; 不做 persistence：Odin 没有用户级可变状态；项目构建产物属于各项目，
;;; 不在应用层声明。也不声明 PATH/JAVA_HOME 一类环境变量——编译器自身
;;; 的 launcher 已把运行期依赖准备好，profile 只负责暴露 bin/odin。
;;;
;;; 明确不做：修改 virelith 的 odin 包；为 Odin 生成 shell 集成（它没有
;;; 类似 carapace 的补全/初始化脚本）。

(define-module (guixcfg apps odin definition)
  #:use-module (guix records)
  #:use-module (virelith packages odin) ;odin
  #:use-module (guixcfg apps model)
  #:export (%odin))

(define %odin
  (application (name 'odin)
               (home-packages (list odin))))
