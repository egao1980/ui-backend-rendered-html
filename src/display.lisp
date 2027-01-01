(in-package #:ui-backend-rendered-html)

;;; What the page said, and how it gets to the thread of the run. The page's operations run on the
;;; stack of JavaScript: they put down what came, wake the thread and return.

(defun print-without-slots (object stream depth)
  "The slots may have what a person typed."
  (declare (ignore depth))
  (print-unreadable-object (object stream :type t :identity t)))

(defstruct (page-event (:print-function print-without-slots) (:copier nil))
  "One event of the page, checked. CORE: the core's events. COMPOSITION: the number of the one it is
part of, LAST-P true when it ends it. CLIPBOARD: the text pasted. PIXELS: the canvas's new size in
pixels. OPENED: the facts of a page that opened the canvas with this event."
  (core '() :type list)
  (composition nil)
  (last-p nil)
  (clipboard nil)
  (pixels nil)
  (opened nil))

(defstruct (session (:print-function print-without-slots) (:copier nil))
  "What belongs to one run on a canvas."
  ;; the mailbox: any thread, under *LOCK*
  (events '() :type list)               ; PAGE-EVENTs not taken yet, oldest first
  (granted nil)                         ; the browser's frame came
  (woken nil)                           ; a permit is out, or was taken and not noted yet
  (semaphore (threads:make-semaphore :name "html-ui"))
  ;; the thread of the run
  (frame nil)                           ; the frame asked for, a pending call
  (owed nil)                            ; the picture on the canvas is an old one
  (canvas-size nil)                     ; what the canvas was told, (WIDTH HEIGHT)
  (composing nil)                       ; the number of the composition under way
  (cancelled nil)                       ; the number of the last one the core ended
  (standing '() :type list)             ; what holds for the page now, a plist of JSON values
  (told '() :type list)                 ; what of it the page knows
  (news '() :type list)                 ; what is told once, a plist of JSON values
  ;; counters
  (frames 0) (requested 0) (turns 0))

(defstruct (display (:print-function print-without-slots) (:copier nil))
  "A canvas by its name. FACTS: a fresh plist of :WIDTH :HEIGHT :PIXELS :SCALE :APPEARANCE :PLATFORM
:FOCUSED, or NIL before a page opened it. SESSION: the run's that has the canvas, or NIL."
  (facts '() :type list)
  (session nil))

(defvar *lock* (threads:make-lock :name "html-ui")
  "Guards *DISPLAYS*, each display and the mailbox of each session. Held to read and set them and to
signal, never around a call of JavaScript or of the core, or a wait.")

(defvar *displays* (make-hash-table :test 'equal)
  "Canvas name -> DISPLAY. Under *LOCK*.")

(defun ensure-display (canvas)
  "The display of CANVAS. Under *LOCK*."
  (or (gethash canvas *displays*)
      (setf (gethash canvas *displays*) (make-display))))

(defun display-facts-now (canvas)
  (threads:with-lock (*lock*) (display-facts (ensure-display canvas))))

(defun later-facts (facts event)
  "FACTS after EVENT, a PAGE-EVENT: a new list."
  (or (page-event-opened event)
      (let ((facts (copy-list facts)))
        (when (page-event-pixels event)
          (setf (getf facts :pixels) (page-event-pixels event)))
        (loop for (name . arguments) in (page-event-core event)
              do (case name
                   (:resize (setf (getf facts :width) (getf arguments :width)
                                  (getf facts :height) (getf arguments :height)))
                   (:scale (setf (getf facts :scale) (getf arguments :scale)))
                   (:appearance (setf (getf facts :appearance) (getf arguments :appearance)))
                   (:window-focus (setf (getf facts :focused) (getf arguments :focused)))))
        facts)))

;;; ---- the mailbox ----

(defun wake (session)
  "Let the thread of SESSION go on. Under *LOCK*, after what it is to find was put down. At most one
permit is out."
  (unless (session-woken session)
    (setf (session-woken session) t)
    (threads:signal-semaphore (session-semaphore session))))

(defun take (session seconds)
  "Wait for a wake, at most SECONDS, NIL for as long as it takes. Values: the page's events that came,
and whether a frame was granted."
  (let ((permit-p (threads:wait-on-semaphore (session-semaphore session) :timeout seconds)))
    (threads:with-lock (*lock*)
      ;; before the rest is read: a wake from here on leaves a permit for the next wait.
      ;; A wait that timed out took none, and one may be out by now
      (when permit-p (setf (session-woken session) nil))
      (values (shiftf (session-events session) '())
              (shiftf (session-granted session) nil)))))

(defun put-down (canvas events)
  "EVENTS, PAGE-EVENTs, came for CANVAS. With no run they change the facts and the rest is forgotten."
  (threads:with-lock (*lock*)
    (let* ((display (ensure-display canvas)) (session (display-session display)))
      (dolist (event events)
        (setf (display-facts display) (later-facts (display-facts display) event)))
      (when (and session events)
        (setf (session-events session) (append (session-events session) events))
        (wake session)))))

(defun grant-frame (session)
  (threads:with-lock (*lock*)
    (setf (session-granted session) t)
    (wake session)))

(defun attach-session (canvas session)
  "CANVAS is SESSION's from now on. Wait for a page to open it -> its facts. What the page sent until
now is in them."
  (threads:with-lock (*lock*)
    (setf (display-session (ensure-display canvas)) session))
  (loop
    (let ((facts (threads:with-lock (*lock*)
                   (setf (session-events session) '())
                   (display-facts (ensure-display canvas)))))
      (when facts (return facts)))
    (take session nil)))

(defun detach-session (canvas session)
  "SESSION is over. True unless another run has CANVAS."
  (threads:with-lock (*lock*)
    (let ((display (ensure-display canvas)))
      (when (member (display-session display) (list session nil))
        (setf (display-session display) nil)
        t))))

;;; ---- the operations ----

(defun read-page-event (object platform)
  "OBJECT of ui.input as a PAGE-EVENT."
  (let* ((core (html-events object :platform platform)) (type (gethash "type" object)))
    (flet ((type-p (&rest names) (member type names :test #'string=)))
      (make-page-event :core core
                       :composition (and (type-p "composition" "commit") (gethash "id" object))
                       :last-p (and (type-p "commit") t)
                       :clipboard (and (type-p "paste") (gethash "text" object))
                       :pixels (and core (type-p "resize")
                                    (nth-value 2 (size-events object type)))))))

(defun read-page (object)
  "OBJECT of ui.open as a PAGE-EVENT."
  (multiple-value-bind (resize scale pixels) (size-events object "open")
    (let* ((core (append (and resize (list resize))
                         (list scale (appearance-event object "open") (focus-event object "open"))))
           (platform (word object "open" "platform" '(("apple" . :apple) ("other" . :other))))
           (event (make-page-event :core core :pixels pixels)))
      (setf (page-event-opened event) (later-facts (list :platform platform) event))
      event)))

(defun canvas-of (arguments)
  (if (hash-table-p arguments)
      (value arguments nil "canvas" #'stringp)
      (refuse nil)))

(bridge:define-operation "ui.open" (arguments)
  (put-down (canvas-of arguments) (list (read-page arguments)))
  t)

(bridge:define-operation "ui.input" (arguments)
  (let* ((canvas (canvas-of arguments))
         (facts (or (display-facts-now canvas) (error 'page-not-open :canvas canvas))))
    (put-down canvas
              ;; all of them are read before the first is put down
              (map 'list (lambda (object) (read-page-event object (getf facts :platform)))
                   (value arguments nil "events" #'array-p)))
    t))
