using Test
using Lia

@testset "loader (bordas): World Age" begin
    env = new_env()
    # macro definida por macro, usada por outra macro, na mesma carga
    @test load_string("(defmacro a (x) `(+ ,x 1)) (defmacro b (x) `(a (a ,x))) (b 1)", env) == 3
    # redefinir macro vale para as formas seguintes
    @test load_string("(defmacro m1 () 1) (defmacro m1 () 2) (m1)", env) == 2
    # referência adiante dentro de defun (resolvida na chamada)
    @test load_string("(defun f () (g)) (defun g () 9) (f)", env) == 9
    # macro que gera defun, e o uso logo depois
    @test load_string("(defmacro mk (n) `(defun ,n () 5)) (mk five) (five)", env) == 5
    # defmacro e uso dentro do mesmo progn
    @test load_string("(progn (defmacro pm () 3) (pm))", env) == 3
    @test load_string("(defvar v 1) (setf v 2) v", env) == 2
end

@testset "loader (bordas): ambientes isolados" begin
    e1 = new_env(); e2 = new_env()
    load_string("(defvar iso 1)", e1)
    @test load_string("iso", e1) == 1
    @test_throws Lia.UndefinedSymbolError load_string("iso", e2)
end

@testset "REPL (bordas): Tab LaTeX" begin
    @test Lia.latex_completions("\\alpha\\")[2] == "\\"       # nova barra começa outro token
    @test Lia.latex_completions("\\alpha_1") == (String[], "\\alpha_1")
    @test Lia.latex_completions("x\\_1") == (["₁"], "\\_1")
end

@testset "loader (bordas): (load \"arq\")" begin
    mktempdir() do d
        mkpath(joinpath(d, "sub"))
        w(n, s) = write(joinpath(d, n), s)
        # erro aninhado: a mensagem traz a cadeia de arquivos
        w("deep.lisp", "(defvar ok 1)\n(undefined-fn 1)\n")
        w("mid.lisp", "(load \"deep\")\n")
        w("root.lisp", "(defvar a 1)\n(load \"mid\")\n")
        io = IOBuffer()
        @test !load_file(joinpath(d, "root.lisp"), new_env(); err=io)
        msg = String(take!(io))
        @test occursin("root.lisp:2", msg)
        @test occursin("mid.lisp:1", msg)
        @test occursin("deep.lisp:2", msg)
        @test isempty(Lia.LOADING)
        # macro definida no arquivo carregado vale para as formas seguintes
        w("mac.lisp", "(defmacro tres () 3)\n")
        w("usa.lisp", "(load \"mac\")\n(defvar t3 (tres))\n")
        env = new_env()
        @test load_file(joinpath(d, "usa.lisp"), env)
        @test load_string("t3", env) == 3
        # load dentro de defun: avalia na chamada, não na definição
        w("lazy.lisp", "(defvar lazy-ok 5)\n")
        w("defer.lisp", "(defun carrega () (load \"lazy\"))\n")
        env = new_env()
        @test load_file(joinpath(d, "defer.lisp"), env)
        # em tempo de chamada não há arquivo corrente: vale o diretório de trabalho
        @test_throws CompileError load_string("(carrega)", env)
        cd(d) do
            @test load_string("(carrega)", env) === true
        end
        @test load_string("lazy-ok", env) == 5
        @test isempty(Lia.LOADING)
        # mesmo arquivo carregado duas vezes (sem ciclo) é permitido
        w("once.lisp", "(defvar n 0)\n")
        w("twice.lisp", "(load \"once\")\n(load \"once\")\n(defvar done 1)\n")
        @test load_file(joinpath(d, "twice.lisp"), new_env())
        # diamante: A carrega B e C, ambos carregam D
        w("d.lisp", "(defvar dd 1)\n")
        w("b1.lisp", "(load \"d\")\n")
        w("c1x.lisp", "(load \"d\")\n")
        w("a.lisp", "(load \"b1\")\n(load \"c1x\")\n")
        @test load_file(joinpath(d, "a.lisp"), new_env())
        # auto-carga é ciclo
        w("self.lisp", "(load \"self\")\n")
        io = IOBuffer()
        @test !load_file(joinpath(d, "self.lisp"), new_env(); err=io)
        @test occursin("ciclo de inclusão", String(take!(io)))
        @test isempty(Lia.LOADING)
        # sub carrega irmão relativo a si, não ao chamador
        w("sub/x.lisp", "(load \"y\")\n")
        w("sub/y.lisp", "(defvar yy 2)\n")
        w("viax.lisp", "(load \"sub/x\")\n")
        env = new_env()
        @test load_file(joinpath(d, "viax.lisp"), env)
        @test load_string("yy", env) == 2
        # argumentos inválidos
        @test_throws CompileError load_string("(load)")
        @test_throws CompileError load_string("(load \"a\" \"b\")")
        # LOADING limpo depois de falha via load_string
        cd(d) do
            @test_throws CompileError load_string("(load \"deep\")", new_env())
        end
        @test isempty(Lia.LOADING)
    end
end
