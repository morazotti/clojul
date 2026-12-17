# Interop com Julia, um testset por forma (b2m.4): kwargs em funções do Julia,
# macros do Julia, acesso a campos, tipos paramétricos, narrow/coerce nas
# fronteiras e erros de interop.
using Test
using Lia

@testset "interop: formas" begin
    ev(src, env=Lia.new_env()) = Lia.eval_string(src, env)
    msg(src) = try ev(src); "" catch e; sprint(showerror, e) end

    @testset "kwargs em funções do Julia" begin
        @test ev("(Base:round 2.567 :digits 1)") == 2.6
        @test ev("(Base:parse Int \"ff\" :base 16)") == 255
        @test ev("(Base:sum #(1 2 3) :init 0.5)") == 6.5
        @test ev("(Base:sort #(\"b\" \"a\" \"c\") :rev t)") == ["c", "b", "a"]
        @test ev("(import-julia Statistics :as st) (st:std #(1.0 2.0 3.0) :corrected false)") ≈ sqrt(2/3)
        # sem kwargs, a mesma função segue normal
        @test ev("(Base:round 2.567)") == 3.0
        # kwarg inexistente: erro do Julia, não mascarado
        @test_throws MethodError ev("(Base:round 2.5 :nada 1)")
        @test occursin("nada", msg("(Base:round 2.5 :nada 1)"))
        # valor nil não é Bool: TypeError do Julia
        @test_throws TypeError ev("(import-julia Statistics :as st) (st:std #(1.0 2.0) :corrected nil)")
    end

    @testset "funções de ordem superior e retornos múltiplos" begin
        @test ev("(Base:maximum abs #(-3 2))") == 3
        @test ev("(Base:findmax #(1 5 2))") == (5, 2)
        @test ev("(Base.Math:sincos 0.0)") == (0.0, 1.0)
        @test ev("(Base:first (Base:splitdir \"a/b\"))") == "a"
    end

    @testset "macros do Julia" begin
        @test ev("(@assert (= 1 1))") === nothing
        @test ev("(@views (aref #(1 2 3) 2))") == 2
        @test ev("(@elapsed (+ 1 2))") isa Float64
        @test_throws AssertionError ev("(@assert (= 1 2))")
        @test_throws Exception ev("(@macro-que-nao-existe 1)")
    end

    @testset "acesso a campos (a.b)" begin
        @test ev("(let ((c (Complex 1 2))) c.re)") == 1
        @test ev("(let ((c (Complex 1 2))) c.im)") == 2
        @test ev("(let ((p (Base:Pair 1 2))) p.second)") == 2
        @test_throws ErrorException ev("(let ((c (Complex 1 2))) c.nada)")
    end

    @testset "tipos paramétricos" begin
        @test ev("(julia-type (Dict String Int))") === Dict{String,Int}
        @test ev("(julia-type (Vector (Vector Int)))") === Vector{Vector{Int}}
        @test ev("(isa (Base:Dict) (julia-type (Dict Any Any)))")
        @test !ev("(isa #(1 2) (julia-type (Vector Float64)))")
    end

    @testset "narrow/coerce nas fronteiras" begin
        @test ev("(narrow (Base:collect (Base:range 1 3)))") == [1, 2, 3]
        d = ev("(let ((d (Base:Dict))) (setf (gethash 1 d) 2) (narrow d))")
        @test d == Dict(1 => 2) && d isa Dict{Int,Int}
        # round-trip: narrow ∘ widen preserva valores e restaura o tipo
        v = ev("(narrow (widen #(1.0 2.0)))")
        @test v isa Vector{Float64} && v == [1.0, 2.0]
        @test ev("(widen (narrow (widen #(1 2))))") isa Vector{Any}
        # coerce dentro de uma chamada do Julia
        @test ev("(Base:sum (coerce #(1 2 3) '(vector double-float)))") === 6.0
        @test ev("(coerce (Base:parse Float64 \"1.5\") 'double-float)") === 1.5
        # BUG: coerce de escalar para 'single-float devolve Float64 (core.jl _coerce_symbol),
        # mas '(vector single-float) dá Float32
        @test_broken ev("(coerce (Base:parse Float64 \"1.5\") 'single-float)") === 1.5f0
        @test_throws ArgumentError ev("(coerce 1 'tipo-xyz)")
    end

    @testset "erros de interop" begin
        @test_throws Lia.UndefinedSymbolError ev("(Base.Math:foo.bar 1)")
        @test occursin("Base.Math", msg("(Base.Math:foo.bar 1)"))
        @test_throws ArgumentError ev("(Base:parse Int \"zz\")")
        @test_throws MethodError ev("(Base:Float64 \"x\")")
        @test_throws Lia.ModuleLoadError ev("(import-julia NaoExisteXyz :as n)")
        # erro no meio de uma definição de usuário que chama o Julia
        @test_throws ArgumentError ev("(defun p (s) (Base:parse Int s)) (p \"zz\")")
    end
end
