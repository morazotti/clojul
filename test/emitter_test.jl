using Clojul

@testset "emitter" begin
    S = Sym
    # cada avaliação usa um namespace novo, com os globais passados
    function ev(src; m=Clojul.new_namespace(), env=Env())
        r = nothing
        for f in read_all(src)
            r = Clojul.eval_form(f, m, env)
        end
        r
    end
    function evp(src)
        m = Clojul.new_namespace()
        fns = ["+" => +, "-" => -, "<" => <, "*" => *, "=" => (a, b) -> a == b,
               "inc" => x -> x + 1, "list" => Clojul.list]
        for (n, f) in fns
            Core.eval(m, Expr(:global, Expr(:(=), Symbol(n), f)))
        end
        ev(src; m=m, env=Env([S(n) for (n, _) in fns]))
    end

    @testset "constantes e coleções" begin
        @test ev("42") == 42 && ev("\"s\"") == "s" && ev("nil") === nothing
        @test ev(":k") == keyword("k")
        @test ev("'(a b)") == read_string("(a b)")
        @test ev("'x") == S("x")
        @test print_str(ev("[1 2 3]")) == "[1 2 3]"
        @test print_str(ev("{1 2}")) == "{1 2}"
        @test print_str(ev("#{1}")) == "#{1}"
        @test print_str(ev("(let [a 1] [a (do 2 3)])")) == "[1 3]"
    end

    @testset "if / do / truthiness" begin
        @test ev("(if true 1 2)") == 1 && ev("(if false 1 2)") == 2
        @test ev("(if nil 1 2)") == 2 && ev("(if 0 1 2)") == 1 && ev("(if \"\" 1 2)") == 1
        @test ev("(if false 1)") === nothing
        @test ev("(do 1 2 3)") == 3 && ev("(do)") === nothing
    end

    @testset "let" begin
        @test ev("(let [a 1 b a] b)") == 1
        @test ev("(let [a 1] (let [a 2] a))") == 2
        @test ev("(let [a 1 x (let [a 2] a)] [a x])") == vector(1, 2)
        @test ev("(let [a 1])") === nothing
        @test evp("(let [a 1 b 2] (+ a b))") == 3
    end

    @testset "def" begin
        m = Clojul.new_namespace(); env = Env()
        @test ev("(def x 10)"; m=m, env=env) == S("x")
        @test ev("x"; m=m, env=env) == 10
        @test ev("(def y \"doc\" [x])"; m=m, env=env) == S("y") && ev("y"; m=m, env=env) == vector(10)
        @test ev("(def f (fn [n] (if n (f nil) :done))) (f 1)"; m=m, env=env) == keyword("done")
    end

    @testset "fn" begin
        @test ev("((fn [x] x) 5)") == 5
        @test ev("((fn [] 7))") == 7
        @test ev("((fn [x y] [y x]) 1 2)") == vector(2, 1)
        @test ev("((fn [x] 1 2 x) 9)") == 9
        # multi-aridade
        @test ev("((fn ([] :zero) ([a] [:one a]) ([a b] [:two a b])) 1 2)") == vector(keyword("two"), 1, 2)
        @test ev("((fn ([] :zero) ([a] a)))") == keyword("zero")
        # varargs
        @test ev("((fn [& xs] xs))") === nothing
        @test print_str(ev("((fn [& xs] xs) 1 2 3)")) == "(1 2 3)"
        @test print_str(ev("((fn [a & xs] [a xs]) 1 2 3)")) == "[1 (2 3)]"
        @test print_str(ev("((fn [a & xs] [a xs]) 1)")) == "[1 nil]"
        @test print_str(ev("((fn ([a] :one) ([a b & r] [a b r])) 1 2 3 4)")) == "[1 2 (3 4)]"
        # closures
        @test ev("(((fn [a] (fn [b] [a b])) 1) 2)") == vector(1, 2)
        @test ev("(let [x 5] ((fn [y] [x y]) 6))") == vector(5, 6)
        # nome próprio (recursão)
        @test evp("((fn fact [n] (if (< n 2) 1 (* n (fact (- n 1))))) 10)") == 3628800
        # sombreamento de parâmetro
        @test ev("((fn [a] (let [a 2] a)) 1)") == 2
    end

    @testset "loop / recur" begin
        @test evp("(loop [i 0] (if (< i 10) (recur (inc i)) i))") == 10
        @test evp("(loop [i 0 acc 0] (if (< i 5) (recur (inc i) (+ acc i)) acc))") == 10
        # recur avalia todos os args antes de atribuir
        @test evp("(loop [a 1 b 2 n 0] (if (= n 0) (recur b a 1) [a b]))") == vector(2, 1)
        @test ev("(loop [] 5)") == 5
        # loop sem recur e com bindings dependentes
        @test ev("(loop [a 1 b a] [a b])") == vector(1, 1)
        # recur em let/do dentro do laço
        @test evp("(loop [i 0] (let [j (inc i)] (do 1 (if (< j 3) (recur j) j))))") == 3
        # recur em fn
        @test evp("((fn [n acc] (if (< n 1) acc (recur (- n 1) (+ acc n)))) 10 0)") == 55
        @test print_str(evp("((fn [n & r] (if (< n 3) (recur (inc n) (list n)) [n r])) 0)")) == "[3 (2)]"
        # loop aninhado
        @test evp("""(loop [i 0 t 0]
                       (if (< i 3)
                         (recur (inc i) (+ t (loop [j 0] (if (< j 4) (recur (inc j)) j))))
                         t))""") == 12
        # loop como valor (não-tail)
        @test evp("(+ 1 (loop [i 0] (if (< i 5) (recur (inc i)) i)))") == 6
        # closures capturam o valor da iteração
        fs = evp("""(loop [i 0 acc nil]
                      (if (< i 3) (recur (inc i) (fn [] [i acc])) acc))""")
        @test nth(fs(), 0) == 2 && nth(nth(fs(), 1)(), 0) == 1
        # sem estouro de pilha
        @test evp("(loop [i 0] (if (< i 1000000) (recur (inc i)) i))") == 1_000_000
        @test evp("((fn [i] (if (< i 1000000) (recur (inc i)) i)) 0)") == 1_000_000
    end
end
