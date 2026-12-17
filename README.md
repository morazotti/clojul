# Lia
![a](assets/logo.webp)
Um dialeto de **Common Lisp pragmático** sobre o motor de Julia, pensado para
programação científica. A Lia é um **compilador de Lisp para código Julia**: lê o
texto Lisp, converte em expressões Julia e deixa o Julia compilá-las e executá-las.
Não há estruturas de dados próprias: vetores, matrizes e dicionários são os do
Julia, então o código roda na velocidade do Julia e usa as bibliotecas dele.

> Estado: v1 em desenvolvimento. O que fica de fora está em [O que não existe na
> v1](#o-que-não-existe-na-v1).

## Instalação

Requisitos: [Julia](https://julialang.org/downloads/) (testado com a 1.13).
Não há outras dependências.

```
git clone git@github.com:morazotti/lia.jl.git lia
cd lia
julia --project -e 'using Pkg; Pkg.test()'    # opcional: roda a suíte de testes
```

Para usar `lia` de qualquer pasta, ponha `bin/` no `PATH` (ou faça um link
simbólico de `bin/lia`):

```
export PATH="$PWD/bin:$PATH"
```

A primeira execução compila o pacote e demora alguns segundos.

## Uso

```
bin/lia                 # REPL (entrada multi-linha, histórico em ~/.lia_history, *1 *2 *3 *e)
bin/lia arquivo.lisp    # executa o arquivo (erros: arquivo:linha[:coluna])
bin/lia -e '(+ 1 2)'    # avalia uma expressão
bin/lia -i arquivo.lisp # executa e entra no REPL
```

Sai com `:quit`, `(exit)` ou Ctrl-D. Em terminal o REPL já traz edição de
linha (setas, histórico, Ctrl-A/E/R), sem `rlwrap`, e `\alpha<TAB>` vira `α`.
Detalhes em [docs/repl.md](docs/repl.md).

Um exemplo. Salve como `ciencia.lisp`:

```lisp
(defvar *x* #(1.0 2.0 3.0 4.0))
(defparameter *y* (mapv * 2 *x*))        ; broadcasting: 2 .* x
(format t "~a~%" (dot *x* *y*))          ; 60.0
(format t "~a~%" (mean *y*))             ; 5.0

(defun normaliza (v) (mapv / v (norm v)))
(format t "~a~%" (normaliza #(3.0 4.0))) ; #(0.6 0.8)

(let ((m #2A((1.0 2.0) (3.0 4.0))))
  (setf (aref m 1 1) 10.0)               ; índices do Julia, a partir de 1
  (format t "~a~%" (det m)))
```

Há mais programas em `test/programs/`, cada um com a saída esperada.

No REPL:

```
lia> (defun dobro (x) (* 2 x))
dobro
lia> (dobro 21)
42
lia> (mapv dobro #(1 2 3))
#(2 4 6)
```

### Usando como biblioteca Julia

```julia
using Lia
env = new_env()
eval_string("(+ 1 2)", env)         # => 3
read_string("(+ 1 2)")              # => a forma (+ 1 2), como dado
compile_form(read_string("(+ 1 2)"), env)   # => o Expr gerado: :(1 + 2)
load_file("programa.lisp", env)     # roda um arquivo, uma forma de topo por vez
```

## O dialeto

### Lisp-1, com as variáveis do Julia

A Lia é **Lisp-1**: funções e variáveis vivem no mesmo espaço de nomes, como em
Scheme e em Julia. Não há `funcall` nem `(function f)`: uma função é um valor
comum e se passa e se chama pelo nome.

```lisp
(defun aplica (f x) (f x))
(aplica sin 0.0)          ; sem funcall, sem #'
```

O motivo: o Julia é Lisp-1, e cada nome Lisp vira diretamente uma variável
Julia, com o escopo léxico do `let` do Julia. Um Lisp-2 exigiria uma segunda
tabela de nomes sem correspondência no código gerado. Por compatibilidade com
fontes de Common Lisp, `#'f` é aceito e lido como `f`.

### kebab-case vira snake_case

O Lisp escreve nomes em **kebab-case**; ao gerar o código Julia, o `-` entre
caracteres alfanuméricos vira `_`. Assim `meu-nome` é a variável Julia
`meu_nome`, e `remove-if` é a função `remove_if`.

**Escreva em kebab-case e evite `snake_case` no Lisp.** `meu_nome` e `meu-nome`
dão a mesma variável Julia e colidem; só o kebab-case é o estilo do dialeto.

### Reader

O reader é case-sensitive e aceita Unicode (`α`, `x₁`), `!` e operadores com
ponto (`.+`) em símbolos.

| Texto | Resultado |
|-------|-----------|
| `:alpha` | o `Symbol` `:alpha` |
| `Plot:plot` | `Plot.plot` (acesso qualificado a módulo) |
| `x::T` | anotação de tipo |
| `@time`, `@inbounds` | macros do Julia, sem interpretar |
| `#(1 2 3)` | `Vector` |
| `#2A((1 2) (3 4))` | `Matrix` |
| `{:k 1}` | `Dict` |
| `#c(1 2)` | `Complex` |
| `#xFF` `#b101` `#o17` | inteiros em base 16, 2 e 8 |
| `#\a` | `Char` |
| `#'f` | `f` |
| `#\| ... \|#` | comentário de bloco |

Não há `[ ]`: vetores são `#( )`. Os dispatch `#` e as macros de leitura do
Clojure (`#{}`, `#_`, `#?`, `#()` como função anônima, `^`, `@`, `~`, `~@`) não
existem. Detalhes em [docs/reader.md](docs/reader.md).

### Formas

`defun`, `defmacro`, `defvar`, `defparameter`, `let`, `let*`, `lambda`, `if`,
`cond`, `when`, `unless`, `and`, `or`, `progn`, `dotimes`, `dolist`, `apply`,
`->` e `->>`. Só `nil` e `false` são falsos (o `0` é verdadeiro). A lista de
parâmetros aceita `&optional`, `&rest` e `&key`.

**`setf` pragmático**: atribui a variáveis, a índices de array e a entradas de
dicionário, e vira `=` ou `setindex!` do Julia.

```lisp
(setf x 10)
(setf (aref v 2) 9)
(setf (gethash :a tabela) 1)
```

`(make-hash-table)` e `gethash` são o `Dict` e o `get` do Julia, e `(:k mapa
[padrão])` busca uma chave. Veja [docs/compiler.md](docs/compiler.md).

### Broadcasting

`mapv` (ou `map` com `'vector`) aplica uma função elemento a elemento com a
sintaxe de ponto do Julia, com fusão de laços e semântica do Julia (inclusive o
`DimensionMismatch` para tamanhos incompatíveis):

```lisp
(mapv + #(1 2 3) #(10 20 30))     ; (+).(a, b)  => #(11 22 33)
(mapv sin x)                      ; sin.(x)
(mapv * m 2)                      ; funciona com matrizes; o escalar se estende
```

### Core científico

Funções de Common Lisp sobre `Vector`, `Matrix` e `Dict` nativos: `mapcar`,
`reduce`, `remove-if`, `sort`, `subseq`, `iota`, `linspace`, `make-array`,
`format`, e álgebra linear e estatística (`dot`, `det`, `inv`, `eigen`, `mean`,
`std`...). Não há `cons` nem sequências preguiçosas: uma função de sequência
devolve um vetor novo, calculado na hora. As funções do Julia (`sum`, `zeros`,
`rand`...) continuam valendo. Veja [docs/core.md](docs/core.md).

### Macros

`defmacro` com quasiquote (`` ` ``, `,`, `,@`) e `gensym`, **não higiênicas**,
como em Common Lisp. Veja [docs/macros.md](docs/macros.md).

## O que não existe na v1

- escopo dinâmico real (`defvar` cria um global comum, não uma variável especial);
- condition system e restarts (`handler-case`, `restart-case`...);
- `values` e múltiplos valores de retorno;
- `define-setf-expander` e `setf` estendido pelo usuário;
- reader macros do usuário;
- os dispatch `#+`, `#-`, `#.` e `#p`;
- `cons`, listas encadeadas e sequências preguiçosas (use vetores);
- estruturas de dados persistentes, namespaces e `require` do Clojure.

## Documentação

- [docs/arquitetura.md](docs/arquitetura.md): o caminho reader → compiler → eval.
- [docs/reader.md](docs/reader.md): reader e modelo de dados.
- [docs/compiler.md](docs/compiler.md): formas, `defun`, `let`, `setf`, broadcasting, macros.
- [docs/core.md](docs/core.md): funções do core científico (Vector/Matrix).
- [docs/macros.md](docs/macros.md): `defmacro`, quasiquote e `gensym`.
- [docs/repl.md](docs/repl.md): loader, REPL e linha de comando.

## Estrutura do repositório

| Caminho | Conteúdo |
|---------|----------|
| `src/` | o reader, o compilador, o core, o loader e o REPL |
| `bin/lia` | o executável |
| `test/` | testes (`Pkg.test()`) |
| `test/programs/` | programas de exemplo (`.lisp`), cada um com a saída esperada (`.out`); rodam com `load_file` |
| `docs/` | documentação |
