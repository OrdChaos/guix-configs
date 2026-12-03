;;; DanielGavin.ols —— Odin 语言支持（ols LSP 客户端）。
;;;
;;; 扩展本身是纯 JS 客户端，不再把 server 下载到 extension storage：
;;; server 由 apps/odin 的 ols 包提供，settings.json 用
;;; "ols.server.path": "ols" 经 profile PATH 解析，并关闭启动时更新检查。
;;; ols 的 wrapper 已固定 ODIN_ROOT 与 OLS_BUILTIN_FOLDER。
;;;
;;; 上游扩展同时支持自动下载 ols；这里显式不走该路径（声明式、可复现）。

(define-module (guixcfg apps vscode extensions odin)
  #:use-module (guix packages) ;base32
  #:use-module ((guix licenses)
                #:prefix license:)
  #:use-module (virelith packages vscode-extensions)
  #:export (vscode-extension-odin))

(define-public vscode-extension-odin
  (vscode-marketplace-extension "DanielGavin"
                                "ols"
                                "0.1.47"
                                (base32
                                 "1va52qb835ys7pg4m8m1q4vplvx2ysxz7p90rhs3qk8bnwqapzxa")
                                #:license license:expat))
