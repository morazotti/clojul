using Lia

@testset "types edge" begin
    jt(src) = Lia.julia_type(read_string(src))
    ev(src) = Lia.eval_string(src)
    cmp(src) = Lia.compile_form(read_string(src), Lia.new_env())

    @testset "tabela: demais nomes" begin
        @test jt("bignum") == :BigInt && jt("float") == :AbstractFloat
        @test jt("boolean") == :Bool && jt("symbol") == :Symbol
        @test jt("(complex double-float)") == :(Complex{Float64})
        @test jt("(integer 0 10)") == :Integer
        @test jt("(simple-array single-float (2 3))") == :(Matrix{Float32})
        @test jt("(array double-float (* * *))") == :(Array{Float64,3})
        @test jt("(vector (vector fixnum))") == :(Vector{Vector{Int}})
    end

    @testset "desconhecido" begin
        @test_logs (:warn, r"desconhecido") @test jt("(simple-array double-float (a b))") == :Any
        @test_logs (:warn, r"foo") cmp("(the foo x)")
    end

    @testset "the" begin
        @test cmp("(the double-float (+ 1.0 2.0))").head === :(::)
        @test cmp("(the double-float (+ 1.0 2.0))").args[2] == :Float64
        @test ev("(the number (the fixnum 3))") == 3
        @test_throws Exception cmp("(the fixnum)")
        @test_throws Exception cmp("(the fixnum x y)")
    end

    @testset "declare" begin
        d, rest = Lia.parse_declarations(read_all("(declare (type fixnum a)) (declare (type string s)) 7"))
        @test d == Dict(:a => :Int, :s => :String) && rest == [7]
        d, _ = Lia.parse_declarations(read_all("(declare (ignore x) (optimize (speed 3)) (inline f)) 1"))
        @test isempty(d)
        d, _ = Lia.parse_declarations(read_all("(declare (type (vector double-float) my-v)) 1"))
        @test d == Dict(:my_v => :(Vector{Float64}))
        @test_throws CompileError Lia.parse_declarations(read_all("(declare (type)) 1"))
        @test_throws CompileError Lia.parse_declarations(read_all("(declare (type fixnum 3)) 1"))
        @test_throws CompileError cmp("(progn (declare (fixnum x)) 1)")
        @test ev("(let ((x 1)) (declare (type fixnum x)) (+ x 1))") == 2
        @test_throws Exception ev("(let ((x 1.5)) (declare (type fixnum x)) x)")
        @test ev("(defun hv (v) (declare (type (vector double-float) v)) (length v)) (hv #(1.0 2.0))") == 2
        @test_throws MethodError ev("(defun hw (v) (declare (type (vector double-float) v)) (length v)) (hw #(1 2))")
        @test ev("(let ((x 1) (y 2.0)) (declare (fixnum x) (type double-float y)) (+ x y))") == 3.0
    end
end
