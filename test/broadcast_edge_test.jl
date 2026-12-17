using Clojul

# Bordas do broadcasting (mapv / map 'vector): aliases, aridade, escalares,
# funções do usuário, shadowing e erros do Julia.
@testset "broadcasting: bordas" begin
    ev(src) = Clojul.eval_string(src)
    cmp(src) = Clojul.compile_form(read_string(src), Clojul.new_env())

    @testset "aliases de operador" begin
        @test cmp("(mapv = a b)") == Expr(:., :(==), Expr(:tuple, :a, :b))
        @test ev("(mapv = #(1 2) #(1 3))") == [true, false]
        @test ev("(mapv /= #(1 2) #(1 3))") == [false, true]
        @test ev("(mapv > #(1 2 3) 1)") == [false, true, true]
    end

    @testset "aridade e escalares" begin
        @test ev("(mapv - #(1 2))") == [-1, -2]
        @test ev("(mapv + #(1 2) #(1 2) #(1 2))") == [3, 6]
        @test ev("(mapv + 1 2)") == 3                       # só escalares: Julia
        @test ev("(mapv + #(1 2) #(1.5 2))") == [2.5, 4.0]
        @test ev("(mapv (lambda (x y) (+ x y)) #(1 2) 5)") == [6, 7]
    end

    @testset "matrizes" begin
        @test ev("(mapv + #2A((1 2) (3 4)) #2A((1 0) (0 1)))") == [2 2; 3 5]
        @test ev("(mapv + #2A((1 2) (3 4)) #(10 20))") == [11 12; 23 24]  # coluna
        @test_throws DimensionMismatch ev("(mapv + #2A((1 2) (3 4)) #(1 2 3))")
    end

    @testset "funções do usuário e locais" begin
        @test ev("(defun sq (x) (* x x)) (mapv sq #(1 2 3))") == [1, 4, 9]
        @test ev("(let ((f +)) (mapv f #(1) #(2)))") == [3]
        @test ev("(mapv (lambda (x) (if (> x 1) 1 0)) #(1 2 3))") == [0, 1, 1]
        @test ev("(mapv sqrt (mapv abs #(-4.0 9.0)))") == [2.0, 3.0]
        # local chamado mapv sombreia o especial
        @test ev("(let ((mapv (lambda (a) a))) (mapv 3))") == 3
    end

    @testset "erros" begin
        @test_throws DimensionMismatch ev("(map 'vector + #(1 2) #(1 2 3))")
        @test_throws Clojul.CompileError ev("(mapv)")
        @test_throws Clojul.CompileError ev("(map 'vector)")
        @test_throws Clojul.CompileError ev("(map 'array + #(1))")
        @test_throws MethodError ev("(map 'vector (lambda (x) x) #(1 2) #(3 4))")  # aridade: Julia
        @test_throws MethodError ev("(mapv + #(1 2) nil)")  # nil é nothing
    end
end
