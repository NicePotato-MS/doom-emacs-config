;;; goose-ts-mode.el --- Goose major mode -*- lexical-binding: t; -*-

;; Version: 0.1.0
;; Package-Requires: ((emacs "30.1"))

;;; Commentary:

;; THANK YOU CLANKER SORRY HUMANS
;;
;; Tree-sitter major mode for the Goose language with compile commands,
;; formatting through Apheleia and LSP through lsp-mode.  Run
;; `goose-ts-install-grammar' once on each machine.

;;; Code:

(require 'treesit)

(defvar apheleia-formatters)
(defvar apheleia-mode-alist)
(defvar lsp-language-id-configuration)
(declare-function lsp-register-client "lsp-mode")
(declare-function make-lsp-client "lsp-mode")
(declare-function lsp-stdio-connection "lsp-mode")
(declare-function lsp-activate-on "lsp-mode")
(declare-function lsp-deferred "lsp-mode")

(defgroup goose-ts nil
  "Major mode for the Goose language."
  :group 'languages)

(defcustom goose-ts-executable "goose"
  "Name of the Goose executable."
  :type 'string)

(defcustom goose-ts-enable-lsp t
  "Whether to start lsp-mode in local Goose files."
  :type 'boolean)

(defconst goose-ts-goose-version "v2026.7"
  "Goose release this mode targets.
To update, change this, run `goose-ts-install-grammar' and check
that highlighting still works.")

(defconst goose-ts--grammar-directory
  (expand-file-name (concat "~/.local/lib/tree-sitter/goose-"
                            goose-ts-goose-version))
  "Directory holding the grammar for `goose-ts-goose-version'.")

(add-to-list 'treesit-extra-load-path goose-ts--grammar-directory)

;; Text checks are done in Lisp rather than with query predicates: Emacs 30
;; emits `#match', which tree-sitter 0.26 and later reject.

(defun goose-ts--fontify (node face override start end)
  "Apply FACE to NODE, respecting OVERRIDE, START and END."
  (treesit-fontify-with-override (treesit-node-start node)
                                 (treesit-node-end node)
                                 face override start end))

(defun goose-ts--fontify-variant (node override start end &rest _)
  "Fontify field expression NODE if it names a variant, as in Shape.Dot.
OVERRIDE, START and END are as in `treesit-font-lock-rules'."
  (let ((type (treesit-node-child-by-field-name node "value"))
        (variant (treesit-node-child-by-field-name node "field"))
        (case-fold-search nil))
    (when (and (string-match-p "\\`[A-Z]" (treesit-node-text type t))
               (string-match-p "\\`[A-Z]" (treesit-node-text variant t)))
      (goose-ts--fontify type 'font-lock-type-face override start end)
      (goose-ts--fontify variant 'font-lock-constant-face override start end))))

(defun goose-ts--fontify-it (node override start end &rest _)
  "Fontify identifier NODE if it is the implicit parameter `it'.
OVERRIDE, START and END are as in `treesit-font-lock-rules'."
  (when (string= (treesit-node-text node t) "it")
    (goose-ts--fontify node 'font-lock-builtin-face override start end)))

(defvar goose-ts--font-lock-settings
  (treesit-font-lock-rules
   ;; Without :override the first rule to claim a node wins,
   ;; so specific rules come before general ones.
   :default-language 'goose

   :feature 'comment
   '([(line_comment) (block_comment)] @font-lock-comment-face)

   :feature 'string
   '([(string_literal) (raw_string_literal) (char_literal)]
     @font-lock-string-face)

   :feature 'escape-sequence
   :override t
   '((escape_sequence) @font-lock-escape-face)

   :feature 'keyword
   '(["as" "block" "break" "checkfree" "const" "coro" "defer" "deprecated"
      "distinct" "else" "enum" "export" "extern" "fields" "fn" "for" "from"
      "guard" "if" "import" "in" "inline" "let" "linear" "loop" "match"
      "namespace" "pad" "par" "pure" "recursive" "reduce" "resume" "return"
      "reusable" "root" "simd" "struct" "thread_fn" "trusted" "type" "types"
      "upto" "var" "variants" "while" "yield"]
     @font-lock-keyword-face
     (continue_expression) @font-lock-keyword-face
     (const_assert_statement "assert" @font-lock-keyword-face)
     (const_query name: (identifier) @font-lock-keyword-face))

   :feature 'constant
   '([(boolean_literal) (null)] @font-lock-constant-face
     (integer_parameter name: (identifier) @font-lock-constant-face)
     (enum_variant name: (identifier) @font-lock-constant-face)
     (variant_type variant: (identifier) @font-lock-constant-face)
     (struct_literal variant: (identifier) @font-lock-constant-face)
     (variant_constant variant: (identifier) @font-lock-constant-face)
     (variant_pattern variant: (identifier) @font-lock-constant-face)
     (pattern_list (identifier) @font-lock-constant-face)
     (range_pattern (identifier) @font-lock-constant-face)
     (negative_pattern (identifier) @font-lock-constant-face))

   ;; Payload-less variant such as Shape.Dot.
   :feature 'constant
   '((field_expression value: (identifier) field: (identifier))
     @goose-ts--fontify-variant)

   :feature 'number
   '([(int_literal) (float_literal)] @font-lock-number-face)

   :feature 'definition
   '((function_declaration
      name: [(identifier) @font-lock-function-name-face
             (scoped_identifier
              name: (identifier) @font-lock-function-name-face)])
     (extern_member
      name: [(identifier) @font-lock-function-name-face
             (scoped_identifier
              name: (identifier) @font-lock-function-name-face)])
     (parameter name: (identifier) @font-lock-variable-name-face)
     (function_value_parameter
      name: (identifier) @font-lock-variable-name-face)
     (variable_declaration name: (identifier) @font-lock-variable-name-face)
     (for_expression name: (identifier) @font-lock-variable-name-face)
     (for_expression index: (identifier) @font-lock-variable-name-face)
     (variant_pattern binding: (identifier) @font-lock-variable-name-face))

   :feature 'type
   '((primitive_type) @font-lock-type-face
     (type_parameter name: (identifier) @font-lock-type-face)
     (struct_declaration
      name: [(identifier) @font-lock-type-face
             (scoped_identifier name: (identifier) @font-lock-type-face)])
     (enum_declaration
      name: [(identifier) @font-lock-type-face
             (scoped_identifier name: (identifier) @font-lock-type-face)])
     (type_alias_declaration
      name: [(identifier) @font-lock-type-face
             (scoped_identifier name: (identifier) @font-lock-type-face)])
     (named_type
      name: [(identifier) @font-lock-type-face
             (scoped_identifier name: (identifier) @font-lock-type-face)])
     (struct_literal
      name: [(identifier) @font-lock-type-face
             (scoped_identifier name: (identifier) @font-lock-type-face)])
     (variant_constant
      name: [(identifier) @font-lock-type-face
             (scoped_identifier name: (identifier) @font-lock-type-face)]))

   :feature 'module
   '((namespace_declaration name: (identifier) @font-lock-constant-face)
     (namespace_alias (identifier) @font-lock-constant-face)
     (import_path (identifier) @font-lock-constant-face)
     (scoped_identifier namespace: (identifier) @font-lock-constant-face))

   :feature 'builtin
   '([(self) (wildcard_pattern)] @font-lock-builtin-face
     (identifier) @goose-ts--fontify-it)

   :feature 'function
   '((call_expression
      function: [(identifier) @font-lock-function-call-face
                 (scoped_identifier
                  name: (identifier) @font-lock-function-call-face)
                 (field_expression
                  field: (identifier) @font-lock-function-call-face)])
     (return_expression
      target: [(identifier) @font-lock-function-call-face
               (scoped_identifier
                name: (identifier) @font-lock-function-call-face)]))

   :feature 'property
   '((field_declaration name: (identifier) @font-lock-property-name-face)
     (field_initializer name: (identifier) @font-lock-property-name-face)
     (field_expression field: (identifier) @font-lock-property-use-face)
     (storage_name field: (identifier) @font-lock-property-use-face))

   :feature 'variable
   '((identifier) @font-lock-variable-use-face)

   :feature 'operator
   '(["=" ".=" "+" "-" "*" "/" "%" "==" "!=" ".==" ".!=" "<" "<=" ">" ">="
      "&&" "||" "!" "&" "|" "^" "~" "<<" ">>" "+=" "-=" "*=" "/=" "%=" "&="
      "|=" "^=" "<<=" ">>=" "++" "--" "->" "=>" ".." "?"]
     @font-lock-operator-face)

   :feature 'delimiter
   '(["," ";" ":" "::" "."] @font-lock-delimiter-face)

   :feature 'bracket
   '(["(" ")" "[" "]" "{" "}"] @font-lock-bracket-face))
  "Tree-sitter font-lock settings for `goose-ts-mode'.")

(defun goose-ts--call (program &rest arguments)
  "Run PROGRAM with ARGUMENTS, signaling an error if it fails."
  ;; The log buffer has its own `default-directory', so carry ours over.
  (let ((directory default-directory))
    (with-current-buffer (get-buffer-create "*goose-grammar*")
      (goto-char (point-max))
      (let ((default-directory directory))
        (unless (eql 0 (apply #'call-process program nil t nil arguments))
          (pop-to-buffer (current-buffer))
          (error "%s failed" program))))))

;;;###autoload
(defun goose-ts-install-grammar ()
  "Download and compile the grammar for `goose-ts-goose-version'.
Needs git and a C compiler.  Restart Emacs afterwards if an older
grammar was already loaded."
  (interactive)
  (let* ((compiler (or (executable-find "cc")
                       (executable-find "gcc")
                       (executable-find "clang")
                       (user-error "No C compiler found")))
         (library (expand-file-name
                   (concat "libtree-sitter-goose"
                           (car dynamic-library-suffixes))
                   goose-ts--grammar-directory))
         (temporary (concat library ".tmp"))
         (checkout (make-temp-file "goose-grammar-" t))
         (default-directory (file-name-as-directory checkout)))
    (unwind-protect
        (progn
          (message "Installing the Goose %s grammar..." goose-ts-goose-version)
          (goose-ts--call "git" "init" "--quiet")
          (goose-ts--call "git" "fetch" "--quiet" "--depth=1"
                          "https://github.com/aardappel/goose"
                          (concat "refs/tags/" goose-ts-goose-version))
          (goose-ts--call "git" "checkout" "--quiet" "FETCH_HEAD")
          (setq default-directory (expand-file-name "tree-sitter/" checkout))
          (make-directory goose-ts--grammar-directory t)
          (apply #'goose-ts--call compiler
                 `("-O3" "-shared" "-std=c11"
                   ,@(unless (eq system-type 'windows-nt) '("-fPIC"))
                   "-Isrc" "src/parser.c" "src/scanner.c" "-o" ,temporary))
          (rename-file temporary library t)
          (message "Installed %s" library))
      (setq default-directory temporary-file-directory)
      (when (file-exists-p temporary)
        (delete-file temporary))
      (delete-directory checkout t))))

(defun goose-ts--compile (command)
  "Save the buffer and run the Goose subcommand COMMAND on its file."
  (unless buffer-file-name
    (user-error "Buffer is not visiting a file"))
  (save-buffer)
  (compile (format "%s %s %s"
                   (shell-quote-argument goose-ts-executable)
                   command
                   (shell-quote-argument (file-local-name buffer-file-name)))))

(defun goose-ts-check ()
  "Run `goose check' on the current file."
  (interactive)
  (goose-ts--compile "check"))

(defun goose-ts-run ()
  "Run `goose run' on the current file."
  (interactive)
  (goose-ts--compile "run"))

(defun goose-ts-build ()
  "Run `goose build' on the current file."
  (interactive)
  (goose-ts--compile "build"))

(defvar-keymap goose-ts-mode-map
  :doc "Keymap for `goose-ts-mode'."
  "C-c C-c" #'goose-ts-check
  "C-c C-r" #'goose-ts-run
  "C-c C-b" #'goose-ts-build)

(defvar goose-ts-mode-syntax-table
  (let ((table (make-syntax-table)))
    (modify-syntax-entry ?/ ". 124b" table)
    (modify-syntax-entry ?* ". 23n" table)
    (modify-syntax-entry ?\n "> b" table)
    (modify-syntax-entry ?' "\"" table)
    (modify-syntax-entry ?_ "_" table)
    table)
  "Syntax table for `goose-ts-mode'.")

(defun goose-ts--syntax-propertize (start end)
  "Mark the delimiters of raw strings between START and END.
The syntax table alone miscounts the quotes in a triple-quoted string."
  (dolist (node (treesit-query-capture 'goose '((raw_string_literal) @string)
                                       start end t))
    (dolist (position (list (treesit-node-start node)
                            (1- (treesit-node-end node))))
      (put-text-property position (1+ position)
                         'syntax-table (string-to-syntax "|")))))

(defun goose-ts--setup-formatter ()
  "Register `goose format' with Apheleia, if it is installed."
  (when (require 'apheleia-formatters nil t)
    (setf (alist-get 'goose-format apheleia-formatters)
          '(goose-ts-executable "format" "-"))
    (setf (alist-get 'goose-ts-mode apheleia-mode-alist) 'goose-format)))

(defun goose-ts--start-lsp ()
  "Register and start the Goose language server, if possible."
  (when (and goose-ts-enable-lsp
             buffer-file-name
             (not (file-remote-p buffer-file-name))
             (executable-find goose-ts-executable)
             (require 'lsp-mode nil t))
    (add-to-list 'lsp-language-id-configuration '(goose-ts-mode . "goose"))
    (lsp-register-client
     (make-lsp-client
      :new-connection (lsp-stdio-connection
                       (lambda () (list goose-ts-executable "lsp")))
      :activation-fn (lsp-activate-on "goose")
      :server-id 'goose-ls))
    (lsp-deferred)))

;;;###autoload
(define-derived-mode goose-ts-mode prog-mode "Goose"
  "Major mode for editing Goose source files."
  (setq-local comment-start "// "
              comment-end "")
  (goose-ts--setup-formatter)
  ;; Runs after file and directory local variables are applied.
  (add-hook 'hack-local-variables-hook #'goose-ts--start-lsp nil t)
  (if (not (treesit-ready-p 'goose t))
      (message "No Goose %s grammar: run M-x goose-ts-install-grammar"
               goose-ts-goose-version)
    (treesit-parser-create 'goose)
    (setq-local treesit-font-lock-settings goose-ts--font-lock-settings
                treesit-font-lock-feature-list
                '((comment definition)
                  (keyword string type)
                  (builtin constant escape-sequence function module
                           number property)
                  (bracket delimiter operator variable))
                syntax-propertize-function #'goose-ts--syntax-propertize)
    (treesit-major-mode-setup)))

;;;###autoload
(add-to-list 'auto-mode-alist '("\\.goose\\'" . goose-ts-mode))

(provide 'goose-ts-mode)
;;; goose-ts-mode.el ends here
