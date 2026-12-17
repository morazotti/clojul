# Reader e modelo de dados

O reader lê texto Lisp (dialeto Common Lisp, Lisp-1) e devolve **formas**: valores
e `Expr` do Julia comuns, sem tipos próprios de estrutura de dados. Não há listas,
vetores ou mapas persistentes.

> Estado: na migração para Common Lisp só o reader e o modelo de dados estão
> ativos. O analyzer, o emitter, o core e o REPL ainda são os da versão Clojure e
> não são carregados por `using Clojul` até as próximas etapas.

```julia
using Clojul

read_string("(+ 1 2)")     # a primeira forma do texto
read_all("1 2 3")          # todas as formas, num vetor
print_str(x)               # imprime uma forma no modelo de dados (relê igual)
```

`read_string` lê uma forma; `read_all` lê todas; `read_form` lê de um leitor com
posição. Erros de leitura (`ReaderError`) trazem linha e coluna. Os leitores
distinguem maiúsculas de minúsculas e aceitam Unicode em símbolos e strings.

## O que cada sintaxe vira

| Texto | Resultado |
|-------|-----------|
| `foo`, `a-b!`, `α`, `+`, `.+` | `Symbol` (o nome é mantido, inclusive `-`) |
| `:alpha` | `QuoteNode(:alpha)`; ao avaliar, o `Symbol` `:alpha` |
| `Plot:plot` | `Expr(:., :Plot, QuoteNode(:plot))`; `A:B:c` aninha |
| `x::T` | `(:: x T)`; `::T` vira `(:: T)`; `::` sozinho é um símbolo |
| `(f a b)` | `Expr(:list, :f, :a, :b)`; `()` é `Expr(:list)` |
| `#(1 2 3)` | `Vector{Any}` |
| `#2A((1 2) (3 4))` | `Array{Any,2}`, linha por linha; as linhas podem ser listas ou `#( )` |
| `{:k 1 "a" 2}` | `Dict{Any,Any}`; as chaves são lidas como formas (`:k` vira `QuoteNode`) |
| `#c(1 2)` | `Complex` |
| `#xFF`, `#b101`, `#o17` | inteiros em base 16, 2 e 8 |
| `#\a`, `#\Space` | `Char` |
| `#'f` | `f` (Lisp-1: `#'f` é o mesmo que `f`) |
| `nil`, `true`, `false` | `nothing`, `true`, `false` |
| `"texto"` | `String` |
| `@time`, `@inbounds` | símbolo comum; o reader não interpreta macros do Julia |

Não existem `[ ]`: use `#( )` para vetores; `[` e `]` dão `ReaderError`.

### Quote e quasiquote

| Texto | Forma |
|-------|-------|
| `'x` | `Expr(:quote, x)` |
| `` `x `` | `Expr(:quasiquote, x)` |
| `,x` | `Expr(:unquote, x)` |
| `,@x` | `Expr(:unquote_splice, x)` |

A vírgula **não** é espaço em branco.

### Números

Inteiros viram `Int` (ou `BigInt` se não couberem); `1.5`, `.5`, `1e3` viram
`Float64`; `1.5f0` vira `Float32`. Um valor fora do alcance (`1e400`) é um
`ReaderError`. Um token que parece número mas não é (`1+`, `1e`) é lido como
símbolo.

### Caracteres

`#\a` lê um caractere. Os nomes (sem distinguir maiúsculas) são `Space`,
`Newline`, `Tab`, `Return`, `Page`, `Rubout` e `Nul`; `#\uXXXX` lê pelo código.

### Strings

Escapes aceitos: `\n`, `\t`, `\r`, `\0`, `\"`, `\\` e `\uXXXX`.

### Comentários

`;` vai até o fim da linha. `#| ... |#` é um comentário de bloco e pode ser
aninhado.

### Não existe

Dispatch `#` só os acima. `#{}`, `#_`, `#?`, `#(` como função anônima, `^`, o `@` de deref,
`~` e `~@` do Clojure não existem; `#+`, `#-`, `#.` e `#p` ficam fora da v1. Todos
dão `ReaderError`.

## kebab-case e snake_case

O reader mantém `-` nos nomes (`meu-nome` é o símbolo `Symbol("meu-nome")`).
Quem gera código Julia converte com `kebab_to_snake`, que troca `-` por `_` só
entre caracteres alfanuméricos:

```julia
kebab_to_snake(Symbol("meu-nome"))   # :meu_nome
```

Prefira kebab-case no Lisp e evite `snake_case`.
