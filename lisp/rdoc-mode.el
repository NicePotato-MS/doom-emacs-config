;;; rdoc-mode.el --- ruby !!! so shiny !!! -*- lexical-binding: t; -*-

;;; Commentary:

;;; Code:

(require 'markup)
(require 'markup-evil)

(defvar rdoc-description-face)

(defun rdoc-mode-config--fontify (end)
  "Style headings, links and list markers up to END.
RDoc's parser counts leading equals signs.  The mode itself groups
all levels from four onward under a single face."
  (when (looking-at (rx (+ "=")))
    (markup-display-heading (min 6 (- (match-end 0) (point)))
                            (point) end (match-end 0)))
  (unless (looking-at-p (rx blank))
    (markup-display-links
     (rx (or "http://" "https://" "ftp://" "mailto:" "link:" "www.")
         (+ (not (any space "]"))))
     end))
  (markup-display-native-list (list rdoc-description-face)))

(defun rdoc-mode-config--scan ()
  "Collect unindented RDoc titles."
  (markup-evil-lines
   (lambda ()
     (when (looking-at (rx (group (** 1 6 "=")) (+ blank) (not space)))
       (markup-evil-delimited ?= (cons (point) (match-end 1)) nil)))))

(defun rdoc-mode-config-setup ()
  "Distinguish all six RDoc heading levels."
  (markup-evil-install #'rdoc-mode-config--scan)
  (markup-display-install #'rdoc-mode-config--fontify))

(autoload 'rdoc-mode "rdoc-mode" nil t)
(add-to-list 'auto-mode-alist '("\\.rdoc\\'" . rdoc-mode))
(add-hook! 'rdoc-mode-hook :depth 90 #'rdoc-mode-config-setup)

;;; rdoc-mode.el ends here
