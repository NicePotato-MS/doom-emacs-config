;;; adoc-mode.el --- how professional! -*- lexical-binding: t; -*-

;;; Commentary:

;;; Code:

(require 'markup)
(require 'markup-evil)

(markup-inherit-outline "adoc-title-%d-face" 0)
(markup-inherit-faces 'markup-display-marker 'adoc-list-face)
(markup-inherit-faces 'link 'adoc-url-face 'adoc-link-title-face
                      'adoc-reference-face)

(declare-function adoc-re-one-line-title "adoc-mode" (level))

(defun adoc-mode-config--fontify (end)
  "Apply AsciiDoc title and list faces up to END."
  (when (and (eq (get-text-property (point) 'adoc-reserved) 'block-del)
             (looking-at (rx (** 1 6 "=") blank)))
    (let* ((left (1- (match-end 0)))
           (level (- left (point))))
      (when (looking-at (adoc-re-one-line-title (1- level)))
        (markup-display-heading level (point) end left
                                (when (match-beginning 4)
                                  (- (match-end 4) level))))))
  (markup-display-native-list '(adoc-list-face)))

(defun adoc-mode-config--scan ()
  "Keep document titles, attributes and delimited blocks intact."
  (markup-evil-lines
   (lambda ()
     (cond
      ((looking-at (rx (group (or (>= 4 "-") (>= 4 ".") (>= 4 "+") (>= 4 "/")
                                  (>= 4 "=") (>= 4 "*") (>= 4 "_") "--" "|==="))
                       (* blank) eol))
       (markup-evil-skip (concat "^" (regexp-quote (match-string 1)) "[ \t]*$")))
      ((looking-at (rx (group (** 1 6 "=")) blank))
       (let* ((left (cons (point) (match-end 1)))
              (level (- (cdr left) (car left))))
         (when (looking-at (adoc-re-one-line-title (1- level)))
           (let* ((right (when (match-beginning 4)
                           (cons (- (match-end 4) level) (match-end 4))))
                  (start (save-excursion
                           (while (and (not (bobp))
                                       (save-excursion
                                         (forward-line -1)
                                         (looking-at-p (rx "[" (* nonl) "]" eol))))
                             (forward-line -1))
                           (point)))
                  (node (markup-evil-delimited ?= left right start)))
             (if (= level 1)
                 (setf (markup-node-level node) 0)
               (let ((shift (markup-node-shift node)))
                 (setf (markup-node-shift node)
                       (lambda (depth)
                         (when (= depth 1) (user-error "Reserved document title"))
                         (funcall shift depth)))))
             node))))))))

(defun adoc-mode-config-setup ()
  "Apply the shared display settings to AsciiDoc."
  (markup-evil-install #'adoc-mode-config--scan)
  (setq-local adoc-fontify-code-blocks-natively t)
  (markup-display-install #'adoc-mode-config--fontify))

(add-hook! 'adoc-mode-hook :depth 90 #'adoc-mode-config-setup)

;;; adoc-mode.el ends here
