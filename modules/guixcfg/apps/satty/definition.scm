;;; Satty application unit: Wayland screenshot annotation with Wayfreeze, Grim
;;; and Slurp.
;;;
;;; Satty reads ~/.config/satty/config.toml but does not write configuration,
;;; so the repository owns this declarative file through Guix Home.  Capture
;;; commands belong to Niri's key bindings; this unit supplies every binary and
;;; the frozen-screen helper they invoke.
;;;
;;; wayfreeze puts a frozen screenshot of every output on the overlay layer
;;; before the selection starts, so slurp selects on a still image instead of
;;; live content.  `satty-shot' is the hand-off: it runs slurp, captures the
;;; selected region from the frozen frame with grim, stops wayfreeze (the
;;; overlay sits above normal windows and would hide the editor) and opens
;;; satty on the capture.

(define-module (guixcfg apps satty definition)
  #:use-module (gnu home services) ;home-files-service-type
  #:use-module (gnu packages bash) ;bash
  #:use-module (gnu packages image) ;grim、slurp
  #:use-module (gnu services) ;simple-service
  #:use-module (guix gexp) ;file-append、local-file、program-file
  #:use-module (virelith packages satty) ;satty
  #:use-module (virelith packages wayfreeze) ;wayfreeze
  #:use-module (guixcfg apps model)
  #:export (%satty))

;; 脚本本身经 local-file 分发（store 里是 0444），因此用 program-file
;; wrapper（gexp->script 产物可执行）以 bash 读取并执行它，并原样透传
;; 参数（wayfreeze pid）。home-files 只负责 ~/.local/bin 稳定访问名。
(define %satty-shot-script
  (local-file "satty-shot" "satty-shot.sh"))

(define %satty-shot
  (program-file "satty-shot"
                #~(begin
                    (apply execl #$(file-append bash "/bin/bash")
                           "bash" #$%satty-shot-script
                           (cdr (command-line))))))

(define %satty
  (application (name 'satty)
               (home-packages (list satty grim slurp wayfreeze))
               (home-services (list (simple-service 'satty-config
                                                    home-files-service-type
                                                    `((".config/satty/config.toml" ,
                                                       (local-file
                                                        "config.toml"
                                                        "satty-config.toml"))
                                                      (".local/bin/satty-shot" ,
                                                       %satty-shot)))))))
