using Test
using Lia

# defstruct + defmethod + eql integration (8xl.7): struct as specializer,
# native Julia types, nil and missing method.
@testset "defmethod with defstruct" begin
    ev(env, s) = Lia.eval_string(s, env)

    @testset "struct as specializer" begin
        env = Lia.new_env()
        ev(env, "(defstruct circulo (r 1.0 :type double-float))")
        ev(env, "(defstruct quadrado (l 1.0 :type double-float))")
        ev(env, "(defmethod area ((s circulo)) (* 3 (circulo-r s) (circulo-r s)))")
        ev(env, "(defmethod area ((s quadrado)) (* (quadrado-l s) (quadrado-l s)))")
        @test ev(env, "(area (make-circulo :r 2.0))") == 12.0
        @test ev(env, "(area (make-quadrado :l 3.0))") == 9.0
        # missing method: other type, nil
        @test_throws MethodError ev(env, "(area 1)")
        @test_throws MethodError ev(env, "(area nil)")
        err = try ev(env, "(area \"x\")"); nothing catch e; e end
        @test err isa MethodError
        @test occursin("area", sprint(showerror, err))
    end

    @testset "struct, native types and nil in the same generic" begin
        env = Lia.new_env()
        ev(env, "(defstruct ponto (x 0 :type fixnum))")
        ev(env, "(defmethod desc ((p ponto)) :ponto)")
        ev(env, "(defmethod desc ((x fixnum)) :int)")
        ev(env, "(defmethod desc ((x double-float)) :float)")
        ev(env, "(defmethod desc ((x string)) :str)")
        ev(env, "(defmethod desc ((x nil)) :nil)")
        @test ev(env, "(desc (make-ponto :x 1))") == :ponto
        @test ev(env, "(desc 1)") == :int
        @test ev(env, "(desc 1.5)") == :float
        @test ev(env, "(desc \"a\")") == :str
        @test ev(env, "(desc nil)") == :nil
        @test_throws MethodError ev(env, "(desc :kw)")
    end

    @testset "several arguments: struct and value" begin
        env = Lia.new_env()
        ev(env, "(defstruct ponto (x 0 :type fixnum))")
        ev(env, "(defmethod mover ((p ponto) (d fixnum)) (+ (ponto-x p) d))")
        ev(env, "(defmethod mover ((p ponto) (d nil)) (ponto-x p))")
        @test ev(env, "(mover (make-ponto :x 1) 4)") == 5
        @test ev(env, "(mover (make-ponto :x 1) nil)") == 1
        @test_throws MethodError ev(env, "(mover 1 (make-ponto :x 1))")
        @test_throws MethodError ev(env, "(mover (make-ponto :x 1) \"a\")")
    end

    @testset "mutable struct and setf inside the method" begin
        env = Lia.new_env()
        ev(env, "(defstruct (conta (:mutable t)) (saldo 0 :type fixnum))")
        ev(env, "(defmethod depositar ((c conta) (v fixnum)) (setf (conta-saldo c) (+ (conta-saldo c) v)))")
        ev(env, "(defparameter c1 (make-conta))")
        ev(env, "(depositar c1 10)")
        ev(env, "(depositar c1 5)")
        @test ev(env, "(conta-saldo c1)") == 15
        # field with wrong type still gives a type error
        @test_throws Exception ev(env, "(depositar c1 \"x\")")
        @test_throws Exception ev(env, "(setf (conta-saldo c1) \"x\")")
    end

    @testset "eql together with struct, with general method" begin
        env = Lia.new_env()
        ev(env, "(defstruct ponto (x 0 :type fixnum))")
        ev(env, "(defmethod tag ((k (eql :a)) (p ponto)) :a-ponto)")
        ev(env, "(defmethod tag ((k t) (p ponto)) :geral)")
        @test ev(env, "(tag :a (make-ponto))") == Symbol("a-ponto")
        @test ev(env, "(tag :b (make-ponto))") == :geral
        @test_throws MethodError ev(env, "(tag :a 1)")
    end

    @testset "eql without general method: MethodError outside the values" begin
        env = Lia.new_env()
        ev(env, "(defmethod modo ((m (eql :r))) 1)")
        ev(env, "(defmethod modo ((m (eql :w))) 2)")
        @test ev(env, "(modo :r)") == 1
        @test ev(env, "(modo :w)") == 2
        @test_throws MethodError ev(env, "(modo :x)")
        @test_throws MethodError ev(env, "(modo nil)")
    end
end
