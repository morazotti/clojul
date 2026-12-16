# Macros

Macros são funções chamadas em tempo de compilação. Elas recebem as formas
**não avaliadas** e devolvem a forma que será compilada no lugar da chamada.

## defmacro

```clojure
(defmacro unless [c a b] (list 'if c b a))

(unless false 1 2)   ;=> 1
(unless true 1 2)    ;=> 2
```

Forma: `(defmacro nome [doc] [params] corpo...)`, também com várias aridades e
com `& resto`. O nome deve ser um símbolo simples.

- Os argumentos chegam como dados (listas, símbolos, números...), sem avaliar.
- Uma macro pode usar outra macro, e pode ser usada dentro de `fn` e `let`.
- Um local com o mesmo nome sombreia a macro:
  `(let [unless (fn [a b c] :local)] (unless 1 2 3))` chama o local.
- Macros são **por namespace**: uma macro definida em `user` não existe depois
  de `(in-ns 'other)`.

## macroexpand-1 e macroexpand

```clojure
(defmacro unless2 [c a b] (list 'unless c a b))

(macroexpand-1 '(unless2 a b c))  ;=> (unless a b c)
(macroexpand   '(unless2 a b c))  ;=> (if a c b)
(macroexpand '(foo 1))            ;=> (foo 1)   ; não é macro: volta igual
```

`macroexpand-1` expande uma vez; `macroexpand` repete até a cabeça da forma
deixar de ser macro. Formas que não são chamadas de macro voltam como estão.
Dos dois lados da API Julia, `Clojul.macroexpand_1(form, env)` e
`Clojul.macroexpand(form, env)` fazem o mesmo.

## syntax-quote (`` ` ``)

O syntax-quote monta formas como um modelo. Dentro dele:

| Sintaxe | Efeito |
|---------|--------|
| `~x`    | insere o valor de `x` |
| `~@xs`  | insere os elementos de `xs` (splicing) |
| `x#`    | símbolo gerado, único por syntax-quote |

```clojure
(defmacro my-do [& body] `(do ~@body))
(my-do 1 2 3)                   ;=> 3

`[1 ~(+ 1 1) ~@(list 3 4)]      ;=> [1 2 3 4]
`{:a ~(+ 1 1)}                  ;=> {:a 2}
`#{~(+ 1 1)}                    ;=> #{2}
```

`~` e `~@` funcionam em listas, vetores, sets e mapas. `~@` só vale dentro de
uma sequência (`` `~@(list 1) `` é erro).

### Qualificação de nomes

Símbolos são qualificados com o namespace corrente, e o símbolo qualificado
resolve para a var global:

```clojure
(def helper 1)
(defmacro refh [] `(helper))
(macroexpand-1 '(refh))         ;=> (user/helper)
```

Formas especiais (`if`, `let`, `do`...) e `&` ficam como estão. Um símbolo que
não existe é qualificado com o namespace corrente do mesmo jeito.

### Gensym: macros sem captura

`x#` vira um símbolo único (`x__N__auto__`); todas as ocorrências de `x#` no
mesmo syntax-quote são o mesmo símbolo.

```clojure
(defmacro with-tmp [e] `(let [t# 10] (+ t# ~e)))
(let [t 1] (with-tmp t))        ;=> 11   ; o t do usuário não é capturado
```

`(gensym)` e `(gensym "prefixo")` geram símbolos únicos direto, para uso
manual.

## Limitações

- Macros são por namespace; não são resolvidas por símbolo qualificado
  (`ns/macro`).
- Syntax-quote aninhado não é expandido.
- `&form` e `&env` não existem.
- `~@` aceita um valor que não é sequência (ex.: `` `(1 ~@5) ``) em vez de
  dar erro, como o Clojure daria.
- `~x` fora de syntax-quote dá erro de `clojure.core/unquote`.
- `(macroexpand-1)` sem argumentos, ou de uma macro chamada com aridade
  errada, vaza um `MethodError` do Julia em vez de `AnalyzerError`.
- `compile_string` com `defmacro` executa o corpo da macro na compilação.
