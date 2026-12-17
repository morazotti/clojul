# Macros

Macros são funções chamadas em tempo de compilação. Elas recebem as formas
**não avaliadas** e devolvem a forma que será compilada no lugar da chamada.
Como em Common Lisp, **não são higiênicas**: o compilador não renomeia nada.

## defmacro

```lisp
(defmacro unless2 (c a b) `(if ,c ,b ,a))

(unless2 false 1 2)   ;=> 1
(unless2 true 1 2)    ;=> 2
```

Forma: `(defmacro nome (params) [doc] corpo...)`. A lista de parâmetros aceita
`&optional` e `&rest`:

```lisp
(defmacro my-unless (c &rest body) `(if ,c nil (progn ,@body)))
```

- Os argumentos chegam como dados (listas, símbolos, números...), sem avaliar.
- Uma macro pode usar outra macro, e pode ser usada dentro de `lambda` e `let`.
- Um local com o mesmo nome sombreia a macro.
- O corpo da macro roda na hora da definição; erros dentro dele só aparecem ao
  expandir.
- Chamar a macro com número errado de argumentos é `CompileError`.
- Uma macro precisa estar **avaliada antes** da forma que a usa. O loader e o
  REPL avaliam uma forma de topo por vez, então no mesmo arquivo isso já vale.

## Quasiquote

O quasiquote (`` ` ``) monta formas como um modelo. Dentro dele:

| Sintaxe | Efeito |
|---------|--------|
| `,x`    | insere o valor de `x` |
| `,@xs`  | insere os elementos de `xs` (splicing); `nil` não insere nada |

```lisp
(defmacro my-do (&rest body) `(progn ,@body))
(my-do 1 2 3)                   ;=> 3
```

Quasiquotes aninhados são aceitos. A vírgula **não** é espaço em branco.

## gensym: macros sem captura

Como a expansão não é higiênica, uma variável temporária da macro pode capturar
uma variável do usuário. `(gensym)` e `(gensym "prefixo")` geram um símbolo
único para evitar isso:

```lisp
(defmacro swap (a b)
  (let ((tmp (gensym "tmp")))
    `(let ((,tmp ,a)) (setf ,a ,b) (setf ,b ,tmp))))

(let ((x 1) (y 2))
  (swap x y)            ; sem gensym, um usuário com uma variável `tmp` quebraria
  (tuple x y))          ;=> (2, 1)
```

## Expandir uma macro

Não há `macroexpand` do lado Lisp. Pela API Julia:

```julia
using Lia
env = new_env()
eval_string("(defmacro unless2 (c a b) `(if ,c ,b ,a))", env)
macroexpand_form(read_string("(unless2 a b c)"), env)   # a forma (if a c b)
```

`macroexpand_form(forma, env)` expande a macro de topo da forma até a cabeça
deixar de ser uma macro. `compile_form` mostra o `Expr` final.

## Limitações

- `,@` aceita um valor que não é lista (`,@5` vira o elemento `5`) em vez de
  dar erro.
- As macros são por ambiente (`new_env`); não há namespaces nem símbolos
  qualificados de macro.
