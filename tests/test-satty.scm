;;; Satty application unit: frozen-screen region capture hand-off.
;;;
;;; These checks cover the project-owned parts of the pipeline only: the
;;; declared binaries, the satty-shot wrapper installation, and the runtime
;;; behaviour of the helper (selection -> capture from the frozen frame ->
;;; stop wayfreeze -> open the editor).

(use-modules (guix derivations) ;build-derivations、derivation?
             (guix gexp) ;lower-object
             (guix monads) ;run-with-store
             (guix packages) ;package-name
             (guix store) ;open-connection
             (guix build utils) ;delete-file-recursively
             (gnu home services) ;home-files-service-type
             (gnu services) ;service-kind、service-value
             (ice-9 binary-ports) ;get-bytevector-n
             (ice-9 textual-ports) ;get-string-all
             (rnrs bytevectors) ;bytevector->u8-list
             (srfi srfi-1)
             (srfi srfi-64)
             (guixcfg apps model)
             (guixcfg apps satty definition))

(test-runner-current (test-runner-simple))
(test-begin "satty")

(define (read-file path)
  (call-with-input-file path
    get-string-all))

(define (last-index haystack needle)
  "Return the index of the last occurrence of NEEDLE in HAYSTACK, or #f."
  (let loop
    ((start 0)
     (found #f))
    (let ((idx (string-contains haystack needle start)))
      (if idx
          (loop (+ idx 1) idx) found))))

(define %helper
  "modules/guixcfg/apps/satty/satty-shot")

(define %home-files
  (service-value (find (lambda (s)
                         (eq? 'satty-config
                              (service-type-name (service-kind s))))
                       (application-home-services %satty))))

(define %helper-entry
  (assoc ".local/bin/satty-shot" %home-files))

(test-assert "satty app declares satty, grim, slurp and wayfreeze"
             (let ((names (map (lambda (p)
                                 (and (package? p)
                                      (package-name p)))
                               (application-home-packages %satty))))
               (and (member "satty" names)
                    (member "grim" names)
                    (member "slurp" names)
                    (member "wayfreeze" names))))

(test-assert "satty-shot is installed into ~/.local/bin"
             (and %helper-entry #t))

;; The frozen overlay lives on the overlay layer, above normal windows:
;; opening the editor first would hide it behind the freeze.
(test-assert "satty-shot stops the freeze before opening satty"
             (let* ((s (read-file %helper))
                    (stop (last-index s "stop_freeze"))
                    (editor (string-contains s "satty --filename")))
               (and stop editor
                    (< stop editor))))

(test-assert "satty-shot captures the selected region from the frozen frame"
             (let ((s (read-file %helper)))
               (and (string-contains s "slurp")
                    (string-contains s "grim -g \"$region\"")
                    (string-contains s "XDG_RUNTIME_DIR"))))

;; Lower and build the wrapper once: the Home activation links this file, and
;; the execution checks below drive it.
(define %helper-file
  (let* ((store (open-connection))
         (lowered (run-with-store store
                                  (lower-object (cadr %helper-entry)))))
    (if (derivation? lowered)
        (begin
          (build-derivations store
                             (list lowered))
          (derivation->output-path lowered)) lowered)))

(test-assert "satty-shot wrapper is executable in the store"
             (not (zero? (logand (stat:mode (stat %helper-file)) #x49))))

(define (write-executable path text)
  (call-with-output-file path
    (lambda (port)
      (display text port)))
  (chmod path #o755))

(define %slurp-stub
  "#!/bin/sh\necho \"10,10 20x20\"\n")

(define %grim-stub
  (string-append "#!/bin/sh\n" "# Last argument is the output file.\n"
                 "for last; do :; done\n"
                 "printf 'P6\\n2 2\\n255\\n' > \"$last\"\n"))

(define %satty-stub
  (string-append "#!/bin/sh\n"
                 "while [ $# -gt 0 ]; do\n"
                 "  case \"$1\" in\n"
                 "    --filename) shift; cp \"$1\" \"$SATTY_OUT\" || exit 1 ;;
"
                 "  esac\n"
                 "  shift\n"
                 "done\n"))

(define (run-helper slurp-stub)
  "Run the installed helper with stub slurp/grim/satty and a dummy wayfreeze
process.  Return (EXIT-STATUS TERM-SIG SATTY-OUT-EXISTS PPM-HEADER)."
  (let* ((root (string-append "/tmp/satty-shot-test-"
                              (number->string (getpid))))
         (bin (string-append root "/bin"))
         (run (string-append root "/run"))
         (out (string-append root "/satty-input.ppm"))
         (old-path (getenv "PATH")))
    (when (file-exists? root)
      (delete-file-recursively root))
    (mkdir root)
    (mkdir bin)
    (mkdir run)
    (write-executable (string-append bin "/slurp") slurp-stub)
    (write-executable (string-append bin "/grim") %grim-stub)
    (write-executable (string-append bin "/satty") %satty-stub)
    (let ((pid (primitive-fork)))
      (if (zero? pid)
          (execlp "sleep" "sleep" "60")
          (let ((status (begin
                          (setenv "PATH"
                                  (string-append bin ":" old-path))
                          (setenv "XDG_RUNTIME_DIR" run)
                          (setenv "SATTY_OUT" out)
                          (system* %helper-file
                                   (number->string pid))))
                (waited (waitpid pid)))
            (setenv "PATH" old-path)
            (unsetenv "XDG_RUNTIME_DIR")
            (unsetenv "SATTY_OUT")
            (let* ((term-sig (status:term-sig (cdr waited)))
                   (exists? (file-exists? out))
                   (header (and exists?
                                (call-with-input-file out
                                  (lambda (port)
                                    (bytevector->u8-list (get-bytevector-n
                                                          port 2)))))))
              (when (file-exists? root)
                (delete-file-recursively root))
              (list status term-sig exists? header)))))))

(test-equal "satty-shot captures, stops the freeze, then opens satty"
            (list 0 15 #t
                  (list 80 54))
            (run-helper %slurp-stub))

(test-equal "satty-shot cancels without opening satty"
            (list 0 15 #f #f)
            (run-helper "#!/bin/sh\nexit 1\n"))

(test-end "satty")
