;;; rust-lang.rust-analyzer —— Rust LSP 客户端。
;;;
;;; linux-x64 variant（该扩展无 universal 变体——捆绑
;;; server/rust-analyzer FHS ELF 二进制）。无需 native patch：
;;; settings.json 的 "rust-analyzer.server.path": "rust-analyzer"
;;; 让扩展经 PATH 使用 apps/rust 提供的 project toolchain proxy，捆绑
;;; 二进制闲置不启动。

(define-module (guixcfg apps vscode extensions rust-analyzer)
  #:use-module (guix packages) ;base32
  #:use-module ((guix licenses)
                #:prefix license:)
  #:use-module (virelith packages vscode-extensions)
  #:export (vscode-extension-rust-analyzer))

(define-public vscode-extension-rust-analyzer
  (vscode-marketplace-extension "rust-lang"
                                "rust-analyzer"
                                "0.4.3141"
                                (base32
                                 "0r4fp94c5y34s97hj11kx5vwsy61ylk9an1ly517fiwy50nkiqfk")
                                #:target-platform "linux-x64"
                                #:license (list license:expat license:asl2.0)))
