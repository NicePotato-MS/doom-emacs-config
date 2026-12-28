;;; markup.el --- THANK YOU CLANKER SORRY HUMANS -*- lexical-binding: t; -*-

;;; Commentary:

;; Only display primitives live here.  Call `markup-display-install' from
;; a mode hook to run a buffer-local rule after native fontification.

;;; Code:

(require 'cl-lib)
(require 'font-lock)

(defgroup markup-display nil
  "Heading, link and list faces shared by markup buffers."
  :group 'faces)

(defface markup-display-marker '((t :inherit shadow))
  "Face for structural punctuation.")

(defun markup-inherit-faces (parent &rest faces)
  "Make FACES inherit PARENT in the user theme."
  (apply #'custom-theme-set-faces 'user
         (cl-loop for face in faces
                  collect `(,face ((t :inherit ,parent
                                     :foreground unspecified
                                     :weight unspecified))))))

(defun markup-inherit-outline (pattern &optional first count)
  "Map numbered faces matching PATTERN to successive outline levels.
FIRST defaults to one and COUNT defaults to six."
  (dotimes (index (or count 6))
    (markup-inherit-faces (intern (format "outline-%d" (1+ index)))
                          (intern (format pattern (+ (or first 1) index))))))

(defun markup-face-list (value)
  "Normalize a face property VALUE, preserving anonymous face plists."
  (if (or (symbolp value) (keywordp (car-safe value)))
      (and value (list value))
    value))

(defun markup-display-faces (position)
  "Return the faces at POSITION."
  (markup-face-list (get-text-property position 'face)))

(defun markup-display-find-face (start end choices)
  "Return the first face in CHOICES found between START and END."
  (let (found)
    (while (and (< start end) (not found))
      (setq found (cl-find-if (lambda (face) (memq face choices))
                              (markup-display-faces start))
            start (next-single-property-change start 'face nil end)))
    found))

(defun markup-display-heading (level start end &optional left right)
  "Style a LEVEL heading between START and END.
LEFT is the end of the opening delimiter, RIGHT the beginning of
the closing delimiter.  Only the innermost characters grow."
  (when left
    (put-text-property start (1- left) 'face 'markup-display-marker)
    (setq start (1- left)))
  (when right
    (put-text-property (1+ right) end 'face 'markup-display-marker)
    (setq end (1+ right)))
  ;; A second relative height would multiply the outline scale.
  (let ((heading (intern (format "outline-%d" level))))
    (alter-text-property
     start end 'face
     (lambda (value)
       (let (link inline)
         (dolist (face (markup-face-list value))
           (cond
            ((or (eq face 'link)
                 (and (facep face) (eq (face-attribute face :inherit) 'link)))
             (setq link t))
            ((keywordp (car-safe face))
             (when-let* ((style (cl-loop for (key val) on face by #'cddr
                                         unless (eq key :height)
                                         append (list key val))))
               (push style inline)))
            ((or (not (facep face))
                 (eq (face-attribute face :height nil t) 'unspecified))
             (push face inline))))
         (append (when link '(link)) (list heading) (nreverse inline)))))))

(defun markup-display-links (regexp end &optional literal-face)
  "Style links matching REGEXP up to END, skipping LITERAL-FACE."
  (save-excursion
    (while (re-search-forward regexp end t)
      (let ((start (match-beginning 0)) (stop (match-end 0)))
        (unless (and literal-face
                     (markup-display-find-face start stop (list literal-face)))
          (add-face-text-property start stop 'link))))))

(defun markup-display-list-marker (start end)
  "Style the list marker between START and END without replacing any text."
  (put-text-property start end 'face 'markup-display-marker))

(defun markup-display-native-list (faces)
  "Style the first token if the major mode marked it with one of FACES."
  (save-excursion
    (back-to-indentation)
    (when (and (cl-intersection faces (markup-display-faces (point)))
               (looking-at (rx (group (+ (not space))) blank)))
      (markup-display-list-marker (point) (match-end 1)))))

(defun markup-display--wrap-at-edge ()
  "Keep visual-line navigation but allow breaks inside long tokens."
  ;; A URL after indentation can push an entire word onto the next row.
  ;; Leave truncation, hanging indents and saved mode state to Emacs.
  (when visual-line-mode
    (setq-local word-wrap nil)))

(defun markup-display-install (line-function)
  "Use edge wrapping and run LINE-FUNCTION after native Font Lock rules."
  (add-hook 'visual-line-mode-hook #'markup-display--wrap-at-edge nil t)
  (markup-display--wrap-at-edge)
  (let ((matcher
         (lambda (limit)
           (save-match-data
             (let ((case-fold-search nil))
               (while (< (point) limit)
                 (unless (eolp)
                   (save-excursion
                     (funcall line-function (line-end-position))))
                 (forward-line))))
           nil)))
    (font-lock-add-keywords nil (list (list matcher)) 'append)))

(defun markup-display-paragraph-start (limit)
  "Find the first line after a blank line, searching back to LIMIT."
  (save-excursion
    (if (re-search-backward (rx bol (* blank) eol) limit t)
        (progn (forward-line) (point))
      limit)))

(provide 'markup)
;;; markup.el ends here
