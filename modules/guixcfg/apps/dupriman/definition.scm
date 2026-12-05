;;; DupriMan application contributions (package + bridge group).
;;;
;;; The prompt daemon is a long-lived graphical-session process owned by the
;;; niri session (`spawn-at-startup` in apps/niri/common.kdl): a GTK window
;;; needs WAYLAND_DISPLAY and the D-Bus session environment, which Home
;;; Shepherd processes do not have (and AGENT.md §7 forbids a second owner).
;;; Upstream `dupriman prompt --help` likewise expects "supervised by the
;;; chosen session manager".

(define-module (guixcfg apps dupriman definition)
  #:use-module (gnu services)
  #:use-module (gnu system shadow)
  #:use-module (guixcfg apps model)
  #:use-module (guixcfg system printing dupriman) ;dupriman-bridge-group-name
  #:use-module (virelith packages dupriman)
  #:export (%dupriman))

(define %dupriman
  (application (name 'dupriman)
               (home-packages (list dupriman))
               (system-services (list (simple-service 'dupriman-bridge-group
                                                      account-service-type
                                                      (list (user-group
                                                              (name
                                                               dupriman-bridge-group-name)
                                                              (system? #t))))))))
