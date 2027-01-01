(in-package #:ui-backend-rendered-html)

;;; The JavaScript half, which the build of a site copies.

(bridge:register-js-module
 "rendered-ui"
 :pathname (asdf:system-relative-pathname "ui-backend-rendered-html" "js/rendered-ui.js")
 :provides '("ui.note"))
