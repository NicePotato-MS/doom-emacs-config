;;; textile-mode.el --- for those who dislike typing the same character over and over -*- lexical-binding: t; -*-

;;; Commentary:

;;; Code:

(require 'markup)

(markup-inherit-faces 'link 'textile-link-face 'textile-url-face)

(declare-function textile-re-concat "textile-mode" (items))
(defvar textile-font-lock-keywords)
(defvar textile-alignments)
(defvar textile-attributes)

(defun textile-mode-config--fontify (title end)
  "Apply the TITLE pattern to the line ending at END."
  (unless (memq 'textile-pre-face (markup-display-faces (point)))
    (let ((start (point)))
      (save-excursion
        (goto-char (markup-display-paragraph-start (point-min)))
        (when (looking-at title)
          (markup-display-heading (string-to-number (match-string 1)) start end))))
    (markup-display-native-list '(textile-ol-bullet-face textile-ul-bullet-face))))

(defun textile-mode-config-setup ()
  "Recognize headings at paragraph boundaries, including end of file."
  ;; Upstream requires two trailing newlines and accepts mid-paragraph hN.
  (font-lock-remove-keywords
   nil (cl-loop for rule in textile-font-lock-keywords
                when (pcase rule
                       (`(,_ 1 ',face . ,_)
                        (memq face '(textile-h1-face textile-h2-face
                                     textile-h3-face textile-h4-face
                                     textile-h5-face textile-h6-face))))
                collect rule))
  (let* ((alignment (concat (textile-re-concat textile-alignments) "?"))
         (title (concat (rx "h" (group (any "1-6")))
                        alignment (textile-re-concat textile-attributes) "*"
                        alignment (rx "." (? ".") (? ":" (+ (not space))) " "))))
    (markup-display-install (apply-partially #'textile-mode-config--fontify title))))

(autoload 'textile-mode "textile-mode" nil t)
(add-to-list 'auto-mode-alist '("\\.textile\\'" . textile-mode))
(add-hook! 'textile-mode-hook :depth 90 #'textile-mode-config-setup)

;;; textile-mode.el ends here
