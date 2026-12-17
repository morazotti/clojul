# clojul
![a](logo.webp)
Clojure sobre o motor de Julia, da mesma maneira que Clojure roda na JVM e
ClojureScript roda sobre JS. O clojul é um **compilador de Clojure para código
Julia**: lê o texto Clojure, converte em expressões Julia e deixa o Julia
compilá-las e executá-las.

> Estado: MVP. Cobre o núcleo da linguagem (veja [Escopo do MVP](#escopo-do-mvp));
> o que fica de fora está listado logo abaixo.

## Extensões de arquivo

- `.lisp`: código-fonte (Lisp sobre Julia).
- `.cljc`: código compartilhado; use `#?(:cljl ... :default ...)` para ramos próprios.
- `.clj`: ainda aceito, com aviso na CLI.

Busca por nome de namespace: `.lisp` (`Clojul.find_source`).

## Instalação

Requisitos: [Julia](https://julialang.org/downloads/) (testado com a 1.13).
Não há outras dependências, nem JVM.

```
git clone <este repositório> clojul
cd clojul
julia --project -e 'using Pkg; Pkg.test()'    # opcional: roda a suíte de testes
```

Para usar `clojul` de qualquer pasta, ponha `bin/` no `PATH` (ou faça um link
simbólico de `bin/clojul`):

```
export PATH="$PWD/bin:$PATH"
```

A primeira execução compila o pacote e demora alguns segundos.

## Uso

```
bin/clojul                 # REPL (entrada multi-linha, histórico em ~/.clojul_history, *1 *2 *3 *e)
bin/clojul arquivo.lisp    # executa o arquivo (erros: arquivo:linha[:coluna])
bin/clojul -e '(+ 1 2)'    # avalia uma expressão
bin/clojul -i arquivo.lisp # executa e entra no REPL
```

Sai com `:quit`, `(exit)` ou Ctrl-D. Em terminal o REPL já traz edição de
linha (setas, histórico, Ctrl-A/E/R), sem `rlwrap`, e `\alpha<TAB>` vira `α`. Detalhes em [docs/repl.md](docs/repl.md).

Um exemplo completo. Salve como `fatorial.lisp`:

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
$ bin/clojul fatorial.lisp
3628800
20
```

No REPL:

```
user=> (defn dobro [x] (* 2 x))
dobro
user=> (dobro 21)
42
user=> (mapv dobro [1 2 3])
[2 4 6]
```

### Usando como biblioteca Julia

```julia
using Clojul
eval_string("(+ 1 2)")              # => 3
read_string("(+ 1 2)")              # => a forma (+ 1 2), como dado
compile_string("(+ 1 2)")           # => o código Julia gerado (um vetor de Expr)
```

`eval_string` e `compile_string` trabalham no namespace corrente (`user`).

## Escopo do MVP

Dentro:

- **Reader** de Clojure/EDN: listas, vetores, mapas, sets, keywords, símbolos,
  números, strings, chars, `'`, `` ` ``, `~`, `~@`, `#_`, metadados.
- **Estruturas de dados** persistentes (cópia na escrita): list, vector, map,
  set, keyword, symbol.
- **Formas especiais**: `def`, `fn` (várias aridades e `& resto`), `let`, `if`,
  `do`, `quote`, `loop`/`recur`.
- **Macros**: `defmacro`, `macroexpand(-1)`, syntax-quote com `gensym`
  (veja [docs/macros.md](docs/macros.md)).
- **clojure.core mínimo**: `defn`, `when`, `cond`, `->`, `->>`, `and`, `or`,
  `map`, `filter`, `reduce`, `into`, `range`, `take`, `group-by`, `assoc-in`,
  `update`... A parte nativa está em Julia; o resto é escrito em Clojure
  (`src/core.cljl`) e compilado pelo próprio clojul.
- **Namespaces** simples: `ns`, `in-ns`, um módulo Julia por namespace.
- **REPL** e linha de comando.

Fica fora do MVP (hoje dá erro de símbolo não resolvido ou de compilação):

- interop com Java/Julia (`.metodo`, `Classe/membro`);
- protocolos e multimethods (`defprotocol`, `defmulti`, `defrecord`);
- STM e estado mutável (`atom`, `ref`, `agent`);
- `try`/`catch`/`throw`;
- destructuring em `let`/`fn` (`[a b]`, `{:keys [...]}`);
- namespaces completos (`require`, `:refer`, `:as`, símbolos qualificados de
  outros namespaces);
- sequências preguiçosas completas: `map`/`filter` devolvem objetos preguiçosos
  **não memoizados** (iterar duas vezes reexecuta a função).

## Documentação

- [docs/arquitetura.md](docs/arquitetura.md): o caminho reader → compiler.
- [docs/core.md](docs/core.md): funções do core científico (Vector/Matrix).
- [docs/compiler.md](docs/compiler.md): formas, `defun`, `let`, `setf`, macros (Common Lisp).
- [docs/reader.md](docs/reader.md): reader e modelo de dados (Common Lisp).
- [docs/repl.md](docs/repl.md): REPL e linha de comando.
- [docs/macros.md](docs/macros.md): `defmacro`, `macroexpand` e syntax-quote.

## Estrutura do repositório

| Caminho | Conteúdo |
|---------|----------|
| `src/` | o compilador e o runtime (veja a arquitetura) |
| `src/core.cljl` | `clojure.core` escrito em Clojure |
| `bin/clojul` | o executável |
| `test/` | testes (`Pkg.test()`) |
| `test/programs/` | programas de exemplo em Common Lisp (`.lisp`), cada um com a saída esperada (`.out`); rodam com `load_file` |
| `bench/` | benchmarks |
| `docs/` | documentação |
