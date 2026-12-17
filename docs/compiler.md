# Compilador

O compilador converte uma forma lida pelo [reader](reader.md) num `Expr` do Julia,
direto, sem árvore intermediária. A linguagem é Lisp-1 (funções e variáveis
no mesmo espaço de nomes, sem `funcall`) com escopo léxico, o do Julia.

> Estado: na migração para Common Lisp só o reader, o modelo de dados e o
> compilador estão ativos. Não há ainda biblioteca de funções (`list`, `mapcar`...),
> loader nem REPL: os exemplos abaixo usam funções do Julia
> (`tuple`, `push!`, `+`...). Fora do escopo: escopo dinâmico, restarts, `values`.

```julia
using Clojul

env = new_env()                          # módulo novo, sem macros nem globais
eval_string("(defun dobro (x) (* 2 x)) (dobro 21)", env)   # => 42
eval_form(read_string("(+ 1 2)"), env)   # avalia uma forma
compile_form(read_string("(+ 1 2)"), env)  # só o Expr: :(1 + 2)
macroexpand_form(form, env)              # expande a macro de topo da forma
```

`eval_string` avalia as formas **uma por vez**, na ordem: um `defmacro` ou
`defun` precisa estar avaliado antes de a forma seguinte ser compilada. Use o
mesmo `env` entre as chamadas para manter definições. Erros de forma inválida
são `CompileError`.

## Nomes

- kebab-case vira snake_case no Julia: `meu-nome` é `meu_nome`.
- O nome do usuário é mantido no código gerado (sem sufixo `#N`); o `let` do Julia
  dá o escopo léxico, então o sombreamento funciona:
  `(let ((x 1)) (let ((x 2)) x))` dá `2`.
- `a.b.c` é acesso qualificado (`a.b.c` no Julia); `Mod:nome` também.
- `=`, `/=`, `eq`, `eql`, `equal` e `expt` viram `==`, `!=`, `===`, `===`, `==` e `^`.
- `t` é `true` e `nil` é `nothing`.
- Só `nil` e `false` são falsos; qualquer outro valor (inclusive `0`) é verdadeiro.
- Símbolos que começam com `@` são macros do Julia: `(@time (f x))` chama `@time`.
- `(:k mapa)` e `(:k mapa padrão)` buscam a chave em um `Dict`:
  `(:b {:a 1} 0)` dá `0`.
- `#(...)` e `#nA(...)` viram vetor e matriz; `{...}` vira `Dict`.

## Formas

| Forma | O que faz |
|-------|-----------|
| `(quote x)` / `'x` | devolve `x` sem avaliar |
| `(if teste então [senão])` | condicional |
| `(progn f...)` | avalia em ordem, devolve a última |
| `(when teste f...)`, `(unless teste f...)` | `if` sem senão, com corpo |
| `(and ...)`, `(or ...)`, `(not x)` | lógicos; `and`/`or` devolvem o valor, não só `t`/`nil` |
| `(cond (teste f...)... (t f...))` | vários testes; `(cond (x))` devolve o valor de `x` |
| `(let ((x 1) (y 2)) f...)` | bindings **em paralelo**: um init não vê os nomes do mesmo `let` |
| `(let* ((x 1) (y (+ x 1))) f...)` | bindings em sequência |
| `(lambda (params) f...)` | função anônima |
| `(defun nome (params) [doc] f...)` | define função global |
| `(defmacro nome (params) [doc] f...)` | define macro (veja abaixo) |
| `(defvar nome [valor])` | global; só define se ainda não existir |
| `(defparameter nome [valor])` | global; sempre redefine |
| `(setf lugar valor ...)`, `(setq ...)` | atribui, aceita vários pares |
| `(dotimes (i n) f...)` | repete com `i` de `0` a `n-1` |
| `(dolist (x seq) f...)` | itera sobre `seq`; `nil` é a lista vazia |
| `(apply f a b seq)` | chama `f` com os argumentos e o conteúdo de `seq` |
| `(make-hash-table)` | `Dict()` |
| `(gethash chave tabela [padrão])` | `get(tabela, chave, padrão)`; sem padrão, `nil` |
| `(-> x (f a) g)` | `(g (f x a))`: `x` entra como primeiro argumento |
| `(->> x (f a) g)` | `(g (f a x))`: `x` entra como último argumento |

`let`, `lambda`, `dotimes` e `dolist` criam uma variável nova a cada iteração ou
chamada: um `lambda` criado dentro de um laço captura o valor daquela iteração,
não uma variável compartilhada.

### Lista de parâmetros

```clojure
(defun f (a &optional (b 10) &rest r) (tuple a b r))
(f 1)           ;=> (1, 10, ())
(f 1 2 3 4)     ;=> (1, 2, (3, 4))

(defun g (&key (b 2)) b)
(g)             ;=> 2
```

- `&optional (nome padrão)`; sem padrão, o valor é `nil`.
- `&rest nome` deve ser o último parâmetro, e só pode haver um.
- `&key` vira argumento nomeado do Julia: do lado Lisp ainda não há como passar
  `:b 5`; chamando de Julia, `g(b=5)`.
- `(x::T)` declara tipo: `(defun f ((:: x Int)) x)` (ou `x::Int` já lido pelo reader).
- Nome de parâmetro repetido ou `&rest` mal posto é `CompileError`.

### setf

Os lugares aceitos:

```clojure
(setf x 10)                          ; variável
(setf (aref v 2) 9)                  ; v[2] = 9
(setf (gethash :a tabela) 1)         ; tabela[:a] = 1
(setf Mod:campo 3)                   ; campo qualificado
```

Os índices de `aref` são os do Julia, a partir de 1. Um `setf` de dentro de
`defun`, `let` ou `lambda` num global declarado por `defvar`/`defparameter`
atribui ao global:

```clojure
(defvar n 1)
(defun bump () (setf n (+ n 1)))
(bump) n         ;=> 2
```

## Broadcasting

`mapv` e `(map 'vector ...)` aplicam uma função elemento a elemento, com a
sintaxe de ponto do Julia:

```clojure
(mapv + #(1 2 3) #(10 20 30))        ;=> [11, 22, 33]    (+).(a, b)
(mapv sin x)                         ; sin.(x)
(map 'vector f a b)                  ; f.(a, b), o mesmo que (mapv f a b)
(mapv + #(1 2 3) 1)                  ;=> [2, 3, 4]       escalar se estende
(mapv + #(1 2) (mapv * #(3 4) #(5 6)))   ;=> [16, 26]
```

- A função pode ser um operador, uma função do Julia, um local ou um `lambda`:
  `(mapv (lambda (x) (* x x)) #(1 2 3))`. `=` e `/=` valem como `==` e `!=`.
- Chamadas aninhadas fundem num só laço, como no Julia.
- Funciona com matrizes: `(mapv + #2A((1 2) (3 4)) 1)` dá `[2 3; 4 5]`.
- Tamanhos incompatíveis dão `DimensionMismatch`, do Julia.
- Só escalares não dão erro: `(mapv + 1 2)` é `3`.
- `(map f coll)`, sem `'vector`, continua sendo o `map` do Julia. Outro tipo de
  resultado, como `(map 'list ...)`, é `CompileError`; também `(mapv f)` sem
  coleção.

## Macros

`defmacro` define uma função chamada na compilação com as formas **não
avaliadas**; o que ela devolve é compilado no lugar da chamada.

```clojure
(defmacro unless2 (c a b) `(if ,c ,b ,a))
(unless2 false 1 2)    ;=> 1
```

- Quasiquote: `` ` `` com `,` (insere o valor) e `,@` (insere os elementos de
  uma lista; `nil` não insere nada). Quasiquotes aninhados são aceitos.
- **Macros não são higiênicas**, como em Common Lisp: o compilador não renomeia
  nada. Para uma variável temporária dentro da macro, use `gensym`.
- Um local com o mesmo nome sombreia a macro.
- O corpo da macro roda na hora da definição. Erros dentro dele só aparecem ao
  expandir.
- `macroexpand_form(forma, env)` expande a macro de topo até não ser mais uma
  chamada de macro.
- Chamar a macro com número errado de argumentos é `CompileError`.

## Limitações conhecidas

- `(let ((t 1)) t)` ignora o binding de `t`: `t` é sempre `true`.
- `(+)` sem argumentos falha: o Julia não tem `+()`.
- `,@` aceita um valor que não é lista (`,@5` vira o elemento `5`).
- `(map)` sem argumentos vaza o `MethodError` do Julia em vez de `CompileError`.
