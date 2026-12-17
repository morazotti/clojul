using Test
using Lia
using LinearAlgebra, Statistics

@testset "using / import-julia: edge cases" begin
    ev(src, env=Lia.new_env()) = Lia.eval_string(src, env)
    msg(src) = try ev(src); "" catch e; sprint(showerror, e) end

    # alias of a stdlib module and of a dotted submodule
    @test ev("(import-julia Statistics :as st) (st:mean #(1.0 2.0 3.0))") == 2.0
    @test ev("(import-julia Base.Math :as m) (m:sin 0.0)") == 0.0

    # re-importing with the same alias is idempotent; the alias is the module itself
    env = Lia.new_env()
    ev("(import-julia LinearAlgebra :as la)", env)
    @test ev("(import-julia LinearAlgebra :as la)", env) isa Module
    @test ev("la", env) === parentmodule(LinearAlgebra.norm)
    @test ev("(la:norm #(3.0 4.0))", env) == 5.0

    # alias used as a function value
    @test ev("(import-julia LinearAlgebra :as la) (let ((f la:norm)) (f #(6.0 8.0)))") == 10.0

    # isolation: alias/using of one env does not leak into another
    @test_throws Lia.UndefinedSymbolError ev("(la:norm #(3.0 4.0))")
    ev("(using LinearAlgebra (normalize))")
    @test_throws Lia.UndefinedSymbolError ev("(normalize #(1.0))")

    # using with a list of several names; only the listed ones come in
    env = Lia.new_env()
    ev("(using Statistics (mean median))", env)
    @test ev("(median #(1 5 3))", env) == 3.0
    @test ev("(mean #(2.0 4.0))", env) == 3.0
    @test_throws Lia.UndefinedSymbolError ev("(quantile #(1.0 2.0) 0.5)", env)

    # (using Mod) brings in everything exported
    @test ev("(using Statistics) (mean #(2.0 4.0))") == 3.0

    # missing module: clear error with the name (using, import-julia, submodule)
    @test occursin("NaoExisteXyz", msg("(import-julia NaoExisteXyz :as n)"))
    @test_throws Lia.ModuleLoadError ev("(using NaoExisteXyz (f))")
    @test_throws Lia.UndefinedSymbolError ev("(import-julia Base.NaoXyz :as n)")

    # the alias is not defined when the module fails
    env = Lia.new_env()
    @test_throws Lia.ModuleLoadError ev("(import-julia NaoExisteXyz :as n)", env)
    @test_throws Lia.UndefinedSymbolError ev("n", env)

    # invalid syntax
    for s in ["(using 42)", "(using LinearAlgebra normalize)", "(using LinearAlgebra (1))",
              "(import-julia LinearAlgebra :as 3)", "(import-julia LinearAlgebra :to la)",
              "(import-julia LinearAlgebra :as la x)", "(import-julia)", "(import-julia Base:Math)",
              "(import-julia Base.)", "(using LinearAlgebra (a) (b))"]
        @test_throws Lia.CompileError ev(s)
    end

    # (using Mod (nonexistent-name)) should give a clear error, but today it only emits a WARNING and returns nothing
    @test_broken (try ev("(using LinearAlgebra (nada-xyz))"); false catch; true end)
end
