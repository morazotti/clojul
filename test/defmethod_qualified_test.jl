using Test
using Lia

# defmethod/defgeneric with qualified names (Base:+, Mod:f): extends functions
# of other modules with real multiple dispatch.
@testset "defmethod with qualified names" begin
    ev(env, s) = Lia.eval_string(s, env)

    @testset "Base:+ on a user struct" begin
        env = Lia.new_env()
        ev(env, "(defstruct ponto (x 0) (y 0))")
        ev(env, "(defmethod Base:+ ((a ponto) (b ponto)) (make-ponto :x (+ (ponto-x a) (ponto-x b)) :y (+ (ponto-y a) (ponto-y b))))")
        p = ev(env, "(+ (make-ponto :x 1 :y 2) (make-ponto :x 10 :y 20))")
        @test ev(env, "(ponto-x (+ (make-ponto :x 1 :y 2) (make-ponto :x 10 :y 20)))") == 11
        @test ev(env, "(ponto-y (+ (make-ponto :x 1 :y 2) (make-ponto :x 10 :y 20)))") == 22
        @test ev(env, "(+ 1 2)") == 3                    # Base unchanged
        @test ev(env, "(Base:+ 1.5 2)") == 3.5
    end

    @testset "dotted module path and kebab names" begin
        env = Lia.new_env()
        ev(env, "(defstruct caixa (v 0))")
        ev(env, "(defmethod Base.Math:sin ((a caixa)) :sinbox)")
        @test ev(env, "(Base.Math:sin (make-caixa))") == :sinbox
        @test ev(env, "(Base.Math:sin 0.0)") == 0.0
    end

    @testset "eql methods on a qualified name" begin
        env = Lia.new_env()
        ev(env, "(defstruct caixa (v 0))")
        ev(env, "(defmethod Base:- ((a caixa) (k t)) :outro)")
        ev(env, "(defmethod Base:- ((a caixa) (k (eql 0))) :zero)")
        @test ev(env, "(- (make-caixa) 0)") == :zero
        @test ev(env, "(- (make-caixa) 3)") == :outro
        @test ev(env, "(- 5 3)") == 2
    end

    @testset "defgeneric with a qualified name and plain names unchanged" begin
        env = Lia.new_env()
        ev(env, "(defgeneric Base:+ (a b))")
        @test ev(env, "(+ 1 2)") == 3
        ev(env, "(defmethod area ((x fixnum)) (* x x))")
        @test ev(env, "(area 3)") == 9
        @test_throws Lia.CompileError ev(env, "(defmethod 3 ((x fixnum)) x)")
    end
end
