# Architecture

clojul compiles Clojure to Julia code. The path of a form, from text to value:

```
texto ──reader──▶ forma ──analyzer──▶ AST ──emitter──▶ Expr (Julia) ──eval──▶ valor
```

Each stage is a pure function over the data of the previous stage, and each can
be called on its own through the Julia API (`using Clojul`).

| Stage    | File             | Input → output                   | Main API |
|----------|------------------|----------------------------------|----------|
| Reader   | `src/reader.jl`  | text → forms (data)              | `read_string`, `read_all`, `read_form` |
| Analyzer | `src/analyzer.jl`| form → node tree (AST)           | `analyze`, `macroexpand` |
| Emitter  | `src/emitter.jl` | AST → Julia `Expr`               | `emit`, `eval_form` |

## Reader

Reads Clojure text and returns **forms**: the language's own data
(`src/data.jl`): `PList`, `PVector`, `PMap`, `PSet`, `Sym`, `Keyword`, plus
numbers, strings, chars, `nil` (`nothing`) and Julia booleans.

```julia
julia> read_string("(+ 1 [2 3])")
(+ 1 [2 3])
```

Reader sugar becomes ordinary forms: `'x` → `(quote x)`, `` `x `` →
`(syntax-quote x)`, `~x` → `(clojure.core/unquote x)`, and `#_` discards the
next form. Read errors (`ReaderError`) carry the line and column. Because code
is also data, the reader's output is also the macros' input.

## Analyzer

Turns the form into a tree of nodes (`Const`, `LocalRef`, `VarRef`, `Def`,
`If`, `Do`, `Let`, `Loop`, `Recur`, `Fn`, `Invoke`, and vector, map and set
nodes). This is where:

- **special forms** are recognized (`def`, `fn`, `let`, `if`, `do`, `quote`,
  `loop`, `recur`, `defmacro`, `syntax-quote`);
- **macros** are expanded (a macro is a function called at compile time with
  the unevaluated forms; a local with the same name shadows it);
- **symbols are resolved**: local, global (a `def` var) or an unresolved-symbol
  error;
- `recur` is checked: it is only valid in tail position and with the target's
  arity.

The analysis state lives in an `Env`: the defined globals, the locals in scope,
the namespace's macros and the namespace name (used by syntax-quote to qualify
symbols). Errors are `AnalyzerError`.

## Emitter

Converts the AST into a Julia `Expr`, ready for `eval`; it does not generate
text.

- `def` becomes an assignment to a global of the namespace's module.
- `fn` becomes a Julia function, one definition per arity; `& rest` becomes
  varargs.
- `loop`/`recur` become a `while true` with mutable variables, so `recur` does
  not consume stack. Each iteration rebinds the names, and closures capture the
  value from their iteration.
- `if` uses Clojure truthiness: only `nil` and `false` are falsy.
- Runtime values and functions are interpolated directly into the `Expr`.

## Namespaces and eval

`src/namespace.jl` ties the stages together. Each namespace is a **Julia
module** (without `Base`) plus its `Env`. When creating a namespace, clojul
installs the native functions in it and compiles `src/core.cljl`. `eval_string`
runs the full path in the current namespace; `compile_string` stops at the
`Expr` (it returns a vector, one element per form read).

## Runtime

| File | Role |
|------|------|
| `src/data.jl` | persistent data structures and `print_str` |
| `src/core.jl` | native `clojure.core` functions (`first`, `conj`, `assoc`...) |
| `src/fastpaths.jl` | native, type-stable `range`, `map`, `filter`, `reduce`, `into`, `count` |
| `src/core.cljl` | the rest of `clojure.core`, in Clojure (`defn`, `when`, `cond`, `->`...) |
| `src/repl.jl` | REPL, `run_file` and `main` (used by `bin/clojul`) |

**Data structures.** Immutable through copy on write: each operation returns a
new collection. Access goes through functions (`conj`, `assoc`, `get`...), so
the representation can later become a persistent tree without changing the rest.

**Fast paths.** `(range n)` allocates no elements, and `map`/`filter` return
lazy objects without cells; `reduce`, `into` and `count` walk everything in a
single loop, which Julia specializes on the type of the source and the
function. This is where the speed comes from (`bench/`). The price: the result
is not memoized, so iterating it twice reruns the function.

**core.cljl.** It only uses what is already defined above it, in file order. To
add a derived function, write it in Clojure there; only move to Julia what
needs performance or access to the runtime.

## Tests

`julia --project -e 'using Pkg; Pkg.test()'` runs everything. There is one test
file per component (`reader_test.jl`, `analyzer_test.jl`, `emitter_test.jl`...)
and an `*_edge_test.jl` with the edge cases.
