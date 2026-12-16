using Clojul

@testset "macros" begin
    reset_namespaces!()
    ev = eval_string
    @testset "defmacro" begin
        ev("(defmacro unless [c a b] (list 'if c b a))")
        @test ev("(unless false 1 2)") == 1
        @test ev("(unless true 1 2)") == 2
        @test ev("(defmacro twice [x] (list (quote do) x x))") isa Sym
        @test ev("(def n 0) (defmacro m0 [] 42) (m0)") == 42
        # argumentos não são avaliados
        @test ev("(defmacro q [x] (list 'quote x)) (q (a b c))") == list(Sym("a"), Sym("b"), Sym("c"))
        # macro usada dentro de fn e let
        @test ev("(let [x 5] (unless false x 0))") == 5
        @test ev("((fn [y] (unless (< y 0) y (- y))) -3)") == 3
        # macro que usa macro
        ev("(defmacro unless2 [c a b] (list 'unless c a b))")
        @test ev("(unless2 true 1 2)") == 2
        # local sombreia macro
        @test ev("(let [unless (fn [a b c] :local)] (unless 1 2 3))") == keyword("local")
    end
    @testset "macroexpand" begin
        @test ev("(macroexpand-1 '(unless2 a b c))") == list(Sym("unless"), Sym("a"), Sym("b"), Sym("c"))
        @test ev("(macroexpand '(unless2 a b c))") == list(Sym("if"), Sym("a"), Sym("c"), Sym("b"))
        @test ev("(macroexpand '(foo 1))") == list(Sym("foo"), 1)
        @test ev("(macroexpand 5)") == 5
    end
    @testset "syntax-quote" begin
        ev("(defmacro sq1 [x] `(if ~x 1 2))")
        @test ev("(macroexpand-1 '(sq1 true))") == list(Sym("if"), true, 1, 2)
        @test ev("(sq1 false)") == 2
        ev("(defmacro my-do [& body] `(do ~@body))")
        @test ev("(my-do 1 2 3)") == 3
        @test ev("(macroexpand-1 '(my-do 1 2))") == list(Sym("do"), 1, 2)
        ev("(def helper 1) (defmacro refh [] `(helper))")
        @test ev("(macroexpand-1 '(refh))") == list(Sym("user", "helper"))
        @test ev("(defmacro addn [n] `(+ ~n 1)) (addn 4)") == 5      # + qualificado resolve
        @test ev("`[1 ~(+ 1 1) ~@(list 3 4)]") == vector(1, 2, 3, 4)
        @test ev("`{:a ~(+ 1 1)}") == hashmap(keyword("a"), 2)
        @test ev("`#{~(+ 1 1)}") == hashset(2)
        @test ev("`(a ~@nil b)") == list(Sym("user", "a"), Sym("user", "b"))
        @test ev("`5") == 5 && ev("`:k") == keyword("k") && ev("`()") == list()
        @test_throws AnalyzerError ev("`~@(list 1)")
    end
    @testset "gensym sem captura" begin
        ev("(defmacro swap! [a b] `(let [t# ~a] (def ~a ~b) (def ~b t#)))")
        ex = ev("(macroexpand-1 '(swap! t u))")
        tsym = ex.items[2].items[1]
        @test tsym.name != "t" && endswith(tsym.name, "__auto__")
        @test ex.items[2].items[2] == Sym("t")                       # a não capturado
        @test ex.items[4].items[3] == tsym                           # mesmo t# reutilizado
        ev("(defmacro two [] `(let [x# 1 y# 2] [x# y#]))")
        ex = ev("(macroexpand-1 '(two))")
        @test ex.items[2].items[1] != ex.items[2].items[3]
        # sem captura de fato: variável do usuário chamada t
        ev("(defmacro with-tmp [e] `(let [t# 10] (+ t# ~e)))")
        @test ev("(let [t 1] (with-tmp t))") == 11
        @test ev("(gensym)") isa Sym
    end
    @testset "namespaces" begin
        ev("(in-ns 'other)")
        @test_throws AnalyzerError ev("(unless true 1 2)")   # macros são por namespace
        ev("(in-ns 'user)")
    end
    reset_namespaces!()
end
