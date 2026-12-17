using Clojul

@testset "broadcasting" begin
    ev(src) = Clojul.eval_string(src)
    cmp(src) = Clojul.compile_form(read_string(src), Clojul.new_env())

    @testset "forma do Expr" begin
        @test cmp("(mapv + a b)") == Expr(:., :+, Expr(:tuple, :a, :b))
        @test cmp("(mapv sin x)") == Expr(:., :sin, Expr(:tuple, :x))
        @test cmp("(map 'vector f a b)") == Expr(:., :f, Expr(:tuple, :a, :b))
        @test cmp("(mapv + a (mapv * b c))") ==
              Expr(:., :+, Expr(:tuple, :a, Expr(:., :*, Expr(:tuple, :b, :c))))
    end

    @testset "avaliação" begin
        @test ev("(mapv + #(1 2 3) #(10 20 30))") == [11, 22, 33]
        @test ev("(mapv + #(1 2 3) 1)") == [2, 3, 4]
        @test ev("(mapv + #(1 2) (mapv * #(3 4) #(5 6)))") == [16, 26]
        @test ev("(mapv sin #(0.0))") == [0.0]
        @test ev("(mapv = #(1 2) #(1 3))") == [true, false]
        @test ev("(map 'vector (lambda (x) (* x x)) #(1 2 3))") == [1, 4, 9]
        @test ev("(let ((f (lambda (x) (+ x 1)))) (mapv f #(1 2)))") == [2, 3]
        @test ev("(mapv + #2A((1 2) (3 4)) 1)") == [2 3; 4 5]
    end

    @testset "erros" begin
        @test_throws DimensionMismatch ev("(mapv + #(1 2) #(1 2 3))")
        @test_throws Clojul.CompileError ev("(map 'list + #(1))")
        @test_throws Clojul.CompileError ev("(mapv +)")
        @test_throws Clojul.CompileError ev("(map 'vector f)")
        @test ev("(map (lambda (x) (+ x 1)) #(1 2))") == [2, 3]
    end
end
