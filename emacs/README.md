# lia-mode (Emacs)

`lia-mode.el`: major mode derived from `lisp-mode` for `.lia` files.

```elisp
(add-to-list 'load-path "/path/to/lia.jl/emacs")
(require 'lia-mode)
```

- Font-lock, indentation (`defn`, `defmethod`, `defgeneric`, `defstruct`, `declaim`, ...)
  and `[..]` as balanced brackets.
- REPL over comint (`C-c C-z`), `C-x C-e`, `C-M-x`, `C-c C-r`, `C-c C-b`, `C-c C-l`,
  `C-c C-j` (`lia compile`); history in `lia-repl-history-file`.
- LaTeX to Unicode: `\alpha<TAB>` becomes `α`, also in the REPL buffer, and as
  `completion-at-point`. It uses the table of `julia-mode` (`julia-mode-latexsubs`),
  which is optional; without it TAB only indents (see `lia-latexsub-fallback-function`).
- `.lisp` files stay out of `lia-mode` unless `lia-mode-handle-lisp-files` is set.

Tests: `emacs -Q --batch -L emacs -L <julia-mode dir> -l emacs/lia-mode-test.el -f ert-run-tests-batch-and-exit`
