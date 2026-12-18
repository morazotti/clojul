using Test

# lia--add / --rm / --status / --env act on the user's environment, never on Lia's.
# Subprocess, temporary directories and depot, local package by path (offline).
@testset "package forms (lia--add ...)" begin
  withenv("JULIA_LOAD_PATH" => nothing, "JULIA_PROJECT" => nothing, "JULIA_PKG_OFFLINE" => "true") do
    root = dirname(@__DIR__)
    lia = joinpath(root, "bin", "lia")
    hashes() = [hash(read(joinpath(root, f))) for f in ("Project.toml", "Manifest.toml") if isfile(joinpath(root, f))]
    before = hashes()

    mktempdir() do tmp
        tmp = realpath(tmp)
        genv = joinpath(tmp, "depot", "environments", "v$(VERSION.major).$(VERSION.minor)")
        depot = joinpath(tmp, "depot"); mkpath(genv)   # so @v#.# resolves into the temporary depot
        write(joinpath(genv, "Project.toml"), "")
        pkg = joinpath(tmp, "Foo"); mkpath(joinpath(pkg, "src"))
        write(joinpath(pkg, "Project.toml"), "name = \"Foo\"\nuuid = \"11111111-2222-3333-4444-555555555555\"\nversion = \"0.1.0\"\n")
        write(joinpath(pkg, "src", "Foo.jl"), "module Foo\nanswer() = 42\nend\n")
        git(args...) = run(pipeline(`git -C $pkg -c user.name=t -c user.email=t@t $args`; stdout=devnull))
        git("init", "-q"); git("add", "-A"); git("commit", "-qm", "init")
        envdir = joinpath(tmp, "env"); mkpath(envdir)
        write(joinpath(envdir, "Project.toml"), "")

        function run_lia(expr; dir=envdir, global_env=false)
            cmd = global_env ? `$lia -e $expr` : `$lia --env=$envdir -e $expr`
            withenv("JULIA_DEPOT_PATH" => join([depot; DEPOT_PATH], ":")) do
                read(pipeline(setenv(cmd; dir); stderr=devnull), String)
            end
        end
        lastline(s) = last(split(chomp(s), "\n"))
        active = "(import-julia Base :as b) (b:active_project)"

        # add by path: installs in the user's environment and loads in the same session
        out = run_lia("(lia--add Foo :path $(repr(pkg))) (using Foo) (Foo:answer)")
        @test lastline(out) == "42"
        @test occursin("Foo", read(joinpath(envdir, "Project.toml"), String))

        # status lists only the user's environment
        st = run_lia("(lia--status)")
        @test occursin(joinpath(envdir, "Project.toml"), st)
        @test occursin("Foo", st)
        @test !occursin("LinearAlgebra", st)

        # the active project is the same before and after, also after an error
        @test lastline(run_lia("(lia--status) $active")) == lastline(run_lia(active))
        @test lastline(run_lia("(lia--add Foo :path $(repr(pkg))) $active")) == lastline(run_lia(active))
        @test_throws ProcessFailedException run_lia("(lia--add NoSuchPkgAnywhere)")
        @test lastline(run_lia("(ignore-errors (lia--add NoSuchPkgAnywhere)) $active")) == lastline(run_lia(active))

        # :url/:rev (git repo, offline), update, resolve, instantiate act on the user's environment
        run_lia("(lia--rm Foo)")
        run_lia("(lia--add Foo :url $(repr(pkg)) :rev \"master\")")
        @test lastline(run_lia("(using Foo) (Foo:answer)")) == "42"
        @test occursin("Foo", read(joinpath(envdir, "Project.toml"), String))
        for form in ("(lia--update)", "(lia--update Foo)", "(lia--update \"Foo\")", "(lia--resolve)", "(lia--instantiate)")
            @test lastline(run_lia("$form $active")) == lastline(run_lia(active))
        end
        rm(joinpath(envdir, "Manifest.toml"))
        run_lia("(lia--instantiate)")
        @test isfile(joinpath(envdir, "Manifest.toml"))
        @test lastline(run_lia("(using Foo) (Foo:answer)")) == "42"
        @test_throws ProcessFailedException run_lia("(lia--add Foo :version \"0.1.0\")")  # not in a registry

        # string names, lia--env, lia--rm
        @test lastline(run_lia("(lia--env)")) == repr(envdir)
        run_lia("(lia--rm \"Foo\")")
        @test !occursin("Foo", read(joinpath(envdir, "Project.toml"), String))
        @test_throws ProcessFailedException run_lia("(using Foo)")

        # no environment: the global @v#.# (in the temporary depot)
        run_lia("(lia--add Foo :path $(repr(pkg)))"; global_env=true, dir=tmp)
        @test occursin("Foo", read(joinpath(genv, "Project.toml"), String))

        # form errors are CompileErrors, not Pkg ones
        @test_throws ProcessFailedException run_lia("(lia--add Foo :bogus 1)")
        @test_throws ProcessFailedException run_lia("(lia--status 1)")
    end

    # Lia's own Project.toml and Manifest.toml stay untouched
    @test hashes() == before
  end
end
