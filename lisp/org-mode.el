;;; org-mode.el --- emacs hood classic -*- lexical-binding: t; -*-

;;; Commentary:

;;; Code:

(require 'markup)

(markup-inherit-outline "org-level-%d" 1 8)
(markup-inherit-faces 'outline-1 'org-document-title)

;; One column per level is already supplied by the literal stars.
(defvar org-indent-indentation-per-level)
(after! org-indent
  (setq org-indent-indentation-per-level 1))

(declare-function org-at-item-p "org-list" ())
(defvar org-list-full-item-re)
(defvar org-level-faces)

(defun org-mode-config--fontify (end)
  "Style leading stars and list markers before END."
  (cond
   ((and (looking-at (rx (group (+ "*")) blank))
         (markup-display-find-face (point) (match-end 0) org-level-faces))
    (put-text-property (point) (1- (match-end 1)) 'face 'markup-display-marker))
   ((and (looking-at org-list-full-item-re)
         (save-match-data (org-at-item-p)))
    (goto-char (match-beginning 1))
    (let ((start (point)))
      (skip-chars-forward "^ \t" end)
      (markup-display-list-marker start (point))))))

(defun org-mode-config-setup ()
  "Keep the last Org headline star at its native size."
  (setq-local org-hide-leading-stars nil
              org-indent-mode-turns-on-hiding-stars nil
              org-src-fontify-natively t
              org-fontify-whole-heading-line nil
              org-cycle-level-faces nil)
  (markup-display-install #'org-mode-config--fontify))

(add-hook! 'org-mode-hook :depth 90 #'org-mode-config-setup)

;;; org-mode.el ends here
