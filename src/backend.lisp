(in-package #:ui-backend-rendered-html)

;;; The host: what the core asks of the page. The backend: its options and its state.

(defclass html-host (core:rendered-host)
  ((facts :initarg :facts :accessor host-facts
          :documentation "The page as the events given to the core have it.")
   (measurer :initarg :measurer :reader core:host-measurer)
   (session :initform (make-session) :accessor host-session)
   (text :initform nil :reader core:host-clipboard-text
         :documentation "The text last copied or pasted here, or NIL."))
  (:documentation "What ui-backend-rendered asks of a page. Made by MAKE-HTML-BACKEND."))

(defmethod core:host-capabilities ((host html-host))
  (list :redraw :cursor :clipboard :input-method :appearance))

(defmethod core:host-scale-factor ((host html-host))
  (getf (host-facts host) :scale 1))

(defmethod core:host-appearance ((host html-host))
  (getf (host-facts host) :appearance :light))

(defmethod core:host-platform ((host html-host))
  (getf (host-facts host) :platform :other))

(defun object (&rest keys-and-values)
  "A JSON object."
  (let ((object (make-hash-table :test 'equal)))
    (loop for (key value) on keys-and-values by #'cddr
          do (setf (gethash key object) value))
    object))

(defun set-standing (host key value)
  "VALUE holds for KEY of a note from now on."
  (setf (getf (session-standing (host-session host)) key) value))

(defun add-news (host key value)
  "The next note has VALUE for KEY."
  (setf (getf (session-news (host-session host)) key) value))

(defmethod core:host-set-cursor ((host html-host) shape)
  (set-standing host :cursor (ecase shape
                               (:default "default")
                               (:pointer "pointer")
                               (:text "text")
                               (:resize-horizontal "ew-resize")
                               (:resize-vertical "ns-resize"))))

(defmethod core:host-set-text-input ((host html-host) type &key multiline)
  (set-standing host :input (if type
                                (object "type" (if (eq type :password) "password" "text")
                                        "multiline" (and multiline t))
                                :null)))

(defmethod core:host-place-input-method ((host html-host) x y width height)
  (set-standing host :caret (map 'vector (lambda (length) (round (* 64 length)))
                                 (list x y width height))))

(defmethod core:host-cancel-composition ((host html-host))
  (let* ((session (host-session host)) (number (session-composing session)))
    (when number
      (setf (session-composing session) nil
            (session-cancelled session) number)
      (add-news host :cancel number))))

(defmethod (setf core:host-clipboard-text) (text (host html-host))
  (when text (add-news host :clipboard text))
  (setf (slot-value host 'text) text))

(defmethod core:host-activate-window ((host html-host) key-path)
  (declare (ignore key-path))
  (cerror "Go on without." 'html-host-unsupported :operation 'core:host-activate-window))

(defmethod core:host-trays-changed ((host html-host))
  (cerror "Go on without." 'html-host-unsupported :operation 'core:host-trays-changed))

;;; ---- the backend ----

(defclass html-backend (core:rendered-backend)
  ((canvas :initarg :canvas :reader html-backend-canvas
           :documentation "The name JavaScript knows the canvas by.")
   (renderer :initarg :renderer :reader html-backend-renderer)
   (bridge :initarg :bridge)
   (virtual-p :initarg :virtual-p :reader backend-virtual-p)
   (scheme-given-p :initarg :scheme-given-p :reader backend-scheme-given-p)
   (frame-hook :initarg :frame-hook :reader backend-frame-hook)
   (run :initform nil :accessor backend-run :reader html-backend-run
        :documentation "The run, or NIL before it starts and after it ended.")
   (ended-p :initform t :accessor backend-ended-p
            :documentation "True when the page has no end of a run to hear of.")
   (failure :initform nil :accessor backend-failure
            :documentation "The last serious condition that nothing inside of the run took."))
  (:documentation "The drawn widgets of ui-backend-rendered on a canvas of a page. Made by
MAKE-HTML-BACKEND."))

(defun make-html-backend (&key (canvas "main") bridge renderer scheme theme images rules
                            (clock :real) frame-hook)
  "An HTML-BACKEND for the canvas that JavaScript knows as CANVAS. BRIDGE: by default
JS-BRIDGE-PROTOCOL:*JS-BRIDGE*. RENDERER: by default a new CANVAS-BACKEND-HTML:HTML-RENDERER on
BRIDGE; its measurer is the host's. SCHEME: :LIGHT, :DARK or NIL to follow the page. FRAME-HOOK:
called on the thread of the run with the number of each frame drawn. THEME, IMAGES, RULES and
CLOCK are those of UI-BACKEND-RENDERED:MAKE-RENDERED-BACKEND."
  (check-type canvas string)
  (check-type frame-hook (or null function symbol))
  (let* ((bridge (or bridge bridge:*js-bridge*))
         (renderer (or renderer (html:make-html-renderer :bridge bridge))))
    (make-instance 'html-backend
                   :canvas canvas :bridge bridge :renderer renderer :frame-hook frame-hook
                   :scheme scheme :scheme-given-p (and scheme t)
                   :theme theme :images images :rules rules
                   :clock clock :virtual-p (eq clock :virtual)
                   :host (make-instance 'html-host
                                        :facts (display-facts-now canvas)
                                        :measurer (canvas:renderer-measurer renderer)))))

(defun backend-bridge (backend)
  (or (slot-value backend 'bridge) bridge:*js-bridge*))

(defun backend-session (backend)
  (host-session (core:rendered-backend-host backend)))

(defun html-frame-statistics (backend)
  "A fresh plist about the run of BACKEND, also after it ended: :FRAMES drawn, :REQUESTED frames asked
for, :TURNS of the loop."
  (let ((session (backend-session backend)))
    (list :frames (session-frames session) :requested (session-requested session)
          :turns (session-turns session))))
