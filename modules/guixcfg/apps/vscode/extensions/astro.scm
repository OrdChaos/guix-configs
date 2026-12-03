;;; astro-build.astro-vscode —— Astro 语言支持。
;;;
;;; 2.17.x 恢复 universal 变体（2.16.x 曾只发 platform-specific）；
;;; 不再传 #:target-platform。VsixSha256 与 Marketplace 元数据一致（交叉校验过）。
;;; 内容为纯 JS（含打包的 @astrojs/language-server），无 native 负载。

(define-module (guixcfg apps vscode extensions astro)
  #:use-module (guix packages) ;base32
  #:use-module ((guix licenses)
                #:prefix license:)
  #:use-module (virelith packages vscode-extensions)
  #:export (vscode-extension-astro))

(define-public vscode-extension-astro
  (vscode-marketplace-extension "astro-build"
                                "astro-vscode"
                                "2.17.5"
                                (base32
                                 "0x4fa28p6q81y5dcb7jv6sly87bzxfa3175abp8hsnnrvql3vphj")
                                #:license license:expat))
