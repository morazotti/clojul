using Test
using Lia

@testset "interop: edge cases" begin
    ev(src) = Lia.eval_string(src, Lia.new_env())
    msg(src) = try ev(src); "" catch e; sprint(showerror, e) end

    @testset "qualified values and functions" begin
        @test ev("Base.Math:pi") == π
        @test ev("(Base:max 1 2 3)") == 3
        @test ev("(Base.Math:cos 0.0)") == 1.0
        @test ev("(map Base:abs #(-1 2 -3))") == [1, 2, 3]
        @test ev("(Base:string 1 2)") == "12"
        @test ev("Base:Int") === Int
        @test ev("Base.Math:sin") === sin
    end

    @testset "tipos como valores" begin
        @test ev("Float64") === Float64
        @test ev("(isa 1.0 Float64)")
        @test !ev("(isa 1 Float64)")
        @test ev("(typeof 1)") === Int
        @test ev("(Float64 3)") === 3.0
        @test ev("(parse Float64 \"2.5\")") == 2.5
        @test ev("(Base:Vector)") isa Vector
    end

    @testset "julia-type" begin
        @test ev("(julia-type fixnum)") === Int
        @test ev("(julia-type single-float)") === Float32
        @test ev("(julia-type t)") === Any
        @test ev("(julia-type null)") === Nothing
        @test ev("(julia-type string)") === String
        @test ev("(julia-type (vector fixnum))") === Vector{Int}
        @test ev("(julia-type (vector (vector double-float)))") === Vector{Vector{Float64}}
        @test ev("(julia-type (array double-float (* *)))") === Matrix{Float64}
        @test ev("(julia-type Int)") === Int
        @test ev("(isa #(1.0 2.0) (julia-type (vector double-float)))")
        @test_throws Lia.CompileError ev("(julia-type a b)")
    end

    @testset "errors for nonexistent symbols" begin
        @test_throws Lia.UndefinedSymbolError ev("(nao-definida-xyz 1)")
        @test_throws Lia.UndefinedSymbolError ev("(Base:nao_existe 1)")
        @test_throws Lia.UndefinedSymbolError ev("Base.Math:nada")
        @test occursin("nao_definida_xyz", msg("nao-definida-xyz"))
        @test occursin("Base", msg("Base:nada_aqui"))
        # error inside a defined function: also UndefinedSymbolError
        @test_throws Lia.UndefinedSymbolError ev("(defun f () (naoexiste 1)) (f)")
        # other Julia errors are not masked
        @test_throws BoundsError ev("(aref #(1 2) 5)")
        @test_throws DomainError ev("(Base:sqrt -1.0)")
        @test !(try ev("(Base:sqrt -1.0)") catch e e end isa Lia.UndefinedSymbolError)
    end
end
