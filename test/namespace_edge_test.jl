using Clojul

@testset "namespace edge" begin
    @testset "persistência e redefinição" begin
        reset_namespaces!()
        @test eval_string("(def a 1)") == Sym("a")
        @test eval_string("(def a 2) a") == 2
        eval_string("(def g (fn [] a))")
        eval_string("(def a 99)")
        @test eval_string("(g)") == 99                  # fn lê a var atual
        @test eval_string("(def v [1 2]) v") == vector(1, 2)
        @test eval_string("(let [a 5] a)") == 5         # let sombreia a var
        @test eval_string("a") == 99
    end

    @testset "multi-forma e valor da última" begin
        reset_namespaces!()
        @test eval_string("1 2 3") == 3
        @test eval_string("(def p 1) (def q (+ p 1)) (+ p q)") == 3
        @test eval_string("nil") === nothing
        @test eval_string("false") === false
        @test eval_string("; só comentário") === nothing
        @test eval_string("(println \"oi\")") === nothing
        @test eval_string("(str \"a\" 1 nil :k)") isa AbstractString
    end

    @testset "builtins" begin
        reset_namespaces!()
        @test eval_string("(+)") == 0
        @test eval_string("(*)") == 1
        @test eval_string("(- 5)") == -5
        @test eval_string("(- 10 1 2)") == 7
        @test eval_string("(< 1 2 3)") === true
        @test eval_string("(< 1 3 2)") === false
        @test eval_string("(= 1 1 1)") === true
        @test eval_string("(not nil)") === true
        @test eval_string("(not 0)") === false
        @test eval_string("(inc 1)") == 2 && eval_string("(dec 1)") == 0
        @test eval_string("(list 1 2)") == list(1, 2)
        @test eval_string("(vector 1 2)") == vector(1, 2)
    end

    @testset "isolamento entre namespaces" begin
        reset_namespaces!()
        eval_string("(def x 1)")
        eval_string("(in-ns 'a)")
        @test_throws AnalyzerError eval_string("x")
        eval_string("(def x 2)")
        eval_string("(in-ns 'b)")
        eval_string("(def x 3)")
        @test eval_string("x") == 3
        eval_string("(in-ns 'a)")
        @test eval_string("x") == 2
        eval_string("(in-ns 'user)")
        @test eval_string("x") == 1
        @test find_ns(Sym("nao-existe")) === nothing
        # builtins presentes em namespace novo
        eval_string("(in-ns 'novo)")
        @test eval_string("(+ 1 1)") == 2
    end

    @testset "in-ns/ns no meio da string e erros" begin
        reset_namespaces!()
        @test eval_string("(def x 1) (in-ns 'k) (def x 2) x") == 2
        @test current_ns().name == Sym("k")
        @test eval_string("(ns user) x") == 1
        @test eval_string("(ns m (:require [a :as b]) (:use c)) (def z 7) z") == 7
        # (in-ns foo) sem quote é aceito como se tivesse quote (leniente; Clojure avaliaria foo)
        @test eval_string("(in-ns foo)") == Sym("foo")
    end

    @testset "erros não corrompem o estado" begin
        reset_namespaces!()
        @test_throws AnalyzerError eval_string("indefinido")
        @test_throws AnalyzerError eval_string("(if)")
        @test eval_string("(def ok 1) ok") == 1
        @test_throws Exception eval_string("(+ 1")        # leitura incompleta
        @test eval_string("ok") == 1
        @test_throws AnalyzerError eval_string("(in-ns 1)")
        @test_throws AnalyzerError eval_string("(ns 1)")
    end

    @testset "compile_string" begin
        reset_namespaces!()
        @test compile_string("") == Expr[]
        @test length(compile_string("(in-ns 'zz) (+ 1 1)")) == 1   # in-ns é pulado
        @test current_ns().name == Sym("user")             # não troca de namespace
        @test_throws AnalyzerError compile_string("naoexiste")
        # literais (não-lista) também viram Expr; hoje compile_string("1") dá MethodError
        @test compile_string("1 :k \"s\"") isa Vector{Expr}
        # limitação conhecida: def em compile_string registra o nome sem criar o valor,
        # então avaliar depois dá UndefVarError (e não AnalyzerError)
        compile_string("(def y 5)")
        @test_throws UndefVarError eval_string("y")
    end

    @testset "recursão e estresse" begin
        reset_namespaces!()
        eval_string("(def fib (fn [n] (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2))))))")
        @test eval_string("(fib 15)") == 610
        @test eval_string("(loop [i 0 s 0] (if (< i 1000000) (recur (inc i) (+ s i)) s))") == sum(0:999999)
        @test eval_string("((fn [n acc] (if (= n 0) acc (recur (dec n) (+ acc 1)))) 1000000 0)") == 1000000
        for i in 1:50
            reset_namespaces!()
            eval_string("(def x $i)")
            @test eval_string("x") == i
        end
    end
    reset_namespaces!()
end
