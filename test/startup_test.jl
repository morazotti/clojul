using Test
using Lia

# PrecompileTools workload (src/precompile.jl): must not leak state
# to the user nor leave the package dependent on the precompilation environment.

@testset "precompilation: isolation" begin
    # the Warmup module exists (its definitions live in it, by design)
    @test isdefined(Lia, :Warmup)

    # new envs do not inherit defuns/defvars/macros from the workload
    env = new_env()
    @test_throws Exception eval_string("(f 1)", env)
    @test_throws Exception eval_string("*n*", env)
    @test_throws Exception eval_string("(unless2 nil 1)", env)
    @test_throws Exception eval_string("(area 1)", env)
    @test_throws Exception eval_string("(g 1)", env)

    # the user env (Main) does not gain names from the workload
    for s in (:f, :g, :ponto, :area, :unless2)
        @test !isdefined(Main, s)
    end
end

@testset "precompilation: same behavior as cold" begin
    env = new_env()
    @test eval_string("(+ 1 2)", env) == 3
    @test eval_string("(defun f (x) (* x 2)) (f 21)", env) == 42
    @test print_str(eval_string("(mapcar (lambda (a b) (+ a b)) #(1 2 3) #(4 5 6))", env)) ==
          print_str(eval_string("(mapcar (lambda (a b) (+ a b)) #(1 2 3) #(4 5 6))", new_env()))
    # defstruct with the same name as in the workload can be redefined in a new env
    @test eval_string("(defstruct ponto x y) (ponto-x (make-ponto :x 7 :y 1))", new_env()) == 7
    # errors remain errors
    @test_throws Exception eval_string("(car", new_env())
end

@testset "precompilation: history does not write the precompilation HOME" begin
    mktempdir() do d
        withenv("HOME" => d) do
            @test Lia.history_file() == joinpath(d, ".lia_history")
        end
    end
    @test !isdefined(Lia, :HISTORY_FILE)
end

@testset "precompilation: CLI and fresh process" begin
    root = dirname(@__DIR__)
    jl = Base.julia_cmd()
    run_lia(args...; input="") = begin
        out = IOBuffer(); err = IOBuffer()
        p = run(pipeline(`$jl --startup-file=no --project=$root -e $("using Lia; exit(Lia.main(ARGS))") -- $args`;
                         stdin=IOBuffer(input), stdout=out, stderr=err); wait=false)
        wait(p)
        (code=p.exitcode, out=String(take!(out)), err=String(take!(err)))
    end
    depot = join(DEPOT_PATH, ":")   # a new HOME must not hide the depot (precompiled packages)
    mktempdir() do d
        withenv("HOME" => d, "JULIA_DEPOT_PATH" => depot) do
            r = run_lia("-e", "(+ 1 2)")
            @test r.code == 0 && strip(r.out) == "3"
            # nothing from the workload visible in a fresh process
            r = run_lia("-e", "(f 1)")
            @test r.code != 0
            r = run_lia("-e", "*n*")
            @test r.code != 0

            src = joinpath(d, "a.lisp")
            write(src, "(defun f (x) (* x 2))\n(print (f 4))\n")
            r = run_lia(src)
            @test r.code == 0 && occursin("8", r.out)

            r = run_lia("compile", src, "-o", joinpath(d, "out.jl"))
            @test r.code == 0
            @test isfile(joinpath(d, "out.jl"))
        end
    end
end
