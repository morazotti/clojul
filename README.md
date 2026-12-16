# clojul

Clojure on top of the Julia engine, the same way Clojure runs on the JVM and
ClojureScript runs on JS. clojul is a **Clojure-to-Julia compiler**: it reads
Clojure text, converts it into Julia expressions and lets Julia compile and run
them.

> Status: MVP. It covers the core of the language (see [MVP scope](#mvp-scope));
> what is left out is listed right below it.

## File extensions

- `.cljl`: Clojure on Julia (its own extension; it does not clash with clj-kondo, CIDER, clojure-lsp).
- `.cljc`: shared code; use `#?(:cljl ... :default ...)` for branches of its own.
- `.clj`: still accepted, with a warning on the CLI.

Namespace lookup by name: `.cljl`, then `.cljc`, then `.clj` (`Clojul.find_source`).

## Installation

Requirements: [Julia](https://julialang.org/downloads/) (tested with 1.13).
There are no other dependencies, and no JVM.

```
git clone <this repository> clojul
cd clojul
julia --project -e 'using Pkg; Pkg.test()'    # optional: runs the test suite
```

To use `clojul` from any folder, put `bin/` on your `PATH` (or symlink
`bin/clojul`):

```
export PATH="$PWD/bin:$PATH"
```

The first run compiles the package and takes a few seconds.

## Usage

```
bin/clojul                 # REPL (multi-line input, history in ~/.clojul_history, *1 *2 *3 *e)
bin/clojul arquivo.cljl     # runs the file (errors: arquivo:linha[:coluna])
bin/clojul -e '(+ 1 2)'    # evaluates an expression
bin/clojul -i arquivo.cljl  # runs the file and enters the REPL
```

Exit with `:quit`, `(exit)` or Ctrl-D. For line editing with the arrow keys,
use `rlwrap bin/clojul`. Details in [docs/repl.md](docs/repl.md).

A complete example. Save it as `fatorial.cljl`:

```clojure
(defn fatorial [n]
  (loop [i n acc 1]
    (if (< i 2)
      acc
      (recur (dec i) (* acc i)))))

(println (fatorial 10))
(println (->> (range 10) (filter even?) (reduce +)))
```

```
$ bin/clojul fatorial.cljll
3628800
20
```

In the REPL:

```
user=> (defn dobro [x] (* 2 x))
dobro
user=> (dobro 21)
42
user=> (mapv dobro [1 2 3])
[2 4 6]
```

### Using it as a Julia library

```julia
using Clojul
eval_string("(+ 1 2)")              # => 3
read_string("(+ 1 2)")              # => the form (+ 1 2), as data
compile_string("(+ 1 2)")           # => the generated Julia code (a vector of Expr)
```

`eval_string` and `compile_string` work in the current namespace (`user`).

## MVP scope

In:

- **Reader** for Clojure/EDN: lists, vectors, maps, sets, keywords, symbols,
  numbers, strings, chars, `'`, `` ` ``, `~`, `~@`, `#_`, metadata.
- Persistent **data structures** (copy on write): list, vector, map, set,
  keyword, symbol.
- **Special forms**: `def`, `fn` (multiple arities and `& rest`), `let`, `if`,
  `do`, `quote`, `loop`/`recur`.
- **Macros**: `defmacro`, `macroexpand(-1)`, syntax-quote with `gensym`
  (see [docs/macros.md](docs/macros.md)).
- **Minimal clojure.core**: `defn`, `when`, `cond`, `->`, `->>`, `and`, `or`,
  `map`, `filter`, `reduce`, `into`, `range`, `take`, `group-by`, `assoc-in`,
  `update`... The native part is in Julia; the rest is written in Clojure
  (`src/core.cljl`) and compiled by clojul itself.
- Simple **namespaces**: `ns`, `in-ns`, one Julia module per namespace.
- **REPL** and command line.

Out of the MVP (today these give an unresolved-symbol or compilation error):

- Java/Julia interop (`.method`, `Class/member`);
- protocols and multimethods (`defprotocol`, `defmulti`, `defrecord`);
- STM and mutable state (`atom`, `ref`, `agent`);
- `try`/`catch`/`throw`;
- destructuring in `let`/`fn` (`[a b]`, `{:keys [...]}`);
- full namespaces (`require`, `:refer`, `:as`, qualified symbols from other
  namespaces);
- full lazy sequences: `map`/`filter` return lazy objects that are **not
  memoized** (iterating twice reruns the function).

## Documentation

- [docs/arquitetura.md](docs/arquitetura.md): the reader → analyzer → emitter path.
- [docs/repl.md](docs/repl.md): REPL and command line.
- [docs/macros.md](docs/macros.md): `defmacro`, `macroexpand` and syntax-quote.

## Repository layout

| Path | Contents |
|------|----------|
| `src/` | the compiler and the runtime (see the architecture) |
| `src/core.cljl` | `clojure.core` written in Clojure |
| `bin/clojul` | the executable |
| `test/` | tests (`Pkg.test()`) |
| `bench/` | benchmarks |
| `docs/` | documentation |
