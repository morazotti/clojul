# Lia
![a](assets/logo.webp)
A dialect of **pragmatic Common Lisp** on top of the Julia engine, designed for
scientific programming. Lia is a **Lisp-to-Julia compiler**: it reads Lisp
text, turns it into Julia expressions and lets Julia compile and run them.
There are no data structures of its own: vectors, matrices and dictionaries are
Julia's, so the code runs at Julia speed and uses Julia's libraries.

> Status: v1 under development. What is left out is listed in [What does not
> exist in v1](#what-does-not-exist-in-v1).

## Installation

Requirements: [Julia](https://julialang.org/downloads/) (tested with 1.13).
There are no other dependencies.

### Installer (outside a checkout)

Until Lia is in the Julia registry, `install.sh` installs it under a prefix
(default `~/.local`): it clones the repository into `PREFIX/share/lia`, runs
`Pkg.instantiate`/`precompile` and links `PREFIX/bin/lia`.

```
git clone git@github.com:morazotti/lia.jl.git && ./lia.jl/install.sh
export PATH="$HOME/.local/bin:$PATH"     # if it is not there yet
lia -e '(+ 1 2)'
```

Options: `--prefix DIR` (or `LIA_PREFIX`), `--repo URL_OR_PATH` (or `LIA_REPO`),
`--ref REF` (branch/tag/commit; or `LIA_REF`). It needs `julia` (>= 1.10, set
with `LIA_MIN_JULIA`) and `git`, runs from any directory, and running it again
updates the installation. To remove it: `./install.sh --uninstall` (with the
same `--prefix`).

### From a checkout

```
git clone git@github.com:morazotti/lia.jl.git lia
cd lia
julia --project -e 'using Pkg; Pkg.test()'    # optional: runs the test suite
```

To use `lia` from any folder, put `bin/` on your `PATH` (or symlink
`bin/lia`):

```
export PATH="$PWD/bin:$PATH"
```

The first run compiles the package and takes a few seconds.

## Usage

```
bin/lia                 # REPL (multi-line input, history in ~/.lia_history, *1 *2 *3 *e)
bin/lia file.lisp       # runs the file (errors: file:line[:column])
bin/lia -e '(+ 1 2)'    # evaluates an expression
bin/lia -i file.lisp       # runs it and enters the REPL
bin/lia --env=DIR ...   # user package environment (see below)
```

Exit with `:quit`, `(exit)` or Ctrl-D. In a terminal the REPL already has line
editing (arrows, history, Ctrl-A/E/R), without `rlwrap`, and `\alpha<TAB>`
becomes `α`. Details in [docs/repl.md](docs/repl.md).

An example. Save it as `ciencia.lisp`:

```lisp
(defvar *x* #(1.0 2.0 3.0 4.0))
(defparameter *y* (mapv * 2 *x*))        ; broadcasting: 2 .* x
(format t "~a~%" (dot *x* *y*))          ; 60.0
(format t "~a~%" (mean *y*))             ; 5.0

(defun normaliza (v) (mapv / v (norm v)))
(format t "~a~%" (normaliza #(3.0 4.0))) ; #(0.6 0.8)

(let ((m #2A((1.0 2.0) (3.0 4.0))))
  (setf (aref m 1 1) 10.0)               ; Julia indices, starting at 1
  (format t "~a~%" (det m)))
```

There are more programs in `test/programs/`, each with its expected output.

In the REPL:

```
lia> (defun dobro (x) (* 2 x))
dobro
lia> (dobro 21)
42
lia> (mapv dobro #(1 2 3))
#(2 4 6)
```

### User packages (like a venv)

`bin/lia` stacks the user's environment on `LOAD_PATH`, right after Lia's own, so
`(using X)` / `(import-julia X)` see its packages. Lia's `Project.toml` and
`Manifest.toml` are never touched. The first that exists wins: `--env=DIR`, the
`JULIA_PROJECT` directory (or `Project.toml` file), a `Project.toml` (or
`JuliaProject.toml`) in the current directory (no walking up), and otherwise Julia's
global environment (`@v#.#`). `Lia.user_env_dir()` returns the chosen directory. Limit:
Lia's environment comes first, so on a version conflict for the same package, Lia's wins.

### Using it as a Julia library

```julia
using Lia
env = new_env()
eval_string("(+ 1 2)", env)         # => 3
read_string("(+ 1 2)")              # => the form (+ 1 2), as data
compile_form(read_string("(+ 1 2)"), env)   # => the generated Expr: :(1 + 2)
load_file("programa.lisp", env)     # runs a file, one top-level form at a time
```

## The dialect

### Lisp-1, with Julia's variables

Lia is **Lisp-1**: functions and variables live in the same namespace, as in
Scheme and in Julia. There is no `funcall` or `(function f)`: a function is an
ordinary value, passed around and called by name.

```lisp
(defun aplica (f x) (f x))
(aplica sin 0.0)          ; no funcall, no #'
```

The reason: Julia is Lisp-1, and each Lisp name becomes a Julia variable
directly, with the lexical scope of Julia's `let`. A Lisp-2 would require a
second name table with no counterpart in the generated code. For compatibility
with Common Lisp sources, `#'f` is accepted and read as `f`.

### kebab-case becomes snake_case

Lisp writes names in **kebab-case**; when generating Julia code, a `-` between
alphanumeric characters becomes `_`. So `meu-nome` is the Julia variable
`meu_nome`, and `remove-if` is the function `remove_if`.

**Write in kebab-case and avoid `snake_case` in Lisp.** `meu_nome` and
`meu-nome` give the same Julia variable and collide; only kebab-case is the
dialect's style.

### Reader

The reader is case-sensitive and accepts Unicode (`α`, `x₁`), `!` and dotted
operators (`.+`) in symbols.

| Text | Result |
|-------|-----------|
| `:alpha` | the `Symbol` `:alpha` |
| `Plot:plot` | `Plot.plot` (qualified module access) |
| `x::T` | type annotation |
| `@time`, `@inbounds` | Julia macros, passed through |
| `#(1 2 3)` | `Vector` |
| `#2A((1 2) (3 4))` | `Matrix` |
| `{:k 1}` | `Dict` |
| `#c(1 2)` | `Complex` |
| `#xFF` `#b101` `#o17` | integers in base 16, 2 and 8 |
| `#\a` | `Char` |
| `#'f` | `f` |
| `#\| ... \|#` | block comment |

There is no `[ ]`: vectors are `#( )`. Clojure's `#` dispatches and reader
macros (`#{}`, `#_`, `#?`, `#()` as an anonymous function, `^`, `@`, `~`, `~@`)
do not exist. Details in [docs/reader.md](docs/reader.md).

### Forms

`defun`, `defmacro`, `defvar`, `defparameter`, `let`, `let*`, `lambda`, `if`,
`cond`, `when`, `unless`, `and`, `or`, `progn`, `dotimes`, `dolist`, `apply`,
`->` and `->>`. Only `nil` and `false` are falsy (`0` is truthy). The parameter
list accepts `&optional`, `&rest` and `&key`.

**Pragmatic `setf`**: assigns to variables, array indices and dictionary
entries, and becomes Julia's `=` or `setindex!`.

```lisp
(setf x 10)
(setf (aref v 2) 9)
(setf (gethash :a tabela) 1)
```

`(make-hash-table)` and `gethash` are Julia's `Dict` and `get`, and `(:k map
[default])` looks up a key. See [docs/compiler.md](docs/compiler.md).

### Broadcasting

`mapv` (or `map` with `'vector`) applies a function element by element using
Julia's dot syntax, with loop fusion and Julia's semantics (including
`DimensionMismatch` for incompatible sizes):

```lisp
(mapv + #(1 2 3) #(10 20 30))     ; (+).(a, b)  => #(11 22 33)
(mapv sin x)                      ; sin.(x)
(mapv * m 2)                      ; works with matrices; the scalar is broadcast
```

### Scientific core

Common Lisp functions over native `Vector`, `Matrix` and `Dict`: `mapcar`,
`reduce`, `remove-if`, `sort`, `subseq`, `iota`, `linspace`, `make-array`,
`format`, plus linear algebra and statistics (`dot`, `det`, `inv`, `eigen`,
`mean`, `std`...). There is no `cons` or lazy sequences: a sequence function
returns a new vector, computed eagerly. Julia's functions (`sum`, `zeros`,
`rand`...) remain available. See [docs/core.md](docs/core.md).

### Macros

`defmacro` with quasiquote (`` ` ``, `,`, `,@`) and `gensym`, **non-hygienic**,
as in Common Lisp. See [docs/macros.md](docs/macros.md).

## What does not exist in v1

- true dynamic scope (`defvar` creates an ordinary global, not a special variable);
- condition system and restarts (`handler-case`, `restart-case`...);
- `values` and multiple return values;
- `define-setf-expander` and user-extended `setf`;
- user reader macros;
- the `#+`, `#-`, `#.` and `#p` dispatches;
- `cons`, linked lists and lazy sequences (use vectors);
- Clojure's persistent data structures, namespaces and `require`.

## Documentation

- [docs/arquitetura.md](docs/arquitetura.md): the reader → compiler → eval path.
- [docs/reader.md](docs/reader.md): reader and data model.
- [docs/compiler.md](docs/compiler.md): forms, `defun`, `let`, `setf`, broadcasting, macros.
- [docs/core.md](docs/core.md): scientific core functions (Vector/Matrix).
- [docs/macros.md](docs/macros.md): `defmacro`, quasiquote and `gensym`.
- [docs/julia-interop.md](docs/julia-interop.md): calling Julia: `Mod:name`, `import-julia`, keywords, conversions.
- [docs/types.md](docs/types.md): types, `declare`/`the`/`declaim`, `defmethod`, `eql`, `defstruct`, type stability.
- [docs/repl.md](docs/repl.md): loader, REPL and command line.
- [docs/aot.md](docs/aot.md): `lia compile`, ahead-of-time `.jl` modules from `.lisp`.
- [docs/startup.md](docs/startup.md): startup time, the precompile workload and `bench/startup_bench.sh`.

## Repository layout

| Path | Contents |
|---------|----------|
| `src/` | the reader, the compiler, the core, the loader and the REPL |
| `bin/lia` | the executable |
| `test/` | tests (`Pkg.test()`) |
| `test/programs/` | example programs (`.lisp`), each with its expected output (`.out`); they run with `load_file` |
| `docs/` | documentation |
