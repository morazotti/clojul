using Clojul

@testset "emitter edge" begin
    S = Sym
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

    @testset "recur em posições aninhadas" begin
        # loop em tail de fn com recur próprio, depois do recur da fn
        @test evp("""((fn [n] (if (< n 3) (recur (inc n))
                                (loop [j 0] (if (< j 4) (recur (inc j)) [n j])))) 0)""") == vector(3, 4)
        # loop em tail de loop externo: recur interno e externo
        @test evp("""(loop [i 0]
                       (if (< i 2)
                         (recur (inc i))
                         (loop [j 0] (if (< j 3) (recur (inc j)) [i j]))))""") == vector(2, 3)
        # loop não-tail em fn com recur (alvo da fn)
        @test evp("""((fn [i acc] (if (< i 3)
                                    (recur (inc i) (+ acc (loop [j 0] (if (< j 2) (recur (inc j)) j))))
                                    acc)) 0 0)""") == 6
        # três níveis de loop
        @test evp("""(loop [a 0 s 0]
                       (if (< a 2)
                         (recur (inc a)
                                (+ s (loop [b 0 t 0]
                                       (if (< b 2)
                                         (recur (inc b) (+ t (loop [c 0] (if (< c 2) (recur (inc c)) c))))
                                         t))))
                         s))""") == 8
        # recur em let dentro de let dentro de do
        @test evp("(loop [i 0] (do (let [a i] (let [b (inc a)] (if (< b 5) (recur b) b)))))") == 5
        # recur sem args em loop []: laço que termina por estado via def? -> apenas sem recur
        @test ev("(loop [] (if nil (recur) :ok))") == keyword("ok")
        # recur numa fn interna não afeta o loop externo
        @test evp("""(loop [i 0] (if (< i 2) (recur (inc i))
                        ((fn [n] (if (< n 5) (recur (inc n)) [i n])) 0)))""") == vector(2, 5)
    end

    @testset "recur com multi-aridade e varargs" begin
        @test evp("""((fn f ([n] (f n 0))
                           ([n acc] (if (< n 1) acc (recur (- n 1) (+ acc n))))) 4)""") == 10
        @test evp("""((fn ([n] (if (< n 5) (recur (inc n)) n))
                         ([a b] :two)) 0)""") == 5
        @test print_str(evp("((fn [& xs] xs) 1 2)")) == "(1 2)"
        # recur em varargs passa a lista como último arg
        @test print_str(evp("""((fn [n & r] (if (< n 2) (recur (inc n) (list n)) [n r])) 0 :a)""")) == "[2 (1)]"
        # recur de varargs com nil
        @test print_str(evp("((fn [n & r] (if (< n 1) (recur (inc n) nil) [n r])) 0)")) == "[1 nil]"
    end

    @testset "closures" begin
        # closure em fn com recur captura o valor da iteração
        fs = evp("""((fn [i acc] (if (< i 3) (recur (inc i) (fn [] [i acc])) acc)) 0 nil)""")
        @test nth(fs(), 0) == 2
        @test nth(nth(fs(), 1)(), 0) == 1
        # closures acumuladas em let dentro de loop
        r = evp("""(loop [i 0 acc nil]
                     (if (< i 3) (let [j (inc i)] (recur j (fn [] [j acc]))) acc))""")
        @test nth(r(), 0) == 3
        # closure sobre variável de let externo e param
        @test evp("(((fn [a] (let [b (inc a)] (fn [c] [a b c]))) 1) 3)") == vector(1, 2, 3)
        # fn nomeada multi-aridade chamando outra aridade
        @test evp("""((fn f ([] (f 1)) ([a] (f a 2)) ([a b] [a b])))""") == vector(1, 2)
    end

    @testset "sombreamento e nomes" begin
        # local sombreia global
        @test evp("(let [inc 10] inc)") == 10
        @test evp("(let [inc (fn [x] x)] (inc 5))") == 5
        # loop init vê o binding externo de mesmo nome
        @test evp("(let [i 5] (loop [i (inc i)] i))") == 6
        # let com mesmo nome repetido
        @test ev("(let [a 1 a [a]] a)") == vector(1)
        # nomes com caracteres especiais
        @test ev("(let [a-b? 1 c! 2 *d* 3 e->f 4] [a-b? c! *d* e->f])") == vector(1, 2, 3, 4)
        # nome de local que parece tmp do emitter
        @test ev("(let [rest 1 res 2] [rest res])") == vector(1, 2)
        # parâmetro de fn com mesmo nome do nome da fn
        @test ev("((fn f [f] f) 3)") == 3
    end

    @testset "valores e constantes" begin
        @test print_str(ev("'[1 (2 3) {:a #{4}}]")) == "[1 (2 3) {:a #{4}}]"
        @test ev("\\a") == 'a'
        @test ev("1.5") == 1.5
        @test ev("true") === true && ev("false") === false
        @test ev("'()") == read_string("()")
        @test print_str(ev("[nil false]")) == "[nil false]"
        @test print_str(ev("{[1] :a}")) == "{[1] :a}"
        @test ev("(if [] 1 2)") == 1
        @test ev("(if (if nil 1) 1 2)") == 2
        @test ev("(if (do nil false) 1 2)") == 2
    end

    @testset "def" begin
        m = Clojul.new_namespace(); env = Env()
        @test ev("(def z)"; m=m, env=env) == S("z")
        @test ev("(def w (let [a 1] (def inner a) inner))"; m=m, env=env) == S("w")
        @test ev("w"; m=m, env=env) == 1 && ev("inner"; m=m, env=env) == 1
        # redefinir
        ev("(def x 1)"; m=m, env=env); ev("(def x 2)"; m=m, env=env)
        @test ev("x"; m=m, env=env) == 2
        # def em tail de fn/loop devolve o Sym
        @test ev("((fn [] (def q 1)))"; m=m, env=env) == S("q")
        @test ev("(loop [] (def r 1))"; m=m, env=env) == S("r")
        # global usado dentro de fn definido depois
        ev("(def g (fn [] 1))"; m=m, env=env)
        @test ev("((fn [] (g)))"; m=m, env=env) == 1
    end

    @testset "erros de runtime" begin
        @test_throws MethodError ev("((fn [a] a))")
        @test_throws MethodError ev("((fn [a] a) 1 2)")
        @test_throws MethodError ev("((fn ([a] a) ([a b] a)) 1 2 3)")
        @test_throws MethodError ev("((fn [a & r] a))")
    end

    @testset "emissão" begin
        # emit devolve Expr
        @test Clojul.emit(analyze(read_string("(if 1 2 3)"), Env())) isa Expr
        # loops aninhados sem recur não explodem o tamanho do código
        src = "1"
        for _ in 1:14
            src = "(loop [x 0] $src)"
        end
        t = @elapsed @test ev(src) == 1
        @test t < 5
        # fns aninhadas com recur em cada nível
        src = "1"
        for _ in 1:10
            src = "((fn [i] (if (< i 1) (recur (inc i)) $src)) 0)"
        end
        @test evp(src) == 1
    end

    @testset "estresse" begin
        @test evp("(loop [i 0 a 0 b 1] (if (< i 1000000) (recur (inc i) b (+ a 0)) a))") == 0
        @test evp("""((fn f ([n] (f n 0))
                          ([n acc] (if (< n 1) acc (recur (- n 1) (+ acc 1))))) 1000000)""") == 1_000_000
        # loop interno com 1e5 iterações dentro de loop externo
        @test evp("""(loop [i 0 s 0] (if (< i 10)
                       (recur (inc i) (+ s (loop [j 0] (if (< j 100000) (recur (inc j)) j)))) s))""") == 1_000_000
    end
end
