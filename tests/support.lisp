(in-package #:ui-backend-rendered-html/tests)

;;; The page and the browser in Lisp: js-bridge-protocol's loopback bridge with the functions of
;;; html-canvas.js and rendered-ui.js. Text is half its size wide for each character.

(defun object (&rest keys-and-values)
  "A JSON object."
  (let ((object (make-hash-table :test 'equal)))
    (loop for (key value) on keys-and-values by #'cddr
          do (setf (gethash key object) value))
    object))

(defclass page ()
  ((bridge :reader page-bridge)
   (canvas :initarg :canvas :reader page-canvas)
   (notes :initform '() :accessor page-notes :documentation "Newest first.")
   (frames :initform '() :accessor page-frames :documentation "The frames asked for."))
  (:documentation "What a test plays the browser with."))

(defun font-size (font)
  "The size in a CSS font: the number before px."
  (let* ((end (search "px" font))
         (start (1+ (or (position #\Space font :end end :from-end t) -1))))
    (let ((*read-eval* nil)) (rational (read-from-string (subseq font start end))))))

(defun fake-measure (requests)
  "What canvas.measure answers; the texts of these tests have one character a cluster."
  (map 'vector
       (lambda (request)
         (let* ((size (font-size (gethash "font" request)))
                (cuts (loop for i from 1 to (length (gethash "text" request)) collect i)))
           (object "ascent" size "descent" (/ size 2) "cuts" (coerce cuts 'vector)
                   "widths" (map 'vector (lambda (cut) (* cut (/ size 2))) cuts))))
       requests))

(defvar *canvases* 0 "Each page of the tests has a canvas name of its own.")

(defmethod initialize-instance :after ((page page) &key)
  (let ((bridge (bridge:make-loopback-bridge)))
    (setf (slot-value page 'bridge) bridge)
    (bridge:loopback-register bridge "canvas.measure" #'fake-measure)
    (dolist (name '("canvas.draw" "canvas.resize"))
      (bridge:loopback-register bridge name (constantly :null)))
    (bridge:loopback-register bridge "canvas.frame"
                              (lambda (args emit)
                                (declare (ignore args))
                                (push emit (page-frames page)))
                              :async t)
    (bridge:loopback-register bridge "ui.note"
                              (lambda (note) (push note (page-notes page)) :null))))

(defun make-page ()
  (make-instance 'page :canvas (format nil "test-~d" (incf *canvases*))))

(defun call-lisp (page operation arguments)
  "Call OPERATION as the page does -> true, or NIL and the name of the error."
  (let* ((text (bridge:handle-message
                (json:encode (object "kind" "call" "id" 1 "op" operation "args" arguments))
                :bridge (page-bridge page)))
         (answer (json:decode text)))
    (if (eq t (gethash "ok" answer))
        t
        (values nil (gethash "name" (gethash "error" answer))
                (gethash "message" (gethash "error" answer))))))

(defun open-page (page &rest more)
  "The page says hello: 400 by 300 at 2 pixels a unit, MORE first."
  (call-lisp page "ui.open"
             (apply #'object (append (list "canvas" (page-canvas page) "width" (* 64 400)
                                           "height" (* 64 300) "pixelWidth" 800
                                           "pixelHeight" 600 "ratio" 2048 "appearance" "light"
                                           "platform" "other" "focused" t)
                                     more))))

(defun event (type &rest keys-and-values)
  (apply #'object "type" type keys-and-values))

(defun send (page &rest events)
  (call-lisp page "ui.input" (object "canvas" (page-canvas page) "events" (coerce events 'vector))))

(defun calls (page name)
  "The arguments of the calls of the JavaScript function NAME, oldest first."
  (loop for (called . arguments) in (bridge:loopback-calls (page-bridge page))
        when (string= called name) collect arguments))

(defun grant-frame (page)
  "The browser comes to its next frame -> how many were asked for."
  (let ((frames (page-frames page)))
    (setf (page-frames page) '())
    (dolist (emit frames) (funcall emit 16))
    (bridge:loopback-pump (page-bridge page))
    (length frames)))

(defun noted (page key)
  "Every value the notes had for KEY, oldest first."
  (loop for note in (reverse (page-notes page))
        for (value there) = (multiple-value-list (gethash key note))
        when there collect (if (vectorp value)
                               (if (stringp value) value (coerce value 'list))
                               value)))

(defun last-noted (page key)
  (first (last (noted page key))))

;;; ---- a program ----

(defclass form ()
  ((log :initform '() :accessor form-log))
  (:documentation "A window with a text field, a secret, a longer text and a button. The model is a
plist; every message is logged."))

(defmethod ui:ui-init ((program form))
  (list :name "" :secret "" :notes "" :count 0))

(defmethod ui:ui-update ((program form) model message)
  (push message (form-log program))
  (when (equal message '(:break))
    (error "the program broke"))
  (destructuring-bind (key &optional value) message
    (let ((model (copy-list model)))
      (if (eq key :count)
          (incf (getf model :count))
          (setf (getf model key) value))
      model)))

(defmethod ui:ui-view ((program form) model)
  (ui:window (list (ui:text-input "name" :key "name" :label "Name" :value (getf model :name)
                                         :on-change '(:name))
                   (ui:text-input "secret" :key "secret" :label "Secret" :a11y '(:secret t)
                                           :value (getf model :secret) :on-change '(:secret))
                   (ui:textarea "notes" :key "notes" :label "Notes" :value (getf model :notes)
                                        :on-change '(:notes))
                   (ui:button (format nil "Count ~d" (getf model :count)) :key "go"
                                                                          :on-click '(:count)))
             :key "main" :title "T"))

(defun make-session (&rest options)
  "An open page and a started run on it with a virtual clock, its first frame drawn.
Values: the page, the run, the backend, the program."
  (let* ((page (make-page)) (program (make-instance 'form)))
    (open-page page)
    (let* ((backend (apply #'make-html-backend :canvas (page-canvas page)
                                               :bridge (page-bridge page) :clock :virtual options))
           (run (ui:make-ui-run program backend)))
      (ui:ui-run-start run)
      (settle run)
      (values page run backend program))))

(defun turn (run &optional (seconds 0))
  (ui:backend-wait (ui:ui-run-backend run) run seconds))

(defun settle (run)
  "Turns until there is nothing to do but to wait for a frame."
  (loop repeat 50 while (and (ui:ui-run-live-p run) (turn run))))

(defun show (page run)
  "Settle and draw until the picture is up to date -> the frames drawn."
  (loop repeat 20
        do (settle run)
        while (plusp (grant-frame page))
        count t
        do (settle run)))

(defun model (run)
  (ui:ui-model run))

(defun centre (run key)
  "The middle of the widget KEY as x and y in 1/64 of a unit."
  (destructuring-bind (x y width height) (core:rendered-rectangle run (list "main" key))
    (values (round (* 64 (+ x (/ width 2)))) (round (* 64 (+ y (/ height 2)))))))

(defun click (page run key)
  "Press and release the left button on the widget KEY, and show the result."
  (multiple-value-bind (x y) (centre run key)
    (send page (event "move" "x" x "y" y)
          (event "down" "x" x "y" y "button" 0 "clicks" 1)
          (event "up" "x" x "y" y "button" 0 "clicks" 1))
    (show page run)))
