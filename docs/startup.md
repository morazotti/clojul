# Startup time

Nothing to configure: `using Lia` loads a precompiled package, and the first
`lia -e`, `lia file.lisp` or REPL line is fast out of the box.

The Prelude is already a module of the package, so Pkg precompiles it. What
used to be slow was the first use of the reader, the compiler, `eval_form` and
the REPL (Julia compiling them on first call). `src/precompile.jl` runs a
[PrecompileTools] workload while the package is precompiled: it reads and
evaluates a program using `defvar`, `defun`, `defmacro`, `defstruct`,
`defmethod`, `let`, `cond`, hash tables, broadcasting, numbers and character
literals, prints the results, and runs a short session (with an incomplete
form and an error) through `Lia.repl`.

## Measurements

`bench/startup_bench.sh [N]` prints the median of N runs (default 5), in ms,
using `julia --startup-file=no` on the project:

```
bench/startup_bench.sh        # using Lia, first eval, defun/let/cond, REPL
bench/startup_bench.sh 10     # 10 runs each
```

Results (median of 5, Julia 1.13.2):

| case                                  | before  | after  |
|---------------------------------------|--------:|-------:|
| `using Lia`                           |  211 ms | 225 ms |
| first `eval_string("(+ 1 2)")`        |  977 ms | 235 ms |
| `defun`/`let`/`cond`/`mapcar`         | 1482 ms | 262 ms |
| REPL (`Lia.repl`, 3 lines on stdin)   | 1329 ms | 295 ms |

The first eval is about 4× faster and the REPL about 4.5×. Loading the package
costs the same; precompilation goes from ~1 s to ~3 s, paid once (and again
after each change to the sources).

## Limits

- Tab completion in the terminal REPL (`\alpha<TAB>`) is not part of the
  workload and is still cold on first use.
- A sysimage (PackageCompiler) was not built: startup is already close to the
  floor set by `using Lia`.
- The workload runs in a module of the package (`Lia.Warmup`); it does not leak
  definitions into your REPL or `Main`.
- The history file is looked up from the current `HOME` on each use
  (`~/.lia_history`), not fixed at precompilation time.

[PrecompileTools]: https://github.com/JuliaLang/PrecompileTools.jl
