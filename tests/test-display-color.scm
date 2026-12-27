;;; display-color application unit: virelith loader package, host variant,
;;; per-panel ICC asset and the niri session fragment.

(use-modules (guix packages) ;package、package-name、package-version
             (guixcfg apps model) ;application、configuration variant
             (guixcfg apps selection) ;application-configuration-selection accessors
             (guixcfg apps registry) ;%applications
             (guixcfg apps display-color definition)
             (virelith packages wlr-vcgt-loader)
             (guixcfg hosts lenovo-legion-y7000p)
             (ice-9 rdelim) ;read-string
             (srfi srfi-1)
             (srfi srfi-64))

(test-runner-current (test-runner-simple))

(test-begin "display-color")

(define (read-file p)
  (call-with-input-file p (lambda (port) (read-string port))))

(define %icc
  "modules/guixcfg/apps/display-color/variants/lenovo-legion-y7000p.icm")
(define %fragment
  "modules/guixcfg/apps/display-color/variants/lenovo-legion-y7000p.kdl")

(define %variant
  (find (lambda (v)
          (eq? 'lenovo-legion-y7000p
               (application-configuration-variant-name v)))
        (application-configuration-variants %display-color)))

(define %variant-targets
  (map car (application-configuration-variant-files %variant)))

(define %input-names
  (map car (package-inputs wlr-vcgt-loader)))
(define %native-input-names
  (map car (package-native-inputs wlr-vcgt-loader)))

(test-equal "application name" 'display-color (application-name %display-color))
(test-assert "loader package is contributed to the home profile"
             (member "wlr-vcgt-loader"
                     (map package-name (application-home-packages %display-color))))
(test-equal "loader package version" "0.1.0"
            (package-version wlr-vcgt-loader))
(test-assert "loader source pins the audited upstream commit"
             (string-contains (origin-uri (package-source wlr-vcgt-loader))
                              "fdfa5662102bf7abb955fca423314fa1c7fefd10"))
(test-assert "loader links wayland and lcms"
             (and (member "wayland" %input-names)
                  (member "lcms" %input-names)))
(test-assert "loader uses pkg-config at build time"
             (member "pkg-config" %native-input-names))

(test-assert "the laptop host selects the display-color lenovo variant"
             (any (lambda (selection)
                    (and (eq? 'display-color
                              (application-configuration-selection-application
                               selection))
                         (eq? 'lenovo-legion-y7000p
                              (application-configuration-selection-variant
                               selection))))
                  %lenovo-legion-y7000p-application-configuration-selections))
(test-equal "variant installs the niri fragment and the panel ICC"
            '("niri/display-color.kdl"
              "display-color/lenovo-legion-y7000p.icm")
            %variant-targets)

(test-assert "niri fragment owns the loader session process"
             (let ((text (read-file %fragment)))
               (and (string-contains text "spawn-sh-at-startup")
                    (string-contains text "wlr-vcgt-loader")
                    (string-contains text
                                     "$HOME/.config/display-color/lenovo-legion-y7000p.icm")
                    (string-contains text "-o eDP-1"))))

(test-assert "panel ICC asset is present and is an ICC profile"
             (and (> (stat:size (stat %icc)) 9000)
                  (string-contains (read-file %icc) "acsp")))

(test-assert "display-color is enabled in the application registry"
             (memq 'display-color (map application-name %applications)))

(test-end "display-color")
