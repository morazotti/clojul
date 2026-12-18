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
    @testset "edge cases" begin
        env = Lia.new_env()
        ev(env, "(defstruct caixa (v 0))")
        # several eql methods on one qualified name, different arities
        ev(env, "(defmethod Base:+ ((a caixa) (b (eql 1))) :um)")
        ev(env, "(defmethod Base:+ ((a caixa) (b (eql 2))) :dois)")
        ev(env, "(defmethod Base:+ ((a caixa) (b (eql 1)) (c (eql 1))) :tri)")
        @test ev(env, "(+ (make-caixa) 1)") == :um
        @test ev(env, "(+ (make-caixa) 2)") == :dois
        @test ev(env, "(+ (make-caixa) 1 1)") == :tri
        # a general method defined after the eql ones does not shadow them
        ev(env, "(defmethod Base:+ ((a caixa) (b t)) :geral)")
        @test ev(env, "(+ (make-caixa) 1)") == :um
        @test ev(env, "(+ (make-caixa) 9)") == :geral
        # redefinition replaces the eql method
        ev(env, "(defmethod Base:+ ((a caixa) (b (eql 1))) :novo)")
        @test ev(env, "(+ (make-caixa) 1)") == :novo
        # eql on the first parameter
        ev(env, "(defmethod Base:+ ((a (eql 5)) (b caixa)) :e5)")
        @test ev(env, "(+ 5 (make-caixa))") == :e5
        @test ev(env, "(+ 5 6)") == 11
        # &optional on a qualified name
        ev(env, "(defmethod Base:* ((a caixa) &optional (b 1)) :opt)")
        @test ev(env, "(* (make-caixa))") == :opt
        # other Base generic (getindex via aref)
        ev(env, "(defmethod Base:getindex ((a caixa) (i fixnum)) (* i 2))")
        @test ev(env, "(aref (make-caixa) 4)") == 8
    end

    @testset "errors" begin
        env = Lia.new_env()
        ev(env, "(defstruct caixa (v 0))")
        @test_throws Exception ev(env, "(defmethod Nope:f ((a caixa)) 1)")
        @test_throws Exception ev(env, "(defmethod Base:nope-fn ((a caixa)) 1)")
        @test_throws Exception ev(env, "(defmethod Base: ((a caixa)) 1)")
        @test_throws Lia.CompileError ev(env, "(defmethod Base:+ :before ((a caixa)) 1)")
        @test_throws Lia.CompileError ev(env, "(defmethod Base:+ ((a caixa) (b (eql))) 1)")
        @test ev(env, "(+ 1 2)") == 3
    end
end
