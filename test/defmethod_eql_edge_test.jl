using Lia

@testset "defmethod eql (edge cases)" begin
    ev(s, env) = Lia.eval_string(s, env)
    cmp(s, env=Lia.new_env()) = Lia.compile_form(Lia.read_string(s), env)

    @testset "nil, char, string, float, bool" begin
        env = Lia.new_env()
        ev("(defmethod f ((x (eql nil))) :nil)", env)
        ev("(defmethod f ((x (eql #\\a))) :char)", env)
        ev("(defmethod f ((x (eql 2.5))) :float)", env)
        ev("(defmethod f ((x (eql t))) :true)", env)
        ev("(defmethod f ((x t)) :other)", env)
        @test ev("(f nil)", env) == :nil
        @test ev("(f #\\a)", env) == :char
        @test ev("(f #\\b)", env) == :other
        @test ev("(f 2.5)", env) == :float
        @test ev("(f 2.0)", env) == :other
        @test ev("(f t)", env) == Symbol("true")
    end

    @testset "eql with string" begin
        env = Lia.new_env()
        ev("(defmethod s ((x (eql \"a\"))) :a)", env)
        ev("(defmethod s ((x t)) :other)", env)
        # strings are compared by value in the table (Dict uses isequal/hash)
        @test ev("(s \"a\")", env) == :a
        @test ev("(s \"b\")", env) == :other
    end

    @testset "computed value and not confusing 1 with true" begin
        env = Lia.new_env()
        ev("(defmethod c ((x (eql (+ 1 2)))) :three)", env)
        ev("(defmethod c ((x t)) :other)", env)
        @test ev("(c 3)", env) == :three
        @test ev("(c 4)", env) == :other
        ev("(defmethod b ((x (eql 1))) :one)", env)
        ev("(defmethod b ((x t)) :other)", env)
        @test ev("(b t)", env) == :other
    end

    @testset "eql alongside a more specific type method" begin
        env = Lia.new_env()
        ev("(defmethod g ((x fixnum)) :int)", env)
        ev("(defmethod g ((x (eql 5))) :five)", env)
        @test ev("(g 5)", env) == :five
        # LIMITATION: the (eql 5) dispatcher is g(::Int64), the same type as the
        # fixnum method, and replaces it; (g 6) should give :int.
        @test_broken ev("(g 6)", env) == :int
        @test_throws MethodError ev("(g \"a\")", env)
    end

    @testset "eql with declare, type on the other arg" begin
        env = Lia.new_env()
        ev("(defmethod d ((x (eql :a)) y) (declare (double-float y)) (* y 2))", env)
        ev("(defmethod d ((x t) y) y)", env)
        @test ev("(d :a 1.5)", env) == 3.0
        @test ev("(d :b 1)", env) == 1
        # the general method (untyped y) catches what the dispatcher (y double-float) rejects
        @test ev("(d :a 1)", env) == 1
    end

    @testset "eql on a function defined by defun" begin
        env = Lia.new_env()
        ev("(defun u (x) :defun)", env)
        ev("(defmethod u ((x (eql :a))) :eql)", env)
        @test ev("(u :a)", env) == :eql
        @test ev("(u :b)", env) == :defun
    end

    @testset "redefinition of the general method after eql" begin
        env = Lia.new_env()
        ev("(defmethod r ((x (eql :a))) :a)", env)
        ev("(defmethod r ((x t)) 1)", env)
        @test ev("(r :z)", env) == 1
        ev("(defmethod r ((x t)) 2)", env)
        @test ev("(r :z)", env) == 2
        @test ev("(r :a)", env) == :a
    end

    @testset "returns the name; defgeneric first" begin
        env = Lia.new_env()
        ev("(defgeneric q (x))", env)
        @test ev("(defmethod q ((x (eql 1))) :one)", env) == :q
        @test ev("(q 1)", env) == :one
        @test_throws MethodError ev("(q 2)", env)
    end

    @testset "eql and type on the same arg in different methods" begin
        env = Lia.new_env()
        ev("(defmethod m ((x (eql :a)) (y string)) :a-str)", env)
        ev("(defmethod m ((x t) (y string)) :any-str)", env)
        ev("(defmethod m ((x t) (y fixnum)) :any-int)", env)
        @test ev("(m :a \"s\")", env) == Symbol("a-str")
        @test ev("(m :b \"s\")", env) == Symbol("any-str")
        @test ev("(m :a 1)", env) == Symbol("any-int")
    end

    @testset "eql with parametric type on the other arg" begin
        env = Lia.new_env()
        ev("(defmethod p ((x (eql :a)) (v (vector fixnum))) (length v))", env)
        ev("(defmethod p ((x t) (v (vector fixnum))) -1)", env)
        @test ev("(p :a (vector 1 2 3))", env) == 3
        @test ev("(p :b (vector 1 2 3))", env) == -1
    end

    @testset "form errors" begin
        @test_throws Lia.CompileError cmp("(defmethod f ((x (eql))) 1)")
        @test_throws Lia.CompileError cmp("(defmethod f ((x (eql 1)) &key y) 1)")
        @test_throws Lia.CompileError cmp("(defmethod f ((x (eql 1)) &rest r) 1)")
    end

    @testset "same value in distinct functions does not leak" begin
        env = Lia.new_env()
        ev("(defmethod f1 ((x (eql :a))) 1)", env)
        ev("(defmethod f2 ((x (eql :a))) 2)", env)
        @test ev("(f1 :a)", env) == 1
        @test ev("(f2 :a)", env) == 2
    end
end
