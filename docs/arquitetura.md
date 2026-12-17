# Arquitetura

A Lia compila Lisp (dialeto Common Lisp, Lisp-1) para código Julia. O caminho de
uma forma, do texto ao valor:

```
texto ──reader──▶ forma ──compiler──▶ Expr (Julia) ──eval──▶ valor
```

Cada etapa é uma função pura sobre dados da etapa anterior, e cada uma pode ser
chamada sozinha pela API Julia (`using Lia`).

| Etapa    | Arquivo          | Entrada → saída                  | API principal |
|----------|------------------|----------------------------------|---------------|
| Reader   | `src/reader.jl`  | texto → formas (dados)           | `read_string`, `read_all`, `read_form` |
| Compiler | `src/compiler.jl`| forma → `Expr` do Julia, direto  | `compile_form`, `eval_form`, `eval_string`, `macroexpand_form` |
| Loader   | `src/loader.jl`  | texto/arquivo → valor, uma forma de topo por vez | `load_string`, `load_file`, `find_source` |

## Reader

Lê texto Lisp e devolve **formas**: `Symbol`, `Vector`, `Dict`, `Expr` e valores
comuns do Julia. Não há estruturas de dados próprias. Veja [reader.md](reader.md).

## Compiler

Converte a forma num `Expr` do Julia, sem árvore intermediária: formas
especiais, macros (`defmacro`) e símbolos (kebab→snake) são tratados num passo
só. O `let` do Julia dá o escopo léxico, e o nome do usuário vai direto para o
código gerado; só as temporárias do compilador usam `gensym`. Como a linguagem é
Lisp-1, uma função é uma variável comum e não há `funcall`. `mapv` e `map` com
`'vector` viram broadcasting do Julia. Veja [compiler.md](compiler.md).

O estado da compilação fica num `CEnv` (`new_env()`): um módulo Julia mais as
macros e os globais definidos nele. Erros de forma inválida são `CompileError`.

## Loader e eval

O loader lê, compila e avalia **uma forma de topo por vez**. É por causa do
*World Age* do Julia: um `defun` ou `defmacro` só existe para o código compilado
depois de avaliado. `eval_string` faz o mesmo sobre texto. `compile_form`
para no `Expr`. Veja [repl.md](repl.md).

## Runtime

| Arquivo | Papel |
|---------|-------|
| `src/data.jl` | `print_str`, que imprime uma forma de modo que releia igual |
| `src/core.jl` | o core científico (módulo `Prelude`): funções sobre `Vector`/`Matrix`/`Dict`, veja [core.md](core.md) |
| `src/loader.jl` | `load_file`, `load_string` (uma forma de topo por vez), `find_source` (`.lisp`) |
| `src/repl.jl` | REPL (Tab LaTeX), `main` (usado por `bin/lia`) |

**Estruturas de dados.** São as do Julia: `Vector`, `Matrix`, `Dict`, mutáveis e
contíguas, sem `cons` nem sequências preguiçosas. As funções do core devolvem
coleções novas e calculadas na hora, e o Julia especializa o código no tipo.

**Core.** `new_env` importa o `Prelude` no módulo do ambiente (`import_core!`),
com os nomes em snake_case. Para acrescentar uma função, escreva-a em Julia em
`src/core.jl` e exporte-a em `core_names`.

## Testes

`julia --project -e 'using Pkg; Pkg.test()'` roda tudo. Há um arquivo de testes
por componente (`reader_test.jl`, `compiler_test.jl`, `core_test.jl`...) e um
`*_edge_test.jl` com os casos de borda. `test/programs/` tem programas `.lisp` de
exemplo, cada um com a saída esperada em `.out`.
