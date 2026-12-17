# Core científico

O core é o módulo `Prelude` (`src/core.jl`): funções em Julia sobre `Vector`,
`Matrix` e `Dict` nativos, com nomes de Common Lisp. Não há `cons` nem sequências
preguiçosas: toda função de sequência recebe um vetor (ou `nil`, a sequência
vazia) e devolve um vetor novo, contíguo e calculado na hora. Substitui
`core.cljl`, `core.jl` e `fastpaths.jl` da base Clojure.

`new_env` importa o core no módulo de cada ambiente (`import_core!`), então
`(mapcar ...)`, `(reduce ...)` etc. já existem em `eval_string`. Nomes kebab-case
viram snake_case: `remove-if` é `remove_if`.

Convenções:

- Índices a partir de 1, como em `aref` e `(setf (aref v i) x)`.
  `(subseq v início [fim])` inclui o fim.
- Predicados do usuário valem pela regra do dialeto: só `nil` e `false` são falsos.
- `sort` e `reverse` devolvem cópia; o argumento não muda.
- As funções do Julia continuam valendo: `+ - * /`, `sum`, `maximum`, `cumsum`,
  `reshape`, `zeros`, `rand`... (operadores do Julia, sem checagem de overflow nem
  racionais).

## Funções

| Grupo | Nomes |
|-------|-------|
| Sequências | `vector length null first second third last rest butlast elt aref subseq copy-seq reverse append concatenate coerce` |
| Ordem superior | `mapcar mapc mapcan filter remove remove-if remove-if-not remove-duplicates position position-if find find-if count-if member some every notany notevery reduce sort stable-sort` |
| Funções | `identity constantly complement compose` |
| Predicados | `atom listp vectorp arrayp numberp integerp rationalp floatp realp complexp stringp characterp symbolp functionp hash-table-p zerop plusp minusp evenp oddp` |
| Números | `1+ 1- ceiling truncate signum random` |
| Arrays | `make-array array-dimensions array-dimension array-rank array-total-size vector-push-extend iota linspace eye` |
| Hash tables | `hash-table-count hash-table-keys hash-table-values remhash clrhash maphash` |
| Saída | `format princ prin1 terpri write-line pr-str` |
| Álgebra linear | `dot cross norm det inv tr diag diagm kron eigvals eigen svd qr lu` |
| Estatística | `mean median std var cor cov` |
| Formas (macros) | `list` e os de sequência (`first rest append length`) também aceitam listas de formas |

```clojure
(reduce + (mapcar (lambda (x) (* x x)) (iota 5)) :initial-value 10)   ;=> 40
(sort #(3 1 2) >)                          ;=> [3, 2, 1]
(make-array #(2 3) :initial-element 1.0)   ;=> matriz 2×3
(dot #(1 2 3) #(4 5 6))                    ;=> 32
(format nil "~a = ~s~%" "x" "y")           ;=> "x = \"y\"\n"
```

- `reduce` aceita `:initial-value` e `:from-end`; sem valor inicial e com
  sequência vazia chama `(f)` (com `+`, é erro: o Julia não tem `+()`).
- `make-array` sem `:initial-element` dá zeros (`Float64`, ou `:element-type`).
- `format` entende `~a ~s ~d ~f ~% ~~`; destino `t` imprime, `nil` devolve a string.
- `list` constrói uma forma (para macros). Para dados, use `vector` ou `#(...)`.

## Casos que surpreendem

- `(reduce + nil)` é erro (`MethodError`): sem valor inicial, a sequência vazia
  chama `(+)`. Passe `:initial-value`.
- `(linspace 0 1 1)` lança o `ArgumentError` do Julia (os extremos diferem): com
  um só ponto, use `n >= 2`.
- `remove-duplicates` compara com `isequal` do Julia, não com `eql`. Um literal
  `#(1 1.0)` já é um vetor `Float64`, e o resultado é `[1.0]`.
- Índices fora dos limites (`elt`, `aref`, `subseq`) lançam o erro do Julia.
- `mapcar`, `some` e `every` com sequências de tamanhos diferentes param na menor.

## Limitação

O core é um módulo único compartilhado. `(defun first (x) ...)` com a mesma
assinatura de uma função do core substitui o método para todos os ambientes;
definir outra aridade só acrescenta um método.

## Broadcasting

`mapv` e `map` com `'vector` (issue `oou.3`) ficam fora do core.
