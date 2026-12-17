using Test
using Lia

@testset "using / import-julia" begin
    ev(src, env) = Lia.eval_string(src, env)
    env = Lia.new_env()
    @test ev("(import-julia LinearAlgebra :as la)", env) isa Module
    @test ev("(la:norm #(3.0 4.0))", env) == 5.0
    @test ev("(la:dot #(1 2) #(3 4))", env) == 11
    @test ev("(defun f (v) (la:norm v)) (f #(6.0 8.0))", env) == 10.0
    @test_throws Lia.UndefinedSymbolError ev("(isposdef 1)", Lia.new_env())

    env = Lia.new_env()
    ev("(using LinearAlgebra (normalize))", env)
    @test ev("(normalize #(3.0 4.0))", env) ≈ [0.6, 0.8]
    @test_throws Lia.UndefinedSymbolError ev("(isposdef 1)", env)

    env = Lia.new_env()
    ev("(using LinearAlgebra)", env)
    @test ev("(normalize #(0.0 2.0))", env) == [0.0, 1.0]

    env = Lia.new_env()
    ev("(import-julia LinearAlgebra)", env)
    @test ev("(LinearAlgebra:norm #(3.0 4.0))", env) == 5.0

    msg(src) = try ev(src, Lia.new_env()); "" catch e; sprint(showerror, e) end
    @test_throws Lia.ModuleLoadError ev("(import-julia NaoExisteXyz :as n)", Lia.new_env())
    @test occursin("NaoExisteXyz", msg("(using NaoExisteXyz)"))
    @test_throws Lia.CompileError ev("(import-julia LinearAlgebra la)", Lia.new_env())
    @test_throws Lia.CompileError ev("(using)", Lia.new_env())
end
