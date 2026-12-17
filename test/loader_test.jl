using Test
using Lia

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

@testset "loader: (load \"arq\")" begin
    mktempdir() do d
        mkpath(joinpath(d, "sub"))
        w(n, s) = write(joinpath(d, n), s)
        w("util.lisp", "(defun dobro (x) (* x 2))\n")
        w("main.lisp", "(load \"util\")\n(defvar r (dobro 21))\n")
        env = new_env()
        @test load_file(joinpath(d, "main.lisp"), env)
        @test load_string("r", env) == 42
        # relativo ao arquivo que carrega, com a extensão opcional
        w("sub/a.lisp", "(load \"b.lisp\")\n(defun fa () (fb))\n")
        w("sub/b.lisp", "(defun fb () 7)\n")
        w("top.lisp", "(load \"sub/a\")\n")
        env = new_env()
        @test load_file(joinpath(d, "top.lisp"), env)
        @test load_string("(fa)", env) == 7
        # inexistente
        w("miss.lisp", "(load \"nada\")\n")
        io = IOBuffer()
        @test !load_file(joinpath(d, "miss.lisp"), new_env(); err=io)
        @test occursin("arquivo não encontrado: nada", String(take!(io)))
        # ciclo
        w("c1.lisp", "(load \"c2\")\n")
        w("c2.lisp", "(load \"c1\")\n")
        io = IOBuffer()
        @test !load_file(joinpath(d, "c1.lisp"), new_env(); err=io)
        @test occursin("ciclo de inclusão: c1.lisp -> c2.lisp -> c1.lisp", String(take!(io)))
        # erro dentro do incluído aponta o arquivo e a linha
        w("bad.lisp", "(defvar x 1)\n(foo")
        w("inc.lisp", "(load \"bad\")\n")
        io = IOBuffer()
        @test !load_file(joinpath(d, "inc.lisp"), new_env(); err=io)
        @test occursin("inc.lisp:1", String(take!(io)))
        # sem arquivo corrente: diretório de trabalho
        cd(d) do
            @test load_string("(load \"util\") (dobro 4)", new_env()) == 8
        end
        @test_throws CompileError load_string("(load 1)")
        @test isempty(Lia.LOADING)
    end
end

@testset "loader: compile-form no REPL" begin
    env = new_env()
    x = load_string("(compile-form '(+ 1 2))", env)
    @test x isa Expr
    @test Lia.print_str(x) == ":(1 + 2)"
    # usa o env da sessão: macros já definidos
    load_string("(defmacro dobra (x) `(* 2 ,x))", env)
    @test Lia.print_str(load_string("(compile-form '(dobra 4))", env)) == ":(2 * 4)"
    # não avalia
    load_string("(defvar *n* 0)", env)
    load_string("(compile-form '(setq *n* 5))", env)
    @test load_string("*n*", env) == 0
    @test_throws Lia.CompileError load_string("(compile-form '(if))", env)
    @test_throws Lia.CompileError load_string("(compile-form)", env)
end
