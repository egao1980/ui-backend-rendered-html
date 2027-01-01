(in-package #:ui-backend-rendered-html/tests)

;;; A key of a KeyboardEvent as a chord.

(deftest-parametrize a-key-is-a-chord
    ((key modifiers chord)
     :ids ("letter" "ctrl letter" "shifted letter" "caps lock" "cyrillic" "digit" "shifted digit"
           "ctrl shifted sign" "plus" "space" "shift space" "enter" "shift tab" "all four" "arrow"
           "function key" "alt letter")
     ("a" '() "a")
     ("c" '(:control) "Ctrl+c")
     ("Z" '(:control :shift) "Ctrl+Shift+z")
     ("A" '() "a")
     ("Я" '(:shift) "Shift+я")
     ("1" '() "1")
     ("!" '(:shift) "!")
     ("?" '(:control :shift) "Ctrl+?")
     ("+" '(:control :shift) "Ctrl+Plus")
     (" " '() "Space")
     (" " '(:shift) "Shift+Space")
     ("Enter" '() "Enter")
     ("Tab" '(:shift) "Shift+Tab")
     ("Enter" '(:control :alt :shift :meta) "Ctrl+Alt+Shift+Meta+Enter")
     ("ArrowLeft" '(:alt) "Alt+ArrowLeft")
     ("F5" '() "F5")
     ("f" '(:alt) "Alt+f"))
  (ok (equal chord (html-chord key modifiers))))

(deftest-parametrize a-key-without-a-chord
    ((key modifiers)
     :ids ("shift alone" "control alone" "meta alone" "altgr alone" "caps lock" "dead" "process"
           "unidentified" "empty")
     ("Shift" '(:shift))
     ("Control" '(:control))
     ("Meta" '(:meta))
     ("AltGraph" '())
     ("CapsLock" '())
     ("Dead" '(:alt))
     ("Process" '())
     ("Unidentified" '())
     ("" '()))
  (ok (null (html-chord key modifiers))))

(deftest altgr-makes-a-character
  (ok (null (html-chord "@" '(:control :alt) :alt-graph t)))
  (ok (null (html-chord "q" '() :alt-graph t))))

(deftest option-on-a-mac-makes-a-character
  (ok (null (html-chord "å" '(:alt) :platform :apple)))
  (ok (null (html-chord "π" '(:alt :shift) :platform :apple)))
  (ok (equal "Alt+ArrowLeft" (html-chord "ArrowLeft" '(:alt) :platform :apple))
      "a named key has its chord")
  (ok (equal "Meta+c" (html-chord "c" '(:meta) :platform :apple)))
  (ok (equal "Alt+å" (html-chord "å" '(:alt) :platform :other))))
