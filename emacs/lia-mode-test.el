;;; lia-mode-test.el --- ERT tests for lia-mode -*- lexical-binding: t; -*-
(require 'ert)
(require 'lia-mode)

(defvar julia-mode-latexsubs)

(defmacro lia-test--with (text &rest body)
  `(with-temp-buffer (insert ,text) (lia-mode) ,@body))

(ert-deftest lia-mode/auto-mode ()
  (should (eq 'lia-mode
              (cdr (seq-find (lambda (e) (string-match-p (car e) "x.lia"))
                             auto-mode-alist)))))

(ert-deftest lia-mode/derived ()
  (lia-test--with "" (should (derived-mode-p 'lisp-mode))))

(ert-deftest lia-mode/indent ()
  (lia-test--with "(defmethod area ((s circle))\n(* 2 s))\n(defstruct point\nx y)\n(declaim (inline f))\n(while t\n(f))\n(defun f [x]\n(g x))"
    (indent-region (point-min) (point-max))
    (should (equal (buffer-string)
                   "(defmethod area ((s circle))\n  (* 2 s))\n(defstruct point\n  x y)\n(declaim (inline f))\n(while t\n  (f))\n(defun f [x]\n  (g x))"))))

(ert-deftest lia-mode/vector-brackets ()
  (lia-test--with "[1 [2 3]]"
    (should (= (scan-sexps 1 1) (point-max)))))

(ert-deftest lia-mode/font-lock ()
  (lia-test--with "(defun foo [x] x)"
    (font-lock-ensure)
    (should (eq (get-text-property 8 'face) 'font-lock-function-name-face))))

(ert-deftest lia-mode/latexsub ()
  (skip-unless (featurep 'julia-mode-latexsubs))
  (lia-test--with "(f \\alpha"
    (goto-char (point-max))
    (call-interactively #'lia-latexsub-or-indent)
    (should (equal (buffer-string) "(f α")))
  (lia-test--with "(f \\alpha"
    (goto-char (point-max))
    (let ((completion-at-point-functions '(lia-latex-capf)))
      (should (lia-latex-capf)))))

(ert-deftest lia-mode/tab-indents-without-latex ()
  (lia-test--with "(progn\n1)"
    (goto-char (point-max))
    (call-interactively #'lia-latexsub-or-indent)
    (should (equal (buffer-string) "(progn\n  1)"))))

(ert-deftest lia-mode/keys ()
  (dolist (k '(("C-c C-z" . lia-switch-to-repl) ("C-x C-e" . lia-eval-last-sexp)
               ("C-M-x" . lia-eval-defun) ("C-c C-r" . lia-eval-region)
               ("C-c C-b" . lia-eval-buffer) ("C-c C-l" . lia-load-file)
               ("C-c C-j" . lia-compile-to-julia)))
    (should (eq (lookup-key lia-mode-map (kbd (car k))) (cdr k)))))

(ert-deftest lia-mode/find-file-activates-mode ()
  (let* ((dir (make-temp-file "lia-test" t))
         (file (expand-file-name "x.lia" dir)))
    (unwind-protect
        (progn (write-region "(defn f [x] x)\n" nil file)
               (with-current-buffer (find-file-noselect file)
                 (unwind-protect (should (eq major-mode 'lia-mode))
                   (kill-buffer))))
      (delete-directory dir t))))

(ert-deftest lia-mode/lisp-files-not-claimed-by-default ()
  (should-not (member '("\\.lisp\\'" . lia-mode) auto-mode-alist)))

(ert-deftest lia-mode/latexsub-unknown-name-is-noop ()
  (lia-test--with "(f \\zzzznotathing"
    (goto-char (point-max))
    (should-not (lia-latexsub))
    (should (equal (buffer-string) "(f \\zzzznotathing"))))

(ert-deftest lia-mode/latexsub-only-at-point ()
  (skip-unless (featurep 'julia-mode-latexsubs))
  (lia-test--with "(f \\alpha x"
    (goto-char (point-max))
    (should-not (lia-latexsub))
    (should (equal (buffer-string) "(f \\alpha x"))))

(ert-deftest lia-mode/latexsub-greek-and-subscript ()
  (skip-unless (featurep 'julia-mode-latexsubs))
  (dolist (c '(("\\beta" . "β") ("\\lambda" . "λ") ("\\pi" . "π")))
    (lia-test--with (concat "(+ " (car c))
      (goto-char (point-max))
      (call-interactively #'lia-latexsub-or-indent)
      (should (equal (buffer-string) (concat "(+ " (cdr c)))))))

(ert-deftest lia-mode/fallback-function-used-without-table ()
  (let* ((called nil)
        (lia-latexsub-fallback-function (lambda () (setq called t)))
        (julia-mode-latexsubs nil))
    (lia-test--with "(f \\alpha"
      (goto-char (point-max))
      (call-interactively #'lia-latexsub-or-indent)
      (should called))))

(ert-deftest lia-mode/comments-and-strings-fontlock ()
  (lia-test--with "; (defn x)\n\"(defn y)\""
    (font-lock-ensure)
    (should (eq (get-text-property 3 'face) 'font-lock-comment-face))
    (should (eq (get-text-property 14 'face) 'font-lock-string-face))))

(ert-deftest lia-mode/shared-symbols-defined-once ()
  (dolist (sym '(lia-program lia-latexsub lia-latex-capf lia-latexsub-fallback-function))
    (should (string-match-p "lia-common" (symbol-file sym))))
  (should (string-match-p "lia-repl" (symbol-file 'lia-repl-history-file)))
  (should-not (fboundp 'lia-repl))
  (should-not (boundp 'lia-repl-prompt-regexp)))

(ert-deftest lia-mode/tab-in-repl-buffer ()
  (skip-unless (lia-latex-table))
  (let ((lia-repl-history-file nil))
    (with-temp-buffer
      (lia-repl-mode)
      (lia-repl--show-prompt)
      (goto-char (point-max))
      (insert "\\alpha")
      (lia-repl-tab)
      (should (equal (lia-repl--input) "α")))))

(ert-deftest lia-mode/eval-sends-through-client ()
  (let (sent (lia-client-current (lia-client--make-conn)))
    (cl-letf (((symbol-function 'lia-client-live-p) (lambda (_) t))
              ((symbol-function 'lia-client-eval)
               (lambda (_c code _cb &rest args) (push (cons code args) sent))))
      (lia-test--with "(def x 1)\n(+ x 2)"
        (goto-char (point-max))
        (lia-eval-last-sexp)
        (should (equal (caar sent) "(+ x 2)"))
        (goto-char 3)
        (lia-eval-defun)
        (should (equal (caar sent) "(def x 1)"))))))

(ert-deftest lia-mode/inline-result-overlay ()
  (lia-test--with "(+ 1 2)"
    (lia--show-inline (current-buffer) (point-max) "3" 'lia-eval-inline-face)
    (should (string-match-p "=> 3" (overlay-get lia--inline-overlay 'after-string)))
    (goto-char (point-max)) (insert "x")
    (should-not (overlay-buffer lia--inline-overlay))))

(ert-deftest lia-mode/error-buffer-navigates-to-line ()
  (let ((file (make-temp-file "lia-err" nil ".lia" "(a)\n(b)\n(boom)\n")))
    (unwind-protect
        (progn
          (when (get-buffer lia-error-buffer-name) (kill-buffer lia-error-buffer-name))
          (with-current-buffer (lia--report-error `((ex . "boom!") (file . ,file) (line . 3) (column . 1)))
            (goto-char (point-min))
            (compilation-next-error 0)
            (let ((msg (get-text-property (point) 'compilation-message)))
              (should msg))
            (compile-goto-error)
            (should (equal (file-truename buffer-file-name) (file-truename file)))
            (should (= (line-number-at-pos) 3))))
      (delete-file file))))

(ert-deftest lia-mode/interrupt-sends-last-pending-id ()
  (let ((lia--pending-evals '("7" "5")) sent)
    (cl-letf (((symbol-function 'lia-client-ensure) (lambda () 'conn))
              ((symbol-function 'lia-client-interrupt) (lambda (c id) (push (list c id) sent))))
      (lia-interrupt)
      (should (equal sent '((conn "7")))))))
