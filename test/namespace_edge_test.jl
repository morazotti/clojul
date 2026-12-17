using Lia

@testset "namespace edge" begin
    @testset "persistence and redefinition" begin
        reset_namespaces!()
        @test eval_string("(def a 1)") == Sym("a")
        @test eval_string("(def a 2) a") == 2
        eval_string("(def g (fn [] a))")
        eval_string("(def a 99)")
        @test eval_string("(g)") == 99                  # fn reads the current var
        @test eval_string("(def v [1 2]) v") == vector(1, 2)
        @test eval_string("(let [a 5] a)") == 5         # let shadows the var
        @test eval_string("a") == 99
    end

    @testset "multi-form and value of the last" begin
        reset_namespaces!()
        @test eval_string("1 2 3") == 3
        @test eval_string("(def p 1) (def q (+ p 1)) (+ p q)") == 3
        @test eval_string("nil") === nothing
        @test eval_string("false") === false
        @test eval_string("; comment only") === nothing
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

    @testset "isolation between namespaces" begin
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
        # builtins present in a new namespace
        eval_string("(in-ns 'novo)")
        @test eval_string("(+ 1 1)") == 2
    end

    @testset "in-ns/ns in the middle of the string, and errors" begin
        reset_namespaces!()
        @test eval_string("(def x 1) (in-ns 'k) (def x 2) x") == 2
        @test current_ns().name == Sym("k")
        @test eval_string("(ns user) x") == 1
        @test eval_string("(ns m (:require [a :as b]) (:use c)) (def z 7) z") == 7
        # (in-ns foo) without quote is accepted as if quoted (lenient; Clojure would evaluate foo)
        @test eval_string("(in-ns foo)") == Sym("foo")
    end

    @testset "errors do not corrupt the state" begin
        reset_namespaces!()
        @test_throws AnalyzerError eval_string("indefinido")
        @test_throws AnalyzerError eval_string("(if)")
        @test eval_string("(def ok 1) ok") == 1
        @test_throws Exception eval_string("(+ 1")        # incomplete read
        @test eval_string("ok") == 1
        @test_throws AnalyzerError eval_string("(in-ns 1)")
        @test_throws AnalyzerError eval_string("(ns 1)")
    end

    @testset "compile_string" begin
        reset_namespaces!()
        @test compile_string("") == Expr[]
        @test length(compile_string("(in-ns 'zz) (+ 1 1)")) == 1   # in-ns is skipped
        @test current_ns().name == Sym("user")             # does not switch namespace
        @test_throws AnalyzerError compile_string("naoexiste")
        # literals (non-list) also become Expr; today compile_string("1") gives MethodError
        @test compile_string("1 :k \"s\"") isa Vector{Expr}
        # known limitation: def in compile_string registers the name without creating the value,
        # so evaluating afterwards gives UndefVarError (not AnalyzerError)
        compile_string("(def y 5)")
        @test_throws UndefVarError eval_string("y")
    end

    @testset "recursion and stress" begin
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
