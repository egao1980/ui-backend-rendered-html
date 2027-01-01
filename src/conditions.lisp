(in-package #:ui-backend-rendered-html)

;;; Conditions. None has a text that a person typed.

(define-condition html-ui-error (error) ()
  (:documentation "Root of the conditions of this system."))

(define-condition malformed-page-event (html-ui-error)
  ((type :initarg :type :initform nil :reader malformed-page-event-type
         :documentation "The type of the event, or NIL when it has none."))
  (:report (lambda (condition stream)
             (format stream "The page sent ~:[a message that is none~;a malformed event of type ~:*~s~]."
                     (malformed-page-event-type condition))))
  (:documentation "A message of the page is not what the contract says. Nothing of it was done."))

(define-condition page-not-open (html-ui-error)
  ((canvas :initarg :canvas :reader page-not-open-canvas
           :documentation "The name of the canvas."))
  (:report (lambda (condition stream)
             (format stream "No page has opened the canvas ~s." (page-not-open-canvas condition))))
  (:documentation "An event came for a canvas that no page has opened with ui.open."))

(define-condition html-host-unsupported (html-ui-error)
  ((operation :initarg :operation :reader html-host-unsupported-operation
              :documentation "The generic function of ui-backend-rendered, a symbol."))
  (:report (lambda (condition stream)
             (format stream "A page of a browser cannot do ~s."
                     (html-host-unsupported-operation condition))))
  (:documentation "The host was asked for what a browser has not. Restart CONTINUE: go on without."))
