using Lia

@testset "defmethod eql (bordas)" begin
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

    @testset "eql com string" begin
        env = Lia.new_env()
        ev("(defmethod s ((x (eql \"a\"))) :a)", env)
        ev("(defmethod s ((x t)) :other)", env)
        # strings são comparadas por valor na tabela (Dict usa isequal/hash)
        @test ev("(s \"a\")", env) == :a
        @test ev("(s \"b\")", env) == :other
    end

    @testset "valor calculado e não confundir 1 com true" begin
        env = Lia.new_env()
        ev("(defmethod c ((x (eql (+ 1 2)))) :three)", env)
        ev("(defmethod c ((x t)) :other)", env)
        @test ev("(c 3)", env) == :three
        @test ev("(c 4)", env) == :other
        ev("(defmethod b ((x (eql 1))) :one)", env)
        ev("(defmethod b ((x t)) :other)", env)
        @test ev("(b t)", env) == :other
    end

    @testset "eql entre método de tipo mais específico" begin
        env = Lia.new_env()
        ev("(defmethod g ((x fixnum)) :int)", env)
        ev("(defmethod g ((x (eql 5))) :five)", env)
        @test ev("(g 5)", env) == :five
        # LIMITAÇÃO: o despachante de (eql 5) é g(::Int64), o mesmo tipo do
        # método fixnum, e o substitui; (g 6) deveria dar :int.
        @test_broken ev("(g 6)", env) == :int
        @test_throws MethodError ev("(g \"a\")", env)
    end

    @testset "eql com declare, tipo no outro arg" begin
        env = Lia.new_env()
        ev("(defmethod d ((x (eql :a)) y) (declare (double-float y)) (* y 2))", env)
        ev("(defmethod d ((x t) y) y)", env)
        @test ev("(d :a 1.5)", env) == 3.0
        @test ev("(d :b 1)", env) == 1
        # o método geral (y sem tipo) pega o que o despachante (y double-float) recusa
        @test ev("(d :a 1)", env) == 1
    end

    @testset "eql em função definida por defun" begin
        env = Lia.new_env()
        ev("(defun u (x) :defun)", env)
        ev("(defmethod u ((x (eql :a))) :eql)", env)
        @test ev("(u :a)", env) == :eql
        @test ev("(u :b)", env) == :defun
    end

    @testset "redefinição do método geral depois do eql" begin
        env = Lia.new_env()
        ev("(defmethod r ((x (eql :a))) :a)", env)
        ev("(defmethod r ((x t)) 1)", env)
        @test ev("(r :z)", env) == 1
        ev("(defmethod r ((x t)) 2)", env)
        @test ev("(r :z)", env) == 2
        @test ev("(r :a)", env) == :a
    end

    @testset "retorna o nome; defgeneric antes" begin
        env = Lia.new_env()
        ev("(defgeneric q (x))", env)
        @test ev("(defmethod q ((x (eql 1))) :one)", env) == :q
        @test ev("(q 1)", env) == :one
        @test_throws MethodError ev("(q 2)", env)
    end

    @testset "eql e tipo no mesmo arg em métodos diferentes" begin
        env = Lia.new_env()
        ev("(defmethod m ((x (eql :a)) (y string)) :a-str)", env)
        ev("(defmethod m ((x t) (y string)) :any-str)", env)
        ev("(defmethod m ((x t) (y fixnum)) :any-int)", env)
        @test ev("(m :a \"s\")", env) == Symbol("a-str")
        @test ev("(m :b \"s\")", env) == Symbol("any-str")
        @test ev("(m :a 1)", env) == Symbol("any-int")
    end

    @testset "eql com tipo paramétrico no outro arg" begin
        env = Lia.new_env()
        ev("(defmethod p ((x (eql :a)) (v (vector fixnum))) (length v))", env)
        ev("(defmethod p ((x t) (v (vector fixnum))) -1)", env)
        @test ev("(p :a (vector 1 2 3))", env) == 3
        @test ev("(p :b (vector 1 2 3))", env) == -1
    end

    @testset "erros de forma" begin
        @test_throws Lia.CompileError cmp("(defmethod f ((x (eql))) 1)")
        @test_throws Lia.CompileError cmp("(defmethod f ((x (eql 1)) &key y) 1)")
        @test_throws Lia.CompileError cmp("(defmethod f ((x (eql 1)) &rest r) 1)")
    end

    @testset "mesmo valor em funções distintas não vaza" begin
        env = Lia.new_env()
        ev("(defmethod f1 ((x (eql :a))) 1)", env)
        ev("(defmethod f2 ((x (eql :a))) 2)", env)
        @test ev("(f1 :a)", env) == 1
        @test ev("(f2 :a)", env) == 2
    end
end
