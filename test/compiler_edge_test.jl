using Lia

@testset "compiler: bordas" begin
    ev(src) = Lia.eval_string(src)
    CE = Lia.CompileError

    @testset "aridade e forma inválida" begin
        for src in ["(lambda)", "(if)", "(if 1 2 3 4)", "(let)", "(defun)", "(defun f)",
                    "(defun 1 ())", "(defmacro)", "(defmacro m)", "(quote)", "(quote 1 2)",
                    "(gethash)", "(:a {:a 1} 2 3)", "(cond 1)", "(cond ())", "(setf)",
                    "(setf a 1 b)", "(let ((nil 1)) nil)", "(let (1) 2)", "(lambda (1) 1)",
                    "(dotimes (i) 1)", "(dolist (x) 1)", "(let ((x 1)) (setf (x) 2))",
                    "(-> 3 (lambda (x) x))"]
            @test_throws CE ev(src)
        end
    end

    @testset "lista de parâmetros inválida vira CompileError" begin
        @test_throws CE ev("(lambda (x x) x)")
        @test_throws CE ev("(lambda (&rest a &rest b) 1)")
    end

    @testset "chamada de não-função / indefinido: erro do Julia" begin
        @test_throws Lia.UndefinedSymbolError ev("(nao-definida-xyz)")
        @test_throws MethodError ev("(1 2)")
        @test_throws MethodError ev("(\"s\" 1)")
        @test_throws MethodError ev("(+ 1 \"a\")")
        @test_throws BoundsError ev("(setf (aref #(1 2) 5) 1)")
    end

    @testset "nil / t / let" begin
        @test ev("(let ((x nil)) (if x 1 2))") == 2
        @test ev("(let ((x 1) (x 2)) x)") == 2   # repetido: vale o último
        @test ev("(let* ((x 1) (x (+ x 1))) x)") == 2
        @test ev("(let (a b) #(a b))") == [nothing, nothing]
        @test ev("(cond (1))") == 1
        @test ev("(and nil (error \"nunca\"))") === nothing
        @test ev("(or 1 (error \"nunca\"))") == 1
        @test ev("(if nil (error \"nunca\") 2)") == 2
        @test ev("(progn (defvar t2 1) (let ((t2 2)) t2))") == 2
    end

    @testset "lambda: &optional, &rest, &key" begin
        @test ev("((lambda (&optional a (b a)) #(a b)) 1)") == [1, 1]
        @test ev("((lambda (&optional (a 1) &rest r) #(a r)) 5 6 7)") == Any[5, (6, 7)]
        @test ev("((lambda (&rest r) (length r)))") == 0
        f = ev("(lambda (&key a (b 2)) (+ (if a a 0) b))")
        @test f() == 2 && f(b=5) == 5 && f(a=1, b=5) == 6
        @test ev("((lambda (x) 1 2 3) 0)") == 3
        @test ev("((lambda (x::Number) (* x 2)) 2.5)") == 5.0
    end

    @testset "setf em globais, closures e escopos" begin
        env = Lia.new_env()
        e(s) = Lia.eval_string(s, env)
        e("(defvar *g* 1)")
        @test e("(let ((f (lambda () (setf *g* 7)))) (f) *g*)") == 7
        @test e("(let ((x 2)) (setf *g* x) *g*)") == 2
        @test e("(let ((x 1)) ((lambda () (setf x 5))) x)") == 5
        e("(defun conta () (let ((n 0)) (lambda () (setf n (+ n 1)))))")
        e("(defparameter *c* (conta))")
        @test e("(*c*)") == 1 && e("(*c*)") == 2
        # contadores independentes
        e("(defparameter *d* (conta))")
        @test e("(*d*)") == 1 && e("(*c*)") == 3
        # setf retorna o último valor
        @test e("(let ((a 0) (b 0)) (setf a 1 b 2))") == 2
        # setf em matriz usa índices 1-based
        @test e("(let ((m #2A((1 2) (3 4)))) (setf (aref m 1 2) 9) m)") == [1 9; 3 4]
        @test e("(let ((h (make-hash-table))) (setf (gethash :a h) 1 (gethash :b h) 2) (+ (gethash :a h) (gethash :b h)))") == 3
    end

    @testset "laços" begin
        @test ev("(let ((n 0)) (dotimes (i 0) (setf n 1)) n)") == 0
        @test ev("(dotimes (i 3))") === nothing
        @test ev("(let ((n 0)) (dolist (x #()) (setf n 1)) n)") == 0
        # nil é a lista vazia
        @test ev("(let ((n 0)) (dolist (x nil) (setf n 1)) n)") == 0
        @test ev("(let ((s 0)) (dolist (x #(1 2 3)) (setf s (+ s x))) s)") == 6
        # captura por iteração, também aninhada
        env = Lia.new_env()
        Lia.eval_string("(defparameter *fs* (make-hash-table))", env)
        Lia.eval_string("(dotimes (i 2) (dotimes (j 2) (setf (gethash (+ (* 10 i) j) *fs*) (lambda () (+ (* 10 i) j)))))", env)
        fs = Lia.eval_string("*fs*", env)
        @test sort!([(k, f()) for (k, f) in fs]) == [(0, 0), (1, 1), (10, 10), (11, 11)]
    end

    @testset "macros: bordas" begin
        env = Lia.new_env()
        e(s) = Lia.eval_string(s, env)
        e("(defmacro m-erra (x) (error \"boom\"))")   # erro só na expansão
        @test_throws Exception e("(m-erra 1)")
        e("(defmacro m2 (a b) a)")
        @test_throws CE e("(m2 1)")
        @test_throws CE e("(m2 1 2 3)")
        # macro redefinida vale para formas seguintes
        e("(defmacro mm (x) x)")
        @test e("(mm 1)") == 1
        e("(defmacro mm (x) `(+ ,x 10))")
        @test e("(mm 1)") == 11
        # macro dentro de defun definida antes
        e("(defun usa () (mm 5))")
        @test e("(usa)") == 15
        # macro que gera defun
        e("(defmacro defdobra (n) `(defun ,n (x) (* 2 x)))")
        e("(defdobra d2)")
        @test e("(d2 4)") == 8
        # &optional/&rest em macro
        e("(defmacro soma (&rest xs) `(+ ,@xs))")
        @test e("(soma 1 2 3)") == 6
    end

    @testset "quasiquote: bordas" begin
        @test ev("`(a ,@nil b)") == read_string("(a b)")
        @test ev("`(a ,@'() b)") == read_string("(a b)")
        @test ev("`(,@'(1 2) ,@'(3))") == read_string("(1 2 3)")
        @test ev("`x") === :x && ev("`5") == 5
        @test ev("`(,(+ 1 1))") == read_string("(2)")
        @test_throws CE ev(",x")
        @test_throws CE ev(",@x")
    end

    @testset "arrays e Dict" begin
        @test ev("#3A(((1 2) (3 4)) ((5 6) (7 8)))")[2, 1, 2] == 6   # índices 1-based
        @test size(ev("#3A(((1 2) (3 4)) ((5 6) (7 8)))")) == (2, 2, 2)
        @test ev("#()") == []
        @test ev("{}") == Dict()
        @test ev("(let ((m {:a {:b 1}})) (:b (:a m)))") == 1
        @test ev("(:a {:a nil} 9)") === nothing   # chave presente com nil
        @test ev("(:a {} (+ 1 2))") == 3
        @test ev("{(+ 1 1) :dois}") == Dict(2 => :dois)
        @test ev("(gethash \"k\" (let ((h (make-hash-table))) (setf (gethash \"k\" h) 3) h))") == 3
    end

    @testset "-> e ->> bordas" begin
        @test ev("(-> 1)") == 1 && ev("(->> 1)") == 1
        @test ev("(-> 2 (+))") == 2
        @test ev("(-> 10 (- 1) (- 2))") == 7
        @test ev("(->> 10 (- 1) (- 2))") == 11
        @test ev("(-> 2 (* 3) sqrt)") == sqrt(6)
        @test ev("(-> #(3 1 2) sort first)") == 1
    end

    @testset "CompileError: mensagem" begin
        e = try ev("(if)"); nothing catch err; err end
        @test e isa CE && occursin("if", sprint(showerror, e))
    end
end

@testset "kwargs na chamada: bordas" begin
    ev(s, env=Lia.new_env()) = Lia.eval_string(s, env)
    env = Lia.new_env()
    ev("(defun g (&key (a 1) (b 2)) (list a b))", env)
    ev("(defun k (&key (my-opt 1)) my-opt)", env)
    ev("(defun h (x &optional (y 0) &key (z 0)) (list x y z))", env)
    ev("(defmacro m (&rest r) `(list ,@r))", env)

    @testset "forma do sufixo" begin
        @test ev("(sort #(3 1 2) :rev nil)") == [1, 2, 3]
        @test ev("(sort #(3 1 2) :rev t :by -)") == [1, 2, 3]
        @test ev("(sort '(3 1 2) :rev t)") == [3, 2, 1]
        @test ev("(sort (list 3 1 2) < :rev t)") == Expr(:list, 3, 2, 1)
        @test ev("(-> #(3 1 2) (sort :rev t))") == [3, 2, 1]
        @test ev("(Base.sort #(3 1 2) :rev t)") == [3, 2, 1]
        @test ev("(g :b (+ 1 2))", env) == Expr(:list, 1, 3)
        @test ev("(h 1 :z 3)", env) == Expr(:list, 1, 0, 3)
        @test ev("(h 1 2 :z 3)", env) == Expr(:list, 1, 2, 3)
        @test ev("(k :my-opt 4)", env) == 4          # kebab-case vira snake_case
    end

    @testset "keyword sem par ou fora de posição fica posicional" begin
        @test ev("(list :a :b)") == Expr(:list, :a, :b)
        @test ev("(list 1 :a 2)") == Expr(:list, 1, :a, 2)
        @test_throws MethodError ev("(g :b)", env)      # `:b` vira argumento posicional
        @test_throws MethodError ev("(g :a 1 :b)", env)
    end

    @testset "macros recebem as keywords como dados" begin
        @test ev("(m 1 :a 2)", env) == Expr(:list, 1, :a, 2)
    end

    @testset "kwarg desconhecido ou repetido" begin
        @test_throws MethodError ev("(g :zz 1)", env)
        @test_throws Exception ev("(sort #(3 1 2) :rev t :rev nil)")
    end

    @testset "aliases de sort" begin
        @test ev("(stable-sort #(3 1 2) :rev t)") == [3, 2, 1]
    end

    @testset "funções do usuário com &rest" begin
        ev("(defun rr (&rest r) r)", env)
        # decisão: `(rr 1 :a 2)` chama rr(1; a=2) como qualquer função; &rest não
        # coleta keywords. Para passá-las como dados: `(rr 1 'a 2)` ou `(list ...)`.
        @test_throws MethodError ev("(rr 1 :a 2)", env)
        @test ev("(rr 1 'a 2)", env) == (1, :a, 2)
    end
end
