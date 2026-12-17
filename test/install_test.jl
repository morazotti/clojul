using Test

# install.sh: instala num prefixo temporário a partir do checkout local
# (--repo), roda de fora do checkout, reinstala e desinstala.
# O Pkg.test define JULIA_LOAD_PATH/JULIA_PROJECT para o sandbox; o lia
# instalado deve rodar com o ambiente limpo, como fora do teste.
@testset "install.sh" begin
  withenv("JULIA_LOAD_PATH" => nothing, "JULIA_PROJECT" => nothing) do
    root = dirname(@__DIR__)
    script = joinpath(root, "install.sh")
    mktempdir() do tmp
        prefix = joinpath(tmp, "pfx")
        lia = joinpath(prefix, "bin", "lia")
        install() = success(pipeline(`bash $script --prefix $prefix --repo $root`; stdout = devnull, stderr = devnull))

        @test install()
        @test islink(lia)
        @test isfile(joinpath(prefix, "share", "lia", "Project.toml"))

        # funciona fora do checkout
        cd(tmp) do
            @test readchomp(`$lia -e "(+ 1 2)"`) == "3"
            f = joinpath(tmp, "ola.lisp")
            write(f, "(println (* 6 7))\n")
            @test readchomp(`$lia $f`) == "42"
        end

        # idempotente
        @test install()
        @test islink(lia)
        @test readchomp(`$lia -e "(+ 1 2)"`) == "3"

        # prefixo relativo vira absoluto
        cd(tmp) do
            @test success(pipeline(`bash $script --prefix rel --repo $root`; stdout = devnull, stderr = devnull))
            @test islink(joinpath(tmp, "rel", "bin", "lia"))
        end

        # não sobrescreve arquivo alheio em bin/lia
        other = joinpath(tmp, "other")
        mkpath(joinpath(other, "bin"))
        write(joinpath(other, "bin", "lia"), "meu")
        @test !success(pipeline(`bash $script --prefix $other --repo $root`; stdout = devnull, stderr = devnull))
        @test read(joinpath(other, "bin", "lia"), String) == "meu"

        # desinstalar remove link e share; mantém link alheio
        @test success(pipeline(`bash $script --prefix $prefix --uninstall`; stdout = devnull))
        @test !ispath(lia) && !islink(lia)
        @test !ispath(joinpath(prefix, "share", "lia"))
        @test success(pipeline(`bash $script --prefix $prefix --uninstall`; stdout = devnull))  # de novo
        @test success(pipeline(`bash $script --prefix $other --uninstall`; stdout = devnull, stderr = devnull))
        @test read(joinpath(other, "bin", "lia"), String) == "meu"

        # erros
        @test !success(pipeline(`bash $script --bogus`; stdout = devnull, stderr = devnull))
        @test !success(pipeline(`bash $script --prefix`; stdout = devnull, stderr = devnull))
        @test !success(pipeline(setenv(`bash $script --prefix $tmp/x --repo $root`, merge(Dict(ENV), Dict("LIA_MIN_JULIA" => "99.0"))); stdout = devnull, stderr = devnull))
        @test !ispath(joinpath(tmp, "x", "bin", "lia"))
    end
  end
end
