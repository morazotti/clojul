using Test
using Lia

# Workload de PrecompileTools (src/precompile.jl): não pode vazar estado
# para o usuário nem deixar o pacote dependente do ambiente da pré-compilação.

@testset "pré-compilação: isolamento" begin
    # o módulo Warmup existe (suas definições ficam nele, por desenho)
    @test isdefined(Lia, :Warmup)

    # envs novos não herdam defuns/defvars/macros do workload
    env = new_env()
    @test_throws Exception eval_string("(f 1)", env)
    @test_throws Exception eval_string("*n*", env)
    @test_throws Exception eval_string("(unless2 nil 1)", env)
    @test_throws Exception eval_string("(area 1)", env)
    @test_throws Exception eval_string("(g 1)", env)

    # o env do usuário (Main) não ganha nomes do workload
    for s in (:f, :g, :ponto, :area, :unless2)
        @test !isdefined(Main, s)
    end
end

@testset "pré-compilação: comportamento igual a frio" begin
    env = new_env()
    @test eval_string("(+ 1 2)", env) == 3
    @test eval_string("(defun f (x) (* x 2)) (f 21)", env) == 42
    @test print_str(eval_string("(mapcar (lambda (a b) (+ a b)) #(1 2 3) #(4 5 6))", env)) ==
          print_str(eval_string("(mapcar (lambda (a b) (+ a b)) #(1 2 3) #(4 5 6))", new_env()))
    # defstruct com o mesmo nome do workload pode ser redefinido num env novo
    @test eval_string("(defstruct ponto x y) (ponto-x (make-ponto :x 7 :y 1))", new_env()) == 7
    # erros continuam sendo erros
    @test_throws Exception eval_string("(car", new_env())
end

@testset "pré-compilação: histórico não grava HOME da pré-compilação" begin
    mktempdir() do d
        withenv("HOME" => d) do
            @test Lia.history_file() == joinpath(d, ".lia_history")
        end
    end
    @test !isdefined(Lia, :HISTORY_FILE)
end

@testset "pré-compilação: CLI e processo novo" begin
    root = dirname(@__DIR__)
    jl = Base.julia_cmd()
    run_lia(args...; input="") = begin
        out = IOBuffer(); err = IOBuffer()
        p = run(pipeline(`$jl --startup-file=no --project=$root -e $("using Lia; exit(Lia.main(ARGS))") -- $args`;
                         stdin=IOBuffer(input), stdout=out, stderr=err); wait=false)
        wait(p)
        (code=p.exitcode, out=String(take!(out)), err=String(take!(err)))
    end
    depot = join(DEPOT_PATH, ":")   # HOME novo não pode esconder o depot (pacotes pré-compilados)
    mktempdir() do d
        withenv("HOME" => d, "JULIA_DEPOT_PATH" => depot) do
            r = run_lia("-e", "(+ 1 2)")
            @test r.code == 0 && strip(r.out) == "3"
            # nada do workload visível num processo novo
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
