# lia-mode (Emacs)

`lia-mode.el`: major mode derived from `lisp-mode` for `.lia` files.

```elisp
(add-to-list 'load-path "/path/to/lia.jl/emacs")
(require 'lia-mode)
```

- Font-lock, indentation (`defn`, `defmethod`, `defgeneric`, `defstruct`, `declaim`, ...)
  and `[..]` as balanced brackets.
- Evaluation through the client of `lia --server` (`lia-repl.el`, `lia-client.el`):
  `C-c C-z` shows `*lia-repl*` (starting the server if needed), `C-x C-e`, `C-M-x`,
  `C-c C-r`, `C-c C-b`, `C-c C-l` (`load-file`) send code to it; `C-c C-j` runs `lia compile`.
- LaTeX to Unicode (`lia-common.el`): `\alpha<TAB>` becomes `α` in `lia-mode` and in
  `*lia-repl*`, and as `completion-at-point`. It uses the table of `julia-mode`
  (`julia-mode-latexsubs`), which is optional; without it TAB only indents
  (see `lia-latexsub-fallback-function`).
- Completion (`lia-complete.el`): `completion-at-point` offers LaTeX names, then Lia symbols and
  Julia functions (op `complete` of the server, cached by prefix, dropped after each eval or
  `load-file`), then `dabbrev-capf`. Without a connection only LaTeX and buffer words (it never
  starts the server).
- `.lisp` files stay out of `lia-mode` unless `lia-mode-handle-lisp-files` is set.

Tests: `emacs -Q --batch -L emacs -L <julia-mode dir> -l emacs/lia-mode-test.el -l emacs/lia-repl-test.el -l emacs/lia-complete-test.el -f ert-run-tests-batch-and-exit`

Against a real server (needs julia): `emacs -Q --batch -L emacs -L <julia-mode dir> -l emacs/lia-complete-real-test.el -f ert-run-tests-batch-and-exit`
