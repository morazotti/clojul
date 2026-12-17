using Test
using Clojul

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
    @test_throws UndefVarError load_string("iso", e2)
end

@testset "REPL (bordas): Tab LaTeX" begin
    @test Clojul.latex_completions("\\alpha\\")[2] == "\\"       # nova barra começa outro token
    @test Clojul.latex_completions("\\alpha_1") == (String[], "\\alpha_1")
    @test Clojul.latex_completions("x\\_1") == (["₁"], "\\_1")
end
