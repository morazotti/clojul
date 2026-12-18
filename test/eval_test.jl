using Lia, Test

@testset "eval" begin
    ev(src, env) = Lia.eval_string(src, env)

    @testset "avalia um form quotado" begin
        env = Lia.new_env()
        @test ev("(eval '(+ 1 2))", env) == 3
        @test ev("(eval 5)", env) == 5
        @test ev("(eval (list '+ 1 2 3))", env) == 6
        @test ev("(eval '(let ((a 2)) (* a 3)))", env) == 6
    end

    @testset "vê globais, defuns e macros" begin
        env = Lia.new_env()
        ev("(defvar x 10)", env)
        @test ev("(eval '(+ 1 x))", env) == 11
        ev("(defun dobro (n) (* 2 n))", env)
        @test ev("(eval '(dobro 4))", env) == 8
        ev("(defmacro mais1 (a) (list '+ a 1))", env)
        @test ev("(eval '(mais1 4))", env) == 5
    end

    @testset "def dentro de eval persiste" begin
        env = Lia.new_env()
        ev("(eval '(defvar y 7))", env)
        @test ev("y", env) == 7
    end

    @testset "símbolo indefinido" begin
        env = Lia.new_env()
        @test_throws Lia.UndefinedSymbolError ev("(eval '(+ 1 zzz))", env)
    end

    @testset "não vê lexicais" begin
        env = Lia.new_env()
        @test_throws Lia.UndefinedSymbolError ev("(let ((a 1)) (eval '(+ a 1)))", env)
    end

    @testset "aridade" begin
        env = Lia.new_env()
        @test_throws Lia.CompileError ev("(eval)", env)
        @test_throws Lia.CompileError ev("(eval 1 2)", env)
    end
end
