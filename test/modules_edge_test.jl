using Test
using Lia
using LinearAlgebra, Statistics

@testset "using / import-julia: bordas" begin
    ev(src, env=Lia.new_env()) = Lia.eval_string(src, env)
    msg(src) = try ev(src); "" catch e; sprint(showerror, e) end

    # alias de módulo da stdlib e de submódulo pontuado
    @test ev("(import-julia Statistics :as st) (st:mean #(1.0 2.0 3.0))") == 2.0
    @test ev("(import-julia Base.Math :as m) (m:sin 0.0)") == 0.0

    # reimportar com o mesmo alias é idempotente; o alias é o próprio módulo
    env = Lia.new_env()
    ev("(import-julia LinearAlgebra :as la)", env)
    @test ev("(import-julia LinearAlgebra :as la)", env) isa Module
    @test ev("la", env) === parentmodule(LinearAlgebra.norm)
    @test ev("(la:norm #(3.0 4.0))", env) == 5.0

    # alias usado como valor de função
    @test ev("(import-julia LinearAlgebra :as la) (let ((f la:norm)) (f #(6.0 8.0)))") == 10.0

    # isolamento: alias/using de um env não vaza para outro
    @test_throws Lia.UndefinedSymbolError ev("(la:norm #(3.0 4.0))")
    ev("(using LinearAlgebra (normalize))")
    @test_throws Lia.UndefinedSymbolError ev("(normalize #(1.0))")

    # using com lista de vários nomes; só os listados entram
    env = Lia.new_env()
    ev("(using Statistics (mean median))", env)
    @test ev("(median #(1 5 3))", env) == 3.0
    @test ev("(mean #(2.0 4.0))", env) == 3.0
    @test_throws Lia.UndefinedSymbolError ev("(quantile #(1.0 2.0) 0.5)", env)

    # (using Mod) traz todos os exportados
    @test ev("(using Statistics) (mean #(2.0 4.0))") == 3.0

    # módulo ausente: erro claro com o nome (using, import-julia, submódulo)
    @test occursin("NaoExisteXyz", msg("(import-julia NaoExisteXyz :as n)"))
    @test_throws Lia.ModuleLoadError ev("(using NaoExisteXyz (f))")
    @test_throws Lia.UndefinedSymbolError ev("(import-julia Base.NaoXyz :as n)")

    # alias não é definido quando o módulo falha
    env = Lia.new_env()
    @test_throws Lia.ModuleLoadError ev("(import-julia NaoExisteXyz :as n)", env)
    @test_throws Lia.UndefinedSymbolError ev("n", env)

    # sintaxe inválida
    for s in ["(using 42)", "(using LinearAlgebra normalize)", "(using LinearAlgebra (1))",
              "(import-julia LinearAlgebra :as 3)", "(import-julia LinearAlgebra :to la)",
              "(import-julia LinearAlgebra :as la x)", "(import-julia)", "(import-julia Base:Math)",
              "(import-julia Base.)", "(using LinearAlgebra (a) (b))"]
        @test_throws Lia.CompileError ev(s)
    end

    # (using Mod (nome-inexistente)) deveria dar erro claro, mas hoje só emite WARNING e devolve nothing
    @test_broken (try ev("(using LinearAlgebra (nada-xyz))"); false catch; true end)
end
