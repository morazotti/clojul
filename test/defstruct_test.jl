using Test
using Lia

@testset "defstruct" begin
    mk() = Lia.new_env()
    ev(env, s) = Lia.eval_string(s, env)

    @testset "construtor, acessores e predicado" begin
        env = mk()
        ev(env, "(defstruct ponto (x 0.0 :type double-float) y)")
        @test ev(env, "(ponto-x (make-ponto :x 1.5 :y 2))") == 1.5
        @test ev(env, "(ponto-y (make-ponto :x 1.5 :y 2))") == 2
        @test ev(env, "(ponto-x (make-ponto))") === 0.0
        @test ev(env, "(ponto-y (make-ponto))") === nothing
        @test ev(env, "(ponto-p (make-ponto))") === true
        @test ev(env, "(ponto-p 3)") === false
    end

    @testset "tipos dos campos" begin
        env = mk()
        ev(env, "(defstruct ponto (x 0.0 :type double-float) y)")
        @test_throws MethodError ev(env, "(make-ponto :x \"a\")")
        @test_throws ArgumentError ev(env, "(make-ponto :x)")
    end

    @testset "setf só em mutable" begin
        env = mk()
        ev(env, "(defstruct ponto x)")
        @test_throws Lia.CompileError ev(env, "(setf (ponto-x (make-ponto)) 1)")
        ev(env, "(defstruct (cx (:mutable t)) a (b 1 :type fixnum) (c 0 :read-only t))")
        @test ev(env, "(let ((c (make-cx))) (setf (cx-a c) 5) (cx-a c))") == 5
        @test_throws Lia.CompileError ev(env, "(setf (cx-c (make-cx)) 1)")
    end

    @testset "conc-name, tipo como especializador" begin
        env = mk()
        ev(env, "(defstruct (par (:conc-name p-)) a b)")
        @test ev(env, "(p-b (make-par :a 1 :b 2))") == 2
        ev(env, "(defstruct ponto3 (x 0 :type fixnum))")
        @test ev(env, "((lambda (p::ponto3) (ponto3-x p)) (make-ponto3 :x 3))") == 3
        @test ev(env, "(the ponto3 (make-ponto3))") isa Any
        @test_throws MethodError ev(env, "((lambda (p::ponto3) 1) 5)")
    end

    @testset "erros" begin
        env = mk()
        ev(env, "(defstruct ponto x)")
        ev(env, "(defstruct ponto x)")   # idêntica: ok
        @test_throws Lia.CompileError ev(env, "(defstruct ponto x y)")
        @test_throws Lia.CompileError ev(env, "(defstruct (q (:include ponto)) z)")
        @test_throws Lia.CompileError ev(env, "(defstruct r a a)")
    end
end
