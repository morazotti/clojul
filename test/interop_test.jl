using Test
using Lia

@testset "interop: Mod:nome, tipos, erros" begin
    ev(src) = Lia.eval_string(src, Lia.new_env())
    @test ev("(parse Int \"42\")") == 42
    @test ev("pi") == π
    @test ev("(Base.Math:sin 1.0)") == sin(1.0)
    @test ev("(Base:sin 1.0)") == sin(1.0)
    @test ev("Base.Math:pi") == π
    @test ev("Int") === Int
    @test ev("(isa 1 Int)")
    @test ev("(julia-type (vector double-float))") === Vector{Float64}
    @test ev("(julia-type double-float)") === Float64
    @test ev("(julia-type (simple-array double-float (* *)))") === Matrix{Float64}
    @test ev("(julia-type (Vector Float64))") === Vector{Float64}
    @test ev("(julia-type Base:Int)") === Int
    @test_throws Lia.UndefinedSymbolError ev("nonexistent")
    @test_throws Lia.UndefinedSymbolError ev("(Base.Math:foo 1)")
    msg(src) = try ev(src); "" catch e; sprint(showerror, e) end
    @test occursin("símbolo indefinido: nonexistent", msg("nonexistent"))
    @test occursin("Base.Math", msg("(Base.Math:foo 1)"))
    @test_throws Lia.CompileError ev("(julia-type)")
end
