using Lia

@testset "namespace and eval_string" begin
    reset_namespaces!()
    @test eval_string("(def x 1) (+ x 1)") == 2
    @test eval_string("x") == 1                       # def persists across calls
    @test eval_string("(def f (fn [n] (* n 2))) (f x)") == 2
    @test eval_string("") === nothing
    @test eval_string("(loop [i 0] (if (< i 10) (recur (inc i)) i))") == 10
    @test eval_string("(+ 1 2 3)") == 6

    @testset "in-ns and ns" begin
        @test eval_string("(in-ns 'foo)") == Sym("foo")
        @test current_ns().name == Sym("foo")
        @test_throws AnalyzerError eval_string("x")   # x belongs to user
        @test eval_string("(def x 10) x") == 10
        @test eval_string("(ns user) x") == 1
        @test eval_string("(ns foo (:require [a :as b])) x") == 10
        @test find_ns(Sym("foo")) !== nothing
    end

    @testset "compile_string" begin
        reset_namespaces!()
        exprs = compile_string("(def y 5) (+ y 1)")
        @test length(exprs) == 2 && all(e -> e isa Expr, exprs)
        @test Core.eval(current_ns().mod, exprs[1]) == Sym("y")
        @test Core.eval(current_ns().mod, exprs[2]) == 6
    end

    reset_namespaces!()
end
