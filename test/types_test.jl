using Lia

@testset "types" begin
    jt(src) = Lia.julia_type(read_string(src))
    ev(src) = Lia.eval_string(src)
    cmp(src) = Lia.compile_form(read_string(src), Lia.new_env())

    @testset "tabela" begin
        @test jt("fixnum") == :Int && jt("double-float") == :Float64
        @test jt("single-float") == :Float32 && jt("string") == :String
        @test jt("character") == :Char && jt("t") == :Any && jt("null") == :Nothing
        @test jt("integer") == :Integer && jt("real") == :Real && jt("number") == :Number
        @test jt("(vector double-float)") == :(Vector{Float64})
        @test jt("(simple-array double-float (* *))") == :(Matrix{Float64})
        @test jt("(simple-array double-float (*))") == :(Vector{Float64})
        @test jt("(array fixnum 3)") == :(Array{Int,3})
        @test jt("(or fixnum null)") == :(Union{Int,Nothing})
    end

    @testset "passagem direta" begin
        @test jt("Float64") == :Float64 && jt("Matrix") == :Matrix
        @test jt("(Vector Float64)") == :(Vector{Float64})
        @test jt("Base:Int") == read_string("Base:Int") |> x -> Expr(:., x.args[1], x.args[2])
    end

    @testset "desconhecido avisa" begin
        @test_logs (:warn, r"desconhecido") @test jt("foo-bar") == :Any
        @test_logs (:warn, r"desconhecido") @test jt("(foo x)") == :Any
    end

    @testset "the" begin
        @test cmp("(the fixnum x)") == :(x::Int)
        @test ev("(the fixnum 3)") == 3
        @test_throws TypeError ev("(the fixnum 3.5)")
        @test cmp("(the (vector double-float) v)") == :(v::Vector{Float64})
    end

    @testset "declare" begin
        decls, rest = Lia.parse_declarations(read_all("(declare (type double-float x y) (fixnum n) (optimize speed)) 1"))
        @test decls == Dict(:x => :Float64, :y => :Float64, :n => :Int) && rest == [1]
        @test ev("(defun dsq (x) (declare (type double-float x)) (* x x)) (dsq 3.0)") == 9.0
        env = Lia.new_env()
        Lia.eval_string("(defun dsq (x) (declare (type double-float x)) (* x x))", env)
        @test_throws MethodError Lia.eval_string("(dsq 3)", env)
        @test ev("((lambda (n) (declare (fixnum n)) (+ n 1)) 2)") == 3
        @test ev("(let ((x 1.0)) (declare (type double-float x)) (+ x 1))") == 2.0
        @test ev("(let ((x 1)) (declare (type double-float x)) x)") === 1.0  # local tipado converte
        @test ev("(let* ((x 1) (y 2)) (declare (fixnum x y)) (+ x y))") == 3
        @test ev("(defun f2 (a &optional (b 2)) (declare (fixnum a b)) (+ a b)) (f2 1)") == 3
        @test ev("(defun g (x) \"doc\" (declare (ignore x)) 5) (g 1)") == 5
        @test_throws CompileError cmp("(declare (fixnum x))")
        @test cmp("(let ((x 1)) (declare (type fixnum x)) x)") ==
              Lia.compile_form(read_string("(let ((x 1)) (declare (type fixnum x)) x)"), Lia.new_env())
    end
end
