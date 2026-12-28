;;; markdown-mode.el --- how original -*- lexical-binding: t; -*-

;;; Commentary:

;;; Code:

(require 'markup)

(markup-inherit-outline "markdown-header-face-%d")
(markup-inherit-faces 'markup-display-marker 'markdown-header-delimiter-face
                      'markdown-header-rule-face 'markdown-list-face)
(markup-inherit-faces 'link 'markdown-link-face 'markdown-url-face
                      'markdown-plain-url-face 'markdown-reference-face)

(defun markdown-mode-config--fontify (end)
  "Use the heading groups recorded by Markdown mode before END."
  ;; Groups 4 and 6 in markdown-regex-header include separating spaces.
  (when-let* ((heading (get-text-property (point) 'markdown-heading))
              ((memq 'markdown-header-delimiter-face
                     (markup-display-faces (point)))))
    (set-match-data heading)
    (when (match-beginning 4)
      (let* ((level (save-excursion (skip-chars-forward "#" end)))
             (right (when (match-beginning 6)
                      (save-excursion
                        (goto-char (match-beginning 6))
                        (skip-chars-forward " \t" end)
                        (point)))))
        ;; CommonMark permits at most six opening hashes.
        (if (<= level 6)
            (markup-display-heading level (point) end (+ (point) level) right)
          (let ((invalid (intern (format "markdown-header-face-%d" level))))
            (alter-text-property
             (point) end 'face
             (lambda (face)
               (remq invalid (remq 'markdown-header-delimiter-face
                                   (markup-face-list face))))))))))
  (markup-display-native-list '(markdown-list-face)))

(defun markdown-mode-config-setup ()
  "Use native Markdown heading and list recognition."
  (setq-local markdown-fontify-code-blocks-natively t
              markdown-fontify-whole-heading-line nil)
  (markup-display-install #'markdown-mode-config--fontify))

(add-hook! 'markdown-mode-hook :depth 90 #'markdown-mode-config-setup)

;;; markdown-mode.el ends here
