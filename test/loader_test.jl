using Test
using Clojul

@testset "loader: find_source (.lisp)" begin
    mktempdir() do d
        mkpath(joinpath(d, "foo"))
        for f in ["foo/a.lisp", "foo/b.txt"]
            write(joinpath(d, f), "(+ 1 2)\n")
        end
        @test find_source("foo/a"; dirs=[d]) == joinpath(d, "foo/a.lisp")
        @test find_source("foo/a.lisp"; dirs=[d]) == joinpath(d, "foo/a.lisp")
        @test find_source("foo/b"; dirs=[d]) === nothing
        @test find_source("foo/b.txt"; dirs=[d]) === nothing   # só .lisp
        @test find_source("foo/nada"; dirs=[d]) === nothing
    end
end

@testset "loader: uma forma de topo por vez (World Age)" begin
    env = new_env()
    # defmacro e defun usados nas formas seguintes, no mesmo texto
    src = """
    (defmacro twice (x) `(progn ,x ,x))
    (defvar n 0)
    (defun bump () (twice (setf n (+ n 1))) n)
    (bump)
    """
    @test load_string(src, env) == 2
    @test load_string("(defun f (x) (* x 2)) (f (f 5))", env) == 20
    @test load_string("", env) === nothing
    @test load_string("; só comentário\n#| bloco |#", env) === nothing
    # a forma boa é avaliada mesmo se uma posterior não pode ser lida
    env2 = new_env()
    @test_throws ReaderError load_string("(defvar k 7) (", env2)
    @test load_string("k", env2) == 7
end

@testset "loader: load_file" begin
    mktempdir() do d
        f(n, s) = (p = joinpath(d, n); write(p, s); p)
        env = new_env()
        @test load_file(f("ok.lisp", "(defmacro m (x) x)\n(defun g () (m 4))\n(defvar r (g))\n"), env)
        @test load_string("r", env) == 4
        @test load_file(f("vazio.lisp", ""), env)
        @test load_file(f("crlf.lisp", "(defvar w\r\n 5)\r\n"), env)
        @test load_file(f("com.lisp", "; só comentário\n"), env)

        err = IOBuffer()
        @test !load_file(joinpath(d, "nao-existe.lisp"), env; err)
        @test occursin("não encontrado", String(take!(err)))

        # erro de execução: arquivo:linha da forma; para na primeira falha
        p = f("e.lisp", "\n; c\n(defvar a1 1)\n\n(foo-indefinida)\n(defvar b1 2)\n")
        @test !load_file(p, env; err)
        @test occursin("e.lisp:5: ", String(take!(err)))
        @test !Base.invokelatest(isdefined, env.mod, :b1)

        # erro de compilação
        @test !load_file(f("c.lisp", "(defun)\n"), env; err)
        @test occursin("c.lisp:1: Erro de compilação", String(take!(err)))

        # erro de leitura: arquivo:linha:coluna; o que veio antes foi avaliado
        p = f("r.lisp", "(defvar q1 1)\n(+ 1 2))\n")
        @test !load_file(p, env; err)
        @test occursin("r.lisp:2:", String(take!(err)))
        @test Base.invokelatest(isdefined, env.mod, :q1)
    end
end
