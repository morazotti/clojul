using Test

# install.sh: installs into a temporary prefix from the local checkout
# (--repo), runs from outside the checkout, reinstalls and uninstalls.
# Pkg.test sets JULIA_LOAD_PATH/JULIA_PROJECT for the sandbox; the installed
# lia must run with a clean environment, as outside the test.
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

        # works outside the checkout
        cd(tmp) do
            @test readchomp(`$lia -e "(+ 1 2)"`) == "3"
            f = joinpath(tmp, "ola.lisp")
            write(f, "(println (* 6 7))\n")
            @test readchomp(`$lia $f`) == "42"
        end

        # idempotent
        @test install()
        @test islink(lia)
        @test readchomp(`$lia -e "(+ 1 2)"`) == "3"

        # relative prefix becomes absolute
        cd(tmp) do
            @test success(pipeline(`bash $script --prefix rel --repo $root`; stdout = devnull, stderr = devnull))
            @test islink(joinpath(tmp, "rel", "bin", "lia"))
        end

        # does not overwrite a foreign file in bin/lia
        other = joinpath(tmp, "other")
        mkpath(joinpath(other, "bin"))
        write(joinpath(other, "bin", "lia"), "meu")
        @test !success(pipeline(`bash $script --prefix $other --repo $root`; stdout = devnull, stderr = devnull))
        @test read(joinpath(other, "bin", "lia"), String) == "meu"

        # uninstall removes link and share; keeps a foreign link
        @test success(pipeline(`bash $script --prefix $prefix --uninstall`; stdout = devnull))
        @test !ispath(lia) && !islink(lia)
        @test !ispath(joinpath(prefix, "share", "lia"))
        @test success(pipeline(`bash $script --prefix $prefix --uninstall`; stdout = devnull))  # again
        @test success(pipeline(`bash $script --prefix $other --uninstall`; stdout = devnull, stderr = devnull))
        @test read(joinpath(other, "bin", "lia"), String) == "meu"

        # errors
        @test !success(pipeline(`bash $script --bogus`; stdout = devnull, stderr = devnull))
        @test !success(pipeline(`bash $script --prefix`; stdout = devnull, stderr = devnull))
        @test !success(pipeline(setenv(`bash $script --prefix $tmp/x --repo $root`, merge(Dict(ENV), Dict("LIA_MIN_JULIA" => "99.0"))); stdout = devnull, stderr = devnull))
        @test !ispath(joinpath(tmp, "x", "bin", "lia"))
    end
  end
end
