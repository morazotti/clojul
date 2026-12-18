# Type stability of user code: declarations give Julia a concrete type.
using Test
using Lia

@testset "declarations: type stability" begin
    env = Lia.new_env()
    ev(src) = Lia.eval_string(src, env)

    @testset "declare on parameters" begin
        ev("(defun dbl (x) (declare (fixnum x)) (* 2 x))")
        f = ev("dbl")
        @test @inferred(f(4)) === 8
        @test Base.return_types(f, (Int,))[1] === Int
        ev("(defun addf (x y) (declare (double-float x y)) (+ x y))")
        g = ev("addf")
        @test @inferred(g(1.0, 2.0)) === 3.0
    end

    @testset "ftype types the return" begin
        ev("(declaim (ftype (function (fixnum) double-float) half))")
        ev("(defun half (n) (/ n 2.0))")
        h = ev("half")
        @test @inferred(h(3)) === 1.5
        @test Base.return_types(h, (Int,))[1] === Float64
    end

    @testset "the and local declare" begin
        ev("(defun th (x) (declare (fixnum x)) (the fixnum (+ x 1)))")
        t = ev("th")
        @test @inferred(t(1)) === 2
        ev("(defun loc (x) (let ((y 1)) (declare (fixnum y)) (+ x y)))")
        l = ev("loc")
        @test @inferred(l(2)) === 3
    end

    @testset "with safety 0 it is still inferred" begin
        e2 = Lia.new_env()
        Lia.eval_string("(declaim (optimize (safety 0)))", e2)
        Lia.eval_string("(defun s (x) (declare (fixnum x)) (the fixnum (* x x)))", e2)
        s = Lia.eval_string("s", e2)
        @test @inferred(s(3)) === 9
    end

    @testset "without declaration infers from the argument" begin
        ev("(defun plain (x) (* 2 x))")
        p = ev("plain")
        @test @inferred(p(2)) === 4
        @test @inferred(p(2.0)) === 4.0
    end

    @testset "runtime errors" begin
        f = ev("dbl")
        @test_throws MethodError f("a")
        @test_throws TypeError ev("(the fixnum 3.5)")
        @test_throws TypeError ev("(let ((x 1.5)) (the fixnum x))")
    end
end
