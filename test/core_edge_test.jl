# Bordas do core (Prelude): nil, tipos mistos, tamanhos diferentes, limites, erros.
using Test
using Clojul

@testset "core: bordas" begin
    ev(s, env=new_env()) = eval_string(s, env)

    @testset "nil é a sequência vazia" begin
        for f in ("first", "second", "third", "last")
            @test ev("($f nil)") === nothing
        end
        @test ev("(rest nil)") == [] && ev("(butlast nil)") == []
        @test ev("(reverse nil)") == [] && ev("(sort nil)") == []
        @test ev("(filter evenp nil)") == [] && ev("(remove 1 nil)") == []
        @test ev("(remove-duplicates nil)") == []
        @test ev("(append nil nil)") == []
        @test ev("(position 1 nil)") === nothing && ev("(find 1 nil)") === nothing
        @test ev("(count-if evenp nil)") == 0
        @test ev("(some evenp nil)") === nothing
        @test ev("(notany evenp nil)") == true
        @test ev("(mapcan 1+ nil)") == []
        @test ev("(subseq nil 1 0)") == []
        @test ev("(member 1 nil)") === nothing
        @test ev("(copy-seq nil)") == []
        @test ev("(coerce nil 'vector)") == []
    end

    @testset "tipos mistos e primeiro/segundo/terceiro curtos" begin
        @test ev("(vector 1 \"a\" :k)") == Any[1, "a", :k]
        @test ev("(reverse (vector 1 \"a\" 2.5))") == Any[2.5, "a", 1]
        @test ev("(second #(1))") === nothing && ev("(third #(1 2))") === nothing
        @test ev("(position 2.0 #(1 2 3))") == 2          # == numérico
    end

    @testset "predicados que devolvem não-Bool" begin
        @test ev("(remove-if (lambda (x) (and (> x 1) x)) #(1 2 3))") == [1]
        @test ev("(remove-if (lambda (x) nil) #(1 2))") == [1, 2]
        @test ev("(position-if (lambda (x) (and (> x 1) :sim)) #(1 2 3))") == 2
        @test ev("(find-if (lambda (x) 0) #(5 6))") == 5
        @test ev("(every (lambda (x) 0) #(1 2))") == true
        @test ev("(every (lambda (x) (and (> x 0) x)) #(1 0))") == false
        @test ev("(some (lambda (x) nil) #(1 2))") === nothing
        @test ev("(notany (lambda (x) 0) #(1))") == false
        @test ev("((complement (lambda (x) 0)) 1)") == false
        @test ev("((complement (lambda (x) nil)) 1)") == true
        @test ev("(sort #(3 1 2) (lambda (a b) (and (< a b) :sim)))") == [1, 2, 3]
    end

    @testset "mapcar com tamanhos diferentes" begin
        @test ev("(mapcar + #(1 2 3) #(10 20 30) #(100 200))") == [111, 222]
        @test ev("(mapcar + #(1 2) nil)") == []
        @test ev("(mapcar list #(1 2) #(3 4))") == [Expr(:list, 1, 3), Expr(:list, 2, 4)]
        @test ev("(mapcan (lambda (x) (vector x x)) #(1 2))") == [1, 1, 2, 2]
        @test ev("(some (lambda (a b) (and (= a b) a)) #(1 2 3) #(0 2))") == 2
        @test ev("(every == #(1 2 3) #(1 2))") == true     # pára na mais curta
        @test ev("(mapc 1+ #(1 2))") == [1, 2]            # devolve a sequência
    end

    @testset "subseq e elt fora dos limites" begin
        @test ev("(subseq #(1 2 3) 2 2)") == [2]
        @test ev("(subseq #(1 2 3) 3 2)") == []
        @test ev("(subseq #(1 2 3) 4)") == []
        @test_throws BoundsError ev("(subseq #(1 2 3) 1 4)")
        @test_throws BoundsError ev("(subseq #(1 2 3) 0 2)")
        @test_throws BoundsError ev("(elt #(1 2) 3)")
        @test_throws BoundsError ev("(aref #(1 2) 0)")
        @test_throws BoundsError ev("(aref #2A((1 2) (3 4)) 3 1)")
        @test ev("(aref #2A((1 2) (3 4)) 2 1)") == 3
    end

    @testset "reduce: palavras-chave" begin
        @test ev("(reduce + #(5) )") == 5
        @test ev("(reduce list #(1 2 3))") == Expr(:list, Expr(:list, 1, 2), 3)
        @test ev("(reduce list #(1 2 3) :from-end t)") == Expr(:list, 1, Expr(:list, 2, 3))
        @test ev("(reduce list #(1 2) :initial-value 0)") == Expr(:list, Expr(:list, 0, 1), 2)
        @test ev("(reduce + #(1 2) :from-end nil :initial-value 1)") == 4
        @test_throws ArgumentError ev("(reduce + #(1) :initial-valu 1)")
        @test_throws ArgumentError ev("(reduce + #(1) 5 6)")
        @test_throws ArgumentError ev("(reduce + #(1) :from-end)")
    end

    @testset "format" begin
        @test ev("(format nil \"~A ~S\" \"a\" \"b\")") == "a \"b\""   # maiúsculas
        @test ev("(format nil \"~a\" nil)") == "nil"
        @test ev("(format nil \"~d\" 42)") == "42"
        @test ev("(format nil \"~f\" 3)") == "3.0"
        @test ev("(format nil \"~%\")") == "\n"
        @test_throws ArgumentError ev("(format nil \"~a ~a\" 1)")
        @test_throws ArgumentError ev("(format nil \"~z\" 1)")
        @test_throws ArgumentError ev("(format nil \"~\")")
        @test_throws MethodError ev("(format nil 5)")
    end

    @testset "make-array: dims" begin
        @test size(ev("(make-array #(2 3))")) == (2, 3)
        @test size(ev("(make-array (vector 2 3 4))")) == (2, 3, 4)
        @test size(ev("(make-array '(2 3))")) == (2, 3)
        @test size(ev("(make-array 0)")) == (0,)
        @test ev("(make-array #(2 2) :initial-element 0)") == zeros(Int, 2, 2)
        @test ev("(make-array 2 :element-type Int)") isa Vector{Int}
        @test ev("(make-array 2 :element-type Float32)") isa Vector{Float32}
        @test_throws ArgumentError ev("(make-array 2 :initial-element)")
        @test_throws Exception ev("(make-array -1)")
        @test ev("(array-dimension (make-array #(2 3)) 2)") == 3
        @test ev("(array-dimensions (make-array 4))") == [4]
    end

    @testset "Expr(:list) em first/rest/append" begin
        @test ev("(first (list))") === nothing
        @test ev("(rest (list))") == Expr(:list)
        @test ev("(rest (list 1))") == Expr(:list)
        @test ev("(butlast (list 1 2))") == Expr(:list, 1)
        @test ev("(append (list 1) nil (list 2))") == Expr(:list, 1, 2)
        @test ev("(append nil (list 2))") == Expr(:list, 2)
        @test ev("(reverse (list 1 2))") == Expr(:list, 2, 1)
        @test ev("(subseq (list 1 2 3) 2)") == Expr(:list, 2, 3)
        @test ev("(concatenate 'list #(1) (list 2))") == Expr(:list, 1, 2)
        @test ev("(coerce (list 1 2) 'vector)") == [1, 2]
        @test ev("(last (list 1 2))") == 2
        @test ev("(null (list))") == true
        @test_throws ArgumentError ev("(rest 5)")
        @test_throws ArgumentError ev("(length 5)")
        @test_throws ArgumentError ev("(concatenate 'foo #(1))")
        @test_throws ArgumentError ev("(coerce 1 'foo)")
    end

    @testset "números, linspace, iota, random" begin
        @test ev("(iota 0)") == []
        @test ev("(iota 3 0.5 0.5)") == [0.5, 1.0, 1.5]
        @test ev("(linspace 1 3 3)") == [1.0, 2.0, 3.0]
        @test ev("(eye 0)") == zeros(0, 0)
        @test 0 <= ev("(random 1.0)") < 1
        @test ev("(random 1)") == 0
        @test ev("(signum -3)") == -1
        @test ev("(1+ 1.5)") == 2.5
    end

    @testset "hash tables e predicados" begin
        env = new_env()
        ev("(defvar h (make-hash-table))", env)
        @test ev("(hash-table-keys h)", env) == []
        @test ev("(clrhash h)", env) === ev("h", env)
        @test ev("(maphash (lambda (k v) k) h)", env) === nothing
        @test ev("(atom 1)") && ev("(atom nil)") && !ev("(atom #(1))") && !ev("(atom (list 1))")
        @test ev("(functionp 1+)") && !ev("(functionp 1)")
        @test ev("(rationalp 1)") && !ev("(rationalp 1.5)")
        @test ev("(arrayp #2A((1)))") && !ev("(vectorp #2A((1)))")
    end

    @testset "álgebra linear e estatística: erros" begin
        @test_throws DimensionMismatch ev("(dot #(1 2) #(1 2 3))")
        @test_throws Exception ev("(inv #2A((1 2) (2 4)))")
        @test_throws DimensionMismatch ev("(* #2A((1 2) (3 4)) #(1 2 3))")
        @test ev("(tr #2A((1 2) (3 4)))") == 5
        @test ev("(cross #(1 0 0) #(0 1 0))") == [0, 0, 1]
        @test ev("(var #(1 2 3))") ≈ 1.0
        @test ev("(median #(1 2 3 4))") == 2.5
    end

    @testset "nomes do core não vazam e são importados" begin
        e = new_env()
        @test ev("(mapcar 1+ #(1))", e) == [2]
        @test !isdefined(Main, :mapcar)
    end
end
