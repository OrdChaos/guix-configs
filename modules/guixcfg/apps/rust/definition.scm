;;; Rust application unit: project-selected immutable toolchains via Guix.

(define-module (guixcfg apps rust definition)
  #:use-module (guix records)
  #:use-module (guixcfg apps model)
  #:use-module (rust-toolchain proxy)
  #:export (%rust %rust-version %rust-nightly-version %rust-toolchains))

;; This is the complete installed set.  Channel manifest updates make new
;; versions available, but never alter this project-level selection.
(define %rust-version
  "1.99.1")
(define %rust-nightly-version
  "nightly-2026-10-23")

;; Bare-metal and UEFI targets shared by every declared toolchain.  Upstream
;; provides no loongarch64-unknown-uefi target, so only the available target
;; forms are declared.
(define %rust-targets
  '("x86_64-unknown-uefi"
    "aarch64-unknown-uefi"
    "x86_64-unknown-none"
    "aarch64-unknown-none"
    "loongarch64-unknown-none"))

(define %rust-toolchains
  (list (rust-toolchain-entry "1.99.0"
                              #:components '("rust-analyzer-preview"
                                             "rust-src"
                                             "llvm-tools-preview")
                              #:targets %rust-targets)
        (rust-toolchain-entry %rust-version
                              #:components '("rust-analyzer-preview"
                                             "rust-src"
                                             "llvm-tools-preview")
                              #:targets %rust-targets)
        (rust-toolchain-entry "nightly-2026-08-01"
                              #:components '("rust-analyzer-preview"
                                             "rust-src"
                                             "llvm-tools-preview")
                              #:targets %rust-targets)
        (rust-toolchain-entry %rust-nightly-version
                              #:components '("rust-analyzer-preview"
                                             "rust-src"
                                             "llvm-tools-preview")
                              #:targets %rust-targets)))

(define %rust
  (application (name 'rust)
               (home-packages (list (rust-toolchain-proxies #:toolchains
                                     %rust-toolchains
                                     #:default-stable %rust-version
                                     #:default-nightly %rust-nightly-version)))))
