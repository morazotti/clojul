# Arquitetura

O clojul compila Clojure para código Julia. O caminho de uma forma, do texto
ao valor:

```
texto ──reader──▶ forma ──compiler──▶ Expr (Julia) ──eval──▶ valor
```

Cada etapa é uma função pura sobre dados da etapa anterior, e cada uma pode ser
chamada sozinha pela API Julia (`using Clojul`).

| Etapa    | Arquivo          | Entrada → saída                  | API principal |
|----------|------------------|----------------------------------|---------------|
| Reader   | `src/reader.jl`  | texto → formas (dados)           | `read_string`, `read_all`, `read_form` |
| Compiler | `src/compiler.jl`| forma → `Expr` do Julia, direto  | `compile_form`, `eval_form`, `eval_string`, `macroexpand_form` |

## Reader

Lê texto Lisp e devolve **formas**: `Symbol`, `Vector`, `Dict`, `Expr` e valores
comuns do Julia. Veja [reader.md](reader.md).

## Compiler

Converte a forma num `Expr` do Julia, sem árvore intermediária: formas
especiais, macros (`defmacro`) e símbolos (kebab→snake) são tratados num passo
só. O `let` do Julia dá o escopo léxico; só as temporárias do compilador usam
`gensym`. Veja [compiler.md](compiler.md).

> A descrição abaixo das demais etapas ainda é a da versão Clojure, em migração
> para Common Lisp. As seções Analyzer e Emitter foram substituídas pelo Compiler.

## Analyzer (versão Clojure, removido)

Transforma a forma numa árvore de nós (`Const`, `LocalRef`, `VarRef`, `Def`,
`If`, `Do`, `Let`, `Loop`, `Recur`, `Fn`, `Invoke`, e nós de vetor, mapa e set).
É aqui que:

- as **formas especiais** são reconhecidas (`def`, `fn`, `let`, `if`, `do`,
  `quote`, `loop`, `recur`, `defmacro`, `syntax-quote`);
- as **macros** são expandidas (uma macro é uma função chamada na compilação com
  as formas não avaliadas; um local com o mesmo nome a sombreia);
- os **símbolos são resolvidos**: local, global (var de `def`) ou erro de símbolo
  não resolvido;
- `recur` é verificado: só vale em posição de cauda e com a aridade do alvo.

O estado da análise fica num `Env`: os globais definidos, os locais em escopo,
as macros do namespace e o nome do namespace (usado pelo syntax-quote para
qualificar símbolos). Erros são `AnalyzerError`.

## Emitter

Converte a AST em um `Expr` do Julia, pronto para `eval`; não gera texto.

- `def` vira atribuição a um global do módulo do namespace.
- `fn` vira função Julia, uma definição por aridade; `& resto` vira varargs.
- `loop`/`recur` viram um `while true` com variáveis mutáveis, então `recur`
  não consome pilha. Cada iteração rebinda os nomes, e closures capturam o valor
  da iteração.
- `if` usa a verdade do Clojure: só `nil` e `false` são falsos.
- Valores e funções do runtime são interpolados direto no `Expr`.

## Namespaces e eval

`src/namespace.jl` junta as etapas. Cada namespace é um **módulo Julia** (sem
`Base`) mais o seu `Env`. Ao criar um namespace, o clojul instala nele as
funções nativas e compila `src/core.cljl`. `eval_string` roda o caminho completo
no namespace corrente; `compile_string` para no `Expr` (devolve um vetor, um
elemento por forma lida).

## Runtime

| Arquivo | Papel |
|---------|-------|
| `src/data.jl` | estruturas de dados persistentes e `print_str` |
| `src/core.jl` | o core científico (módulo `Prelude`): funções sobre `Vector`/`Matrix`/`Dict`, veja [core.md](core.md) |
| `src/fastpaths.jl` | `range`, `map`, `filter`, `reduce`, `into`, `count` nativos e tipo-estáveis |
| `src/core.cljl` | o resto de `clojure.core`, em Clojure (`defn`, `when`, `cond`, `->`...) |
| `src/loader.jl` | `load_file`, `load_string` (uma forma de topo por vez), `find_source` (`.lisp`) |
| `src/repl.jl` | REPL (Tab LaTeX), `main` (usado por `bin/clojul`) |

**Estruturas de dados.** Imutáveis por cópia na escrita: cada operação devolve
uma coleção nova. O acesso passa por funções (`conj`, `assoc`, `get`...), então a
representação pode virar uma árvore persistente depois sem mudar o resto.

**Fast paths.** `(range n)` não aloca elementos, e `map`/`filter` devolvem
objetos preguiçosos sem células; `reduce`, `into` e `count` percorrem tudo num
laço só, que o Julia especializa no tipo da fonte e da função. É daí que vem a
velocidade (`bench/`). O preço: o resultado não é memoizado, então iterá-lo duas
vezes reexecuta a função.

**core.cljl.** Só usa o que já foi definido acima dele, na ordem do arquivo. Para
acrescentar uma função derivada, escreva-a em Clojure ali; só vá para Julia o
que precisa de desempenho ou de acesso ao runtime.

## Testes

`julia --project -e 'using Pkg; Pkg.test()'` roda tudo. Há um arquivo de testes
por componente (`reader_test.jl`, `analyzer_test.jl`, `emitter_test.jl`...) e
um `*_edge_test.jl` com os casos de borda.
