using Test

# bin/lia stacks the user's environment (like a venv) on LOAD_PATH after Lia's own.
# Everything runs as a subprocess, with temporary directories and depot.
@testset "user environment (bin/lia)" begin
  withenv("JULIA_LOAD_PATH" => nothing, "JULIA_PROJECT" => nothing) do
    root = dirname(@__DIR__)
    lia = joinpath(root, "bin", "lia")
    hashes() = [hash(read(joinpath(root, f))) for f in ("Project.toml", "Manifest.toml") if isfile(joinpath(root, f))]
    before = hashes()
    uuid = "11111111-2222-3333-4444-555555555555"

    mktempdir() do tmp
        tmp = realpath(tmp)
        depot = joinpath(tmp, "depot"); mkpath(joinpath(depot, "environments", "v$(VERSION.major).$(VERSION.minor)"))
        # local package Foo, installed only in env1/env2 (by path, offline)
        pkg = joinpath(tmp, "Foo"); mkpath(joinpath(pkg, "src"))
        write(joinpath(pkg, "Project.toml"), "name = \"Foo\"\nuuid = \"$uuid\"\nversion = \"0.1.0\"\n")
        write(joinpath(pkg, "src", "Foo.jl"), "module Foo\nanswer() = 42\nend\n")
        function mkenv(name)
            d = joinpath(tmp, name); mkpath(d)
            write(joinpath(d, "Project.toml"), "[deps]\nFoo = \"$uuid\"\n")
            write(joinpath(d, "Manifest.toml"), """
                julia_version = "$VERSION"
                manifest_format = "2.0"

                [[deps.Foo]]
                path = "$(escape_string(pkg))"
                uuid = "$uuid"
                version = "0.1.0"
                """)
            d
        end
        env1 = mkenv("env1"); env2 = mkenv("env2")
        empty = joinpath(tmp, "empty"); mkpath(empty)
        write(joinpath(depot, "environments", "v$(VERSION.major).$(VERSION.minor)", "Project.toml"), "")

        function run_lia(args...; dir=empty, env=())
            withenv("JULIA_DEPOT_PATH" => join([depot; DEPOT_PATH], Sys.iswindows() ? ";" : ":"), env...) do
                last(split(chomp(read(pipeline(setenv(`$lia $args`; dir); stderr=devnull), String)), "\n"))
            end
        end
        foo(args...; kw...) = run_lia(args..., "-e", "(import-julia Foo :as f) (f:answer)"; kw...)
        loadpath(args...; kw...) = run_lia(args..., "-e", "(import-julia Base :as b) b:LOAD_PATH"; kw...)
        userdir(args...; kw...) = run_lia(args..., "-e", "(import-julia Lia :as l) (l:user_env_dir)"; kw...)

        # the package is only visible through the stacked environment
        @test foo("--env=$env1") == "42"
        @test_throws ProcessFailedException foo()

        # resolution order: --env, JULIA_PROJECT (directory or file), Project.toml of the cwd
        @test foo(; env=("JULIA_PROJECT" => env1,)) == "42"
        @test foo(; env=("JULIA_PROJECT" => joinpath(env1, "Project.toml"),)) == "42"
        @test foo(; dir=env1) == "42"
        @test foo("--env=$env1"; env=("JULIA_PROJECT" => empty,), dir=empty) == "42"
        @test_throws ProcessFailedException foo("--env=$empty"; env=("JULIA_PROJECT" => env1,), dir=env1)
        @test_throws ProcessFailedException foo("--env=$(joinpath(tmp, "nope"))")
        # JULIA_PROJECT beats the cwd
        @test userdir(; env=("JULIA_PROJECT" => env1,), dir=env2) == repr(env1)
        @test userdir(; dir=env2) == repr(env2)

        # LOAD_PATH: the user's environment goes right after Lia's ("@")
        @test loadpath("--env=$env1") == "#(\"@\" \"$env1\" \"@v#.#\" \"@stdlib\")"
        @test userdir("--env=$env1") == repr(env1)

        # (using X), a file argument and JuliaProject.toml also see the package
        @test run_lia("--env=$env1", "-e", "(using Foo) (Foo:answer)") == "42"
        script = joinpath(tmp, "s.lisp"); write(script, "(import-julia Foo :as f)\n(print (f:answer))\n")
        @test run_lia("--env=$env1", script) == "42"
        jenv = joinpath(tmp, "jenv"); mkpath(jenv)
        cp(joinpath(env1, "Manifest.toml"), joinpath(jenv, "Manifest.toml"))
        cp(joinpath(env1, "Project.toml"), joinpath(jenv, "JuliaProject.toml"))
        @test foo(; dir=jenv) == "42"
        # the REPL reads the same environment
        repl = withenv("JULIA_DEPOT_PATH" => join([depot; DEPOT_PATH], ":")) do
            write(joinpath(tmp, "in.lisp"), "(import-julia Foo :as f)\n(f:answer)\n")
            read(pipeline(setenv(`$lia --env=$env1`; dir=empty); stdin=joinpath(tmp, "in.lisp"), stderr=devnull), String)
        end
        @test occursin("42", repl)

        # no environment: the global one (@v#.#), LOAD_PATH intact
        @test loadpath() == "#(\"@\" \"@v#.#\" \"@stdlib\")"
        @test userdir() == repr(joinpath(depot, "environments", "v$(VERSION.major).$(VERSION.minor)"))
    end

    # Lia's own Project.toml and Manifest.toml stay untouched
    @test hashes() == before
  end
end
