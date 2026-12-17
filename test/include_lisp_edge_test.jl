using Test
using Lia

# Bordas de include_lisp / @include_lisp (abv.3): erros, (load) aninhado e
# circular, macros entre arquivos, módulos distintos, caminhos, e um pacote
# real precompilado (Pkg.develop + using), com invalidação ao editar um .lisp.
@testset "include_lisp (bordas)" begin
    host() = (m = Module(:Host); Core.eval(m, :(using Lia)); m)
    inc(m, p) = Lia.include_lisp(m, p)

    mktempdir() do tmp
        w(name, s) = (p = joinpath(tmp, name); mkpath(dirname(p)); write(p, s); p)

        @testset "caminho com e sem extensão; relativo ao cwd" begin
            w("a.lisp", "(defun a1 () 1)\n")
            m = host(); inc(m, joinpath(tmp, "a.lisp"))
            @test Core.eval(m, :(a1())) == 1
            m = host(); inc(m, joinpath(tmp, "a"))
            @test Core.eval(m, :(a1())) == 1
            cd(tmp) do
                m = host(); inc(m, "a.lisp")
                @test Core.eval(m, :(a1())) == 1
            end
        end

        @testset "retorna nothing; arquivo vazio e só comentários" begin
            m = host()
            @test inc(m, w("vazio.lisp", "")) === nothing
            @test inc(m, w("coment.lisp", "; nada\n#| bloco |#\n")) === nothing
        end

        @testset "(load) aninhado em vários níveis" begin
            w("n/c.lisp", "(defun c () 1)\n")
            w("n/b.lisp", "(load \"c\")\n(defun b () (+ 10 (c)))\n")
            w("n/a.lisp", "(load \"b\")\n(defun a () (+ 100 (b)))\n")
            m = host(); inc(m, joinpath(tmp, "n", "a"))
            @test Core.eval(m, :(a())) == 111
        end

        @testset "(load) do mesmo arquivo duas vezes não duplica" begin
            w("d/u.lisp", "(defvar contador 0)\n(setf contador (+ contador 1))\n")
            w("d/x.lisp", "(load \"u\")\n(defun x () 1)\n")
            w("d/y.lisp", "(load \"u\")\n(load \"x\")\n(defun y () contador)\n")
            m = host(); inc(m, joinpath(tmp, "d", "y"))
            @test Core.eval(m, :(y())) == 1
        end

        @testset "(load) circular e (load) ausente dão CompileError" begin
            w("circ/p.lisp", "(load \"q\")\n")
            w("circ/q.lisp", "(load \"p\")\n")
            @test_throws Lia.CompileError inc(host(), joinpath(tmp, "circ", "p"))
            w("aus.lisp", "(load \"nao-existe\")\n")
            err = try inc(host(), joinpath(tmp, "aus.lisp")) catch e e end
            @test err isa Lia.CompileError
        end

        @testset "macros definidas num arquivo valem no que carrega" begin
            w("mac/m.lisp", "(defmacro triplo (x) `(* 3 ,x))\n(defmacro dup (x) `(triplo (+ ,x ,x)))\n")
            w("mac/u.lisp", "(load \"m\")\n(defun g (x) (dup x))\n")
            m = host(); inc(m, joinpath(tmp, "mac", "u"))
            @test Core.eval(m, :(g(2))) == 12
        end

        @testset "erros: leitura, forma inválida, símbolo indefinido" begin
            err = try inc(host(), w("e1.lisp", "(defun f (x) x)\n)\n")) catch e e end
            @test err isa Lia.CompileError || err isa Lia.ReaderError
            err = try inc(host(), w("e2.lisp", "(defun)\n")) catch e e end
            @test err isa Lia.CompileError
            @test occursin("e2.lisp", sprint(showerror, err)) || occursin("e2.lisp", string(err.msg))
            # erro num arquivo carregado cita o arquivo carregado
            w("e/in.lisp", "(defun ok () 1)\n(defun (\n")
            w("e/out.lisp", "(load \"in\")\n")
            err = try inc(host(), joinpath(tmp, "e", "out")) catch e e end
            @test err isa Lia.CompileError
            @test occursin("in.lisp", err.msg)
        end

        @testset "erro em tempo de avaliação aparece na chamada, não depois" begin
            w("rt.lisp", "(defun boom () (error \"x\"))\n(boom)\n")
            @test_throws Exception inc(host(), joinpath(tmp, "rt.lisp"))
        end

        @testset "módulos isolados: mesmo .lisp em dois módulos" begin
            w("iso.lisp", "(defvar estado 0)\n(defun bump () (setf estado (+ estado 1)))\n")
            m1, m2 = host(), host()
            inc(m1, joinpath(tmp, "iso")); inc(m2, joinpath(tmp, "iso"))
            Core.eval(m1, :(bump())); Core.eval(m1, :(bump()))
            @test Core.eval(m1, :(estado)) == 2
            @test Core.eval(m2, :(estado)) == 0
        end

        @testset "definições anteriores no módulo são preservadas" begin
            m = host()
            Core.eval(m, :(julia_fn(x) = x + 100))
            inc(m, w("usa.lisp", "(defun h (x) (julia-fn x))\n"))
            @test Core.eval(m, :(h(1))) == 101
        end

        @testset "tipos: defstruct e defmethod via include_lisp" begin
            m = host()
            inc(m, w("ty.lisp", """
                (defstruct pt (x 0 :type fixnum))
                (defmethod desc ((p pt)) :pt)
                (defmethod desc ((x fixnum)) :int)
                """))
            @test Core.eval(m, :(desc(make_pt(; x=1)))) == :pt
            @test Core.eval(m, :(desc(1))) == :int
        end

        @testset "@include_lisp: relativo ao arquivo, subdiretório, e erro de literal" begin
            w("pk/lisp/sub/z.lisp", "(defun z () 26)\n")
            w("pk/host.jl", """
                module HostSub
                using Lia
                @include_lisp "lisp/sub/z.lisp"
                end
                """)
            Base.include(Main, joinpath(tmp, "pk", "host.jl"))
            @test Base.invokelatest(() -> Main.HostSub.z()) == 26
            @test_throws LoadError Core.eval(Module(:X), :(using Lia; @include_lisp 42))
            @test_throws Exception Core.eval(Module(:X2), :(using Lia; p = "a.lisp"; @include_lisp p))
        end
    end
end

@testset "include_lisp: pacote real com Pkg" begin
    julia = Base.julia_cmd()
    lia = abspath(joinpath(@__DIR__, ".."))
    mktempdir() do tmp
        depot = joinpath(tmp, "depot"); mkpath(depot)
        pkg = joinpath(tmp, "MeuPkg")
        mkpath(joinpath(pkg, "src", "lisp"))
        write(joinpath(pkg, "Project.toml"), """
            name = "MeuPkg"
            uuid = "a1b2c3d4-0000-4000-8000-00000000abcd"
            version = "0.1.0"

            [deps]
            Lia = "bec4d8c6-0c3c-47e3-b52e-7dacd1c71795"
            """)
        write(joinpath(pkg, "src", "MeuPkg.jl"), """
            module MeuPkg
            using Lia
            @include_lisp "lisp/main.lisp"
            export dobro
            end
            """)
        main = joinpath(pkg, "src", "lisp", "main.lisp")
        write(main, "(defun dobro (x) (* 2 x))\n")
        # Pkg.test exporta JULIA_LOAD_PATH/JULIA_PROJECT do ambiente de teste; o filho não pode herdá-los
        base = Dict(k => v for (k, v) in ENV if k ∉ ("JULIA_LOAD_PATH", "JULIA_PROJECT"))
        pkgenv = Dict(base..., "JULIA_DEPOT_PATH" => depot * ":" * join(DEPOT_PATH, ":"))
        run_jl(code) = read(pipeline(setenv(`$julia --startup-file=no --project=$pkg -e $code`, pkgenv); stderr=devnull), String)
        setup = "using Pkg; Pkg.develop(path=$(repr(lia))); Pkg.instantiate()"
        read(pipeline(setenv(`$julia --startup-file=no --project=$pkg -e $setup`, pkgenv); stderr=devnull), String)

        @test strip(run_jl("using MeuPkg; println(dobro(4))")) == "8"
        # segundo carregamento usa o cache: não recompila o .lisp
        @test strip(run_jl("using MeuPkg; println(dobro(5))")) == "10"
        # editar o .lisp invalida a precompilação
        write(main, "(defun dobro (x) (* 3 x))\n")
        @test strip(run_jl("using MeuPkg; println(dobro(4))")) == "12"
        # erro no .lisp: o using falha com mensagem que cita o arquivo
        write(main, "(defun dobro (x)\n")
        errf = joinpath(tmp, "err.txt")
        ok = success(pipeline(setenv(`$julia --startup-file=no --project=$pkg -e "using MeuPkg"`, pkgenv); stderr=errf))
        @test !ok
        @test occursin("main.lisp", read(errf, String))
    end
end
