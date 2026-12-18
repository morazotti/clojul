# Architecture

Lia compiles Lisp (Common Lisp dialect, Lisp-1) to Julia code. The path of a
form, from text to value:

```
text ──reader──▶ form ──compiler──▶ Expr (Julia) ──eval──▶ value
```

Each stage is a pure function over the data of the previous stage, and each can
be called on its own through the Julia API (`using Lia`).

| Stage    | File             | Input → output                   | Main API |
|----------|------------------|----------------------------------|----------|
| Reader   | `src/reader.jl`  | text → forms (data)              | `read_string`, `read_all`, `read_form` |
| Compiler | `src/compiler.jl`| form → Julia `Expr`, directly    | `compile_form`, `eval_form`, `eval_string`, `macroexpand_form` |
| Loader   | `src/loader.jl`  | text/file → value, one top-level form at a time | `load_string`, `load_file`, `find_source` |

## Reader

Reads Lisp text and returns **forms**: `Symbol`, `Vector`, `Dict`, `Expr` and
ordinary Julia values. There are no data structures of its own. See
[reader.md](reader.md).

## Compiler

Converts the form into a Julia `Expr`, with no intermediate tree: special forms,
macros (`defmacro`) and symbols (kebab→snake) are handled in a single pass.
Julia's `let` provides lexical scope, and the user's name goes straight into the
generated code; only the compiler's temporaries use `gensym`. Since the language
is Lisp-1, a function is an ordinary variable and there is no `funcall`. `mapv`
and `map` with `'vector` become Julia broadcasting. See
[compiler.md](compiler.md).

The compilation state lives in a `CEnv` (`new_env()`): a Julia module plus the
macros and globals defined in it. Invalid-form errors are `CompileError`.

## Loader and eval

The loader reads, compiles and evaluates **one top-level form at a time**. This
is because of Julia's *World Age*: a `defun` or `defmacro` only exists for code
compiled after it has been evaluated. `eval_string` does the same over text.
`compile_form` stops at the `Expr`. See [repl.md](repl.md).

## Runtime

| File | Role |
|------|------|
| `src/data.jl` | `print_str`, which prints a form so that it reads back the same |
| `src/core.jl` | the scientific core (module `Prelude`): functions over `Vector`/`Matrix`/`Dict`, see [core.md](core.md) |
| `src/loader.jl` | `load_file`, `load_string` (one top-level form at a time), `find_source` (`.lisp`) |
| `src/repl.jl` | REPL (LaTeX Tab), `main` (used by `bin/lia`) |
| `src/loop.jl` | the `loop` macro, see [loop.md](loop.md) |
| `src/conditions.jl` | conditions and restarts, see [conditions.md](conditions.md) |
| `src/pkgs.jl` | the `lia--add` family over `Pkg`, see [packages.md](packages.md) |

**Data structures.** They are Julia's: `Vector`, `Matrix`, `Dict`, mutable and
contiguous, with no `cons` or lazy sequences. Core functions return new
collections, computed eagerly, and Julia specializes the code on the type.

**Core.** `new_env` imports `Prelude` into the environment's module
(`import_core!`), with names in snake_case. To add a function, write it in Julia
in `src/core.jl` and export it in `core_names`.

## Tests

`julia --project -e 'using Pkg; Pkg.test()'` runs everything. There is one test
file per component (`reader_test.jl`, `compiler_test.jl`, `core_test.jl`...) and
an `*_edge_test.jl` with the edge cases. `test/programs/` has example `.lisp`
programs, each with its expected output in `.out`.
