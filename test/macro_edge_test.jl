using Clojul

@testset "macros: bordas" begin
    reset_namespaces!()
    ev = eval_string
    @testset "defmacro" begin
        @test ev("(defmacro m [x] x) (m 7)") == 7
        # macro recursiva (expansão dentro da expansão)
        @test ev("(defmacro rec [n] (if (= n 0) 0 (list '+ n (list 'rec (- n 1))))) (rec 3)") == 6
        # corpo com let literal gerado
        @test ev("(defmacro nm [] (list 'let ['a 1] 'a)) (nm)") == 1
        # multi-aridade
        ev("(defmacro mm ([] 0) ([a] a))")
        @test ev("(mm)") == 0
        @test ev("(mm 5)") == 5
        # variádica
        ev("(defmacro vr [& xs] (list 'quote xs))")
        @test ev("(vr a b c)") == list(Sym("a"), Sym("b"), Sym("c"))
        @test ev("(vr)") === nothing
        # dentro de loop/recur
        ev("(defmacro idm [x] x)")
        @test ev("(loop [i 0] (if (< i 3) (recur (inc i)) (idm i)))") == 3
        # redefinição substitui
        ev("(defmacro rd [] 1)")
        @test ev("(rd)") == 1
        ev("(defmacro rd [] 2)")
        @test ev("(rd)") == 2
        # formas malformadas
        @test_throws AnalyzerError ev("(defmacro)")
        @test_throws AnalyzerError ev("(defmacro m3)")
    end
    @testset "macroexpand" begin
        ev("(defmacro w [c a] (list 'if c a nil))")
        @test ev("(macroexpand '(w x y))") == list(Sym("if"), Sym("x"), Sym("y"), nothing)
        # macroexpand só expande o topo; macroexpand-1 uma vez
        @test ev("(macroexpand '(w x (w y z)))") == list(Sym("if"), Sym("x"), list(Sym("w"), Sym("y"), Sym("z")), nothing)
        # forma que não é macro / não-lista volta intacta
        @test ev("(macroexpand '[1 2])") == vector(1, 2)
        @test ev("(macroexpand-1 'x)") == Sym("x")
        @test ev("(macroexpand-1 nil)") === nothing
        @test ev("(macroexpand '())") == list()
        # não avalia os argumentos
        @test ev("(macroexpand-1 '(w (boom) (bang)))") == list(Sym("if"), list(Sym("boom")), list(Sym("bang")), nothing)
        # API Julia
        @test isdefined(Clojul, :macroexpand_1) && isdefined(Clojul, :macroexpand)
    end
    @testset "syntax-quote" begin
        @test ev("`(a b)") == list(Sym("user", "a"), Sym("user", "b"))
        @test ev("`(quote x)") == list(Sym("quote"), Sym("user", "x"))
        @test ev("`(if a b)") == list(Sym("if"), Sym("user", "a"), Sym("user", "b"))
        @test ev("`(& x)") == list(Sym("&"), Sym("user", "x"))
        @test ev("`(~@[] ~@[1])") == list(1)
        @test ev("`(~@[] ~@[])") == list()
        @test ev("`(1 ~@[2 3] 4 ~@(list 5))") == list(1, 2, 3, 4, 5)
        @test ev("`[~@[1 2] ~@[3]]") == vector(1, 2, 3)
        @test ev("`(a ~(+ 1 2) b)") == list(Sym("user", "a"), 3, Sym("user", "b"))
        @test ev("`~(+ 1 2)") == 3
        @test ev("`\"s\"") == "s"
        @test ev("`nil") === nothing && ev("`true") === true
        # símbolo já qualificado fica como está
        @test ev("`user/x") == Sym("user", "x")
        @test ev("`foo/bar") == Sym("foo", "bar")
        # unquote de valor local do macro
        ev("(defmacro addk [k] `(+ 1 ~k))")
        @test ev("(addk 10)") == 11
        @test ev("(let [z 2] (addk z))") == 3
        # x# fora de macro: um por syntax-quote, distinto entre syntax-quotes
        a = ev("`x#"); b = ev("`x#")
        @test a isa Sym && a != b
        r = ev("`[x# x# y#]")
        @test r.items[1] == r.items[2] && r.items[1] != r.items[3]
        # gensym dentro de ~ aninhado em fn
        ev("(defmacro mk [] `(fn [v#] (inc v#)))")
        @test ev("((mk) 1)") == 2
    end
    @testset "gensym" begin
        g1 = ev("(gensym)"); g2 = ev("(gensym)")
        @test g1 isa Sym && g1 != g2
        @test startswith(ev("(gensym \"foo\")").name, "foo")
        @test ev("(= (gensym) (gensym))") == false
        # como no Clojure, x# é resolvido uma vez por syntax-quote (não por expansão)
        ev("(defmacro tmp [] `(let [t# 1] t#))")
        e1 = ev("(macroexpand-1 '(tmp))"); e2 = ev("(macroexpand-1 '(tmp))")
        @test e1.items[2].items[1] == e2.items[2].items[1]
        @test e1.items[2].items[1] != Sym("t")
        @test ev("(let [t# 5] (tmp))") == 1
    end
    @testset "macros e namespaces" begin
        ev("(defmacro nsm [] 1)")
        ev("(in-ns 'other2)")
        @test_throws Exception ev("(nsm)")
        ev("(defmacro nsm [] 2)")
        @test ev("(nsm)") == 2
        ev("(in-ns 'user)")
        @test ev("(nsm)") == 1
    end
    @testset "compile_string com macro" begin
        reset_namespaces!()
        ev("(defmacro cm [x] (list 'inc x))")
        @test compile_string("(cm 1)") isa Vector{Expr}
    end
    @testset "limitações conhecidas (comportamento atual)" begin
        # ~@ de não-sequência é aceito (Clojure lançaria erro)
        @test ev("`(1 ~@5)") == list(1, 5)
        # unquote fora de syntax-quote tenta resolver clojure.core/unquote
        @test_throws AnalyzerError ev("~x")
        # aridade errada de macroexpand-1 vaza MethodError do Julia (não AnalyzerError)
        @test_throws MethodError ev("(macroexpand-1)")
        # macro chamada com aridade errada vaza MethodError em macroexpand-1
        ev("(defmacro w1 [c] c)")
        @test_throws MethodError ev("(macroexpand-1 '(w1))")
    end
    reset_namespaces!()
end
