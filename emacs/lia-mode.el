;;; lia-mode.el --- Major mode for Lia (Lisp on Julia) -*- lexical-binding: t; -*-

;; Package-Requires: ((emacs "27.1"))
;; Keywords: languages, lisp

;;; Commentary:

;; `lia-mode' is derived from `lisp-mode'.  It provides font-lock and
;; indentation for the Lia special forms, LaTeX->Unicode substitution
;; (\alpha TAB => α, see lia-common.el) and evaluation through the client of
;; `lia --server' (lia-repl.el): C-c C-z shows the *lia-repl* buffer (starting
;; the server if needed), C-x C-e / C-M-x / C-c C-r / C-c C-b / C-c C-l send
;; code to it.

;;; Code:

(require 'lisp-mode)
(require 'subr-x)
(require 'lia-common)
(require 'lia-client)
(require 'lia-repl)

(defcustom lia-mode-handle-lisp-files nil
  "Se não-nil, arquivos .lisp também abrem em `lia-mode'."
  :type 'boolean :group 'lia
  :set (lambda (sym val)
         (set-default sym val)
         (if val
             (add-to-list 'auto-mode-alist '("\\.lisp\\'" . lia-mode))
           (setq auto-mode-alist
                 (delete '("\\.lisp\\'" . lia-mode) auto-mode-alist)))))

;;;; LaTeX -> Unicode

(defun lia-latexsub-or-indent (&optional arg)
  "Faz a substituição LaTeX->Unicode antes do ponto; senão, indenta."
  (interactive "P")
  (unless (lia-latexsub)
    (lisp-indent-line arg)))

;;;; Indentação e font-lock

(dolist (spec '((defn . defun) (defgeneric . 2) (defmethod . 2) (defstruct . 1)
                (declaim . 0) (defsetf . 2) (define-setf-expander . 2)
                (dotimes . 1) (dolist . 1) (while . 1) (multiple-value-bind . 2)
                (with-open-file . 1) (block . 1) (case . 1) (ecase . 1)
                (using . 0) (julia-type . 0)
                ;; Clojure forms
                (fn . 1) (loop . 1) (doseq . 1) (for . 1) (match . 1) (if-let . 1) (when-let . 1)
                (when-not . 1) (if-not . 1) (ns . 1) (def . 1) (defn- . defun)))
  (put (car spec) 'lisp-indent-function
       (if (symbolp (cdr spec)) (get (cdr spec) 'lisp-indent-function) (cdr spec))))
(put 'defn 'lisp-indent-function 2)

(defconst lia-font-lock-keywords
  `((,(concat "(\\(" (regexp-opt '("defn" "defgeneric" "defmethod" "defstruct"
                                  "declaim" "defsetf" "define-setf-expander"
                                  "defmacro" "defun" "defvar" "defparameter" "defn-" "def" "ns") t)
              "\\)\\_>[ \t]+\\(\\(?:\\sw\\|\\s_\\)+\\)")
     (1 font-lock-keyword-face) (2 font-lock-function-name-face))
    (,(concat "(" (regexp-opt '("while" "using" "import-julia" "julia-type"
                                "mapv" "multiple-value-call" "multiple-value-list"
                                "nth-value" "with-open-file" "return" "->" "->>"
                                "fn" "loop" "recur" "doseq" "for" "match" "if-let" "when-let"
                                "if-not" "when-not" "in-ns" "require")
                              t)
              "\\_>")
     1 font-lock-keyword-face)
    ("\\\\[[:alpha:]][[:alnum:]_^]*" 0 font-lock-constant-face)
    ("\\_<\\(?:true\\|false\\|nil\\)\\_>" 0 font-lock-constant-face))
  "Realces extras do Lia, sobre os de `lisp-mode'.")

;;;; Evaluation (through the client of lia --server)

(defun lia--eval-callback ()
  "Callback for a request from a source buffer: REPL buffer and echo area."
  (let ((repl (get-buffer lia-repl-buffer-name)))
    (lambda (response)
      (when (buffer-live-p repl)
        (with-current-buffer repl (lia-repl-handle response)))
      (let-alist response
        (cond (.ex (message "%s" .ex))
              (.value (message "=> %s" .value)))))))

(defun lia--with-connection (fn)
  "Calls FN with a live connection, starting the server first if needed."
  (if (lia-client-live-p lia-client-current)
      (funcall fn lia-client-current)
    (lia-jack-in (lambda (conn) (lia-repl-open conn) (funcall fn conn)))))

(defun lia-eval-string (code &optional beg)
  "Evaluates CODE on the server; BEG is its position in the current buffer."
  (let ((file buffer-file-name)
        (line (and beg (line-number-at-pos beg)))
        (column (and beg (1+ (save-excursion (goto-char beg) (current-column))))))
    (lia--with-connection
     (lambda (conn)
       (lia-client-eval conn code (lia--eval-callback)
                        :file file :line (and file line) :column (and file column))))))

(defun lia-eval-region (beg end)
  "Evaluates the region BEG..END."
  (interactive "r")
  (lia-eval-string (buffer-substring-no-properties beg end) beg))

(defun lia-eval-last-sexp ()
  "Evaluates the form before point."
  (interactive)
  (lia-eval-region (save-excursion (backward-sexp) (point)) (point)))

(defun lia-eval-defun ()
  "Evaluates the top-level form at point."
  (interactive)
  (let* ((beg (save-excursion (end-of-defun) (beginning-of-defun) (point)))
         (end (save-excursion (goto-char beg) (end-of-defun) (skip-chars-backward " \t\n") (point))))
    (lia-eval-region beg end)))

(defun lia-eval-buffer ()
  "Evaluates the whole buffer."
  (interactive)
  (lia-eval-region (point-min) (point-max)))

(defun lia-load-file ()
  "Saves the buffer's file and loads it on the server (`load-file')."
  (interactive)
  (unless buffer-file-name (user-error "Buffer not associated to a file"))
  (save-buffer)
  (let ((path (expand-file-name buffer-file-name)))
    (lia--with-connection
     (lambda (conn)
       (lia-client-send conn `((op . "load-file") (path . ,path)) (lia--eval-callback))))))

(defun lia-compile-to-julia ()
  "Run `lia compile' on the current buffer's file."
  (interactive)
  (unless buffer-file-name (user-error "Buffer not associated to a file"))
  (save-buffer)
  (compile (format "%s compile %s" lia-program
                   (shell-quote-argument buffer-file-name))))

;;;; Keymap

(defvar lia-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map lisp-mode-shared-map)
    (define-key map (kbd "TAB") #'lia-latexsub-or-indent)
    (define-key map (kbd "C-c C-z") #'lia-switch-to-repl)
    (define-key map (kbd "C-x C-e") #'lia-eval-last-sexp)
    (define-key map (kbd "C-M-x")   #'lia-eval-defun)
    (define-key map (kbd "C-c C-r") #'lia-eval-region)
    (define-key map (kbd "C-c C-b") #'lia-eval-buffer)
    (define-key map (kbd "C-c C-l") #'lia-load-file)
    (define-key map (kbd "C-c C-j") #'lia-compile-to-julia)
    map))

;;;; Major mode

(defvar lia-mode-syntax-table
  (let ((table (make-syntax-table lisp-mode-syntax-table)))
    ;; [..] são vetores e listas de parâmetros: delimitadores balanceados.
    (modify-syntax-entry ?\[ "(]" table)
    (modify-syntax-entry ?\] ")[" table)
    (modify-syntax-entry ?\{ "(}" table)
    (modify-syntax-entry ?\} "){" table)
    table)
  "Tabela de sintaxe do `lia-mode'.")

;;;###autoload
(define-derived-mode lia-mode lisp-mode "Lia"
  "Modo para código Lia."
  (setq-local comment-start ";")
  (setq-local lisp-indent-function #'lisp-indent-function)
  (font-lock-add-keywords nil lia-font-lock-keywords)
  (add-hook 'completion-at-point-functions #'lia-latex-capf nil t))

;;;###autoload
(add-to-list 'auto-mode-alist '("\\.lia\\'" . lia-mode))

(provide 'lia-mode)
;;; lia-mode.el ends here
