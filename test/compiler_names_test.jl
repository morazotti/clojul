using Clojul

# Nomes no Expr gerado: o do usuário passa intacto (kebab -> snake, sem #N);
# temporárias do compilador são gensyms; captura e shadowing.
@testset "compiler: nomes, gensym, captura, shadowing" begin
    cmp(src) = Clojul.compile_form(read_string(src), Clojul.new_env())
    ev(src, env=Clojul.new_env()) = Clojul.eval_string(src, env)

    # símbolos (de qualquer profundidade) de um Expr
    function syms(x, acc=Symbol[])
        x isa Symbol && push!(acc, x)
        x isa Expr && foreach(a -> syms(a, acc), x.args)
        acc
    end
    gensyms(x) = [s for s in syms(x) if occursin('#', String(s))]

    @testset "dotimes/dolist: i e s do usuário intactos" begin
        ex = cmp("(let ((s 0)) (dotimes (i 3) (setf s (+ s i))) s)")
        @test isempty(gensyms(ex))
        @test :i in syms(ex) && :s in syms(ex)
        loop = ex.args[2].args[findfirst(a -> a isa Expr && a.head === :for, ex.args[2].args)]
        @test loop.args[1] == Expr(:(=), :i, Expr(:call, :(:), 0, Expr(:call, :-, 3, 1)))
        ex = cmp("(dolist (x-y v) (f x-y))")
        @test isempty(gensyms(ex)) && :x_y in syms(ex)
        @test ex.head === :for && ex.args[1].args[1] === :x_y
    end

    @testset "temporárias são gensyms com nome legível" begin
        for (src, base) in [("(and (f) (g))", "and_val"), ("(or (f) (g))", "or_val"),
                            ("(cond ((f)) (t 1))", "cond_val")]
            gs = gensyms(cmp(src))
            @test !isempty(gs) && all(g -> startswith(String(g), "#") && occursin(base, String(g)), gs)
        end
        # let paralelo com dependência: temporárias; os nomes do usuário ficam
        ex = cmp("(let ((a 1) (b a)) b)")
        gs = gensyms(ex)
        @test length(unique(gs)) == 2
        @test :a in syms(ex) && :b in syms(ex)
        # sem dependência entre os bindings: nenhuma temporária
        @test isempty(gensyms(cmp("(let ((a 1) (b 2)) b)")))
        # duas expansões não reaproveitam o nome
        @test only(unique(gensyms(cmp("(and (f) (g))")))) != only(unique(gensyms(cmp("(and (f) (g))"))))
        # a temporária não captura o nome do usuário: (and x ...) com x = and_val
        @test ev("(let ((and-val 5)) (and (+ and-val 1) and-val))") == 5
        @test ev("(let ((a 1)) (let ((a 2) (b a)) (+ (* 10 a) b)))") == 21
    end

    @testset "captura de variável do laço por lambda" begin
        env = Clojul.new_env()
        ev("(defparameter *fs* (make-hash-table))", env)
        ev("(dotimes (i 3) (setf (gethash i *fs*) (lambda () (* i 10))))", env)
        @test [f() for (_, f) in sort!(collect(ev("*fs*", env)); by=first)] == [0, 10, 20]
        # modificar a variável depois não afeta a captura da iteração seguinte
        ev("(defparameter *gs* (make-hash-table))", env)
        ev("(dolist (x #(:a :b)) (setf (gethash x *gs*) (lambda () x)) (setf x :z))", env)
        @test sort!([f() for (_, f) in ev("*gs*", env)]) == [:z, :z]
        # lambda dentro de let dentro do laço captura ambos
        @test ev("(let ((out (make-hash-table))) (dotimes (i 2) (let ((j (* i 5))) (setf (gethash i out) (lambda () (+ i j))))) (+ ((gethash 0 out)) ((gethash 1 out))))") == 6
    end

    @testset "shadowing em let aninhado" begin
        @test ev("(let ((x 1)) (let ((x (+ x 1))) (let ((x (* x 10))) x)))") == 20
        @test ev("(let ((x 1)) (let ((y x)) (let ((x 5)) (+ x y))))") == 6
        # externo intocado depois do interno
        @test ev("(let ((x 1)) (let ((x 2)) x) x)") == 1
        # let* encadeado reaproveitando o nome
        @test ev("(let* ((x 1) (x (+ x 1)) (x (* x 3))) x)") == 6
        # parâmetro de lambda sombreia o local, e dotimes sombreia ambos
        @test ev("(let ((i 100)) (dotimes (i 2)) i)") == 100
        @test ev("(let ((x 1)) (dolist (x #(5 6)) x) x)") == 1
        # local com nome de forma especial sombreia a forma
        @test ev("(let ((list (lambda (a) a))) (list 3))") == 3
        @test ev("(let ((when (lambda (a b) (+ a b)))) (when 1 2))") == 3
        # nome kebab sombreado: my-x e my_x são o mesmo identificador no Julia
        @test ev("(let ((my-x 1)) (let ((my-x 2)) my-x))") == 2
    end

    @testset "setf: forma do Expr" begin
        @test cmp("(let ((v #(1 2))) (setf (aref v 1) 9))").args[2].args[end] ==
              Expr(:(=), Expr(:ref, :v, 1), 9)
        ex = cmp("(setf (gethash :k h) 1)")
        @test ex == Expr(:(=), Expr(:ref, :h, QuoteNode(:k)), 1)
        # global dentro de defun declara `global`; local de mesmo nome, não
        env = Clojul.new_env()
        ev("(defvar *n* 0)", env)
        @test Clojul.compile_form(read_string("(setf *n* 1)"), env).head === :block
        @test Clojul.compile_form(read_string("(let ((*n* 0)) (setf *n* 1))"), env).args[2].args[end] ==
              Expr(:(=), Symbol("*n*"), 1)
        # setf de dois places devolve bloco, na ordem
        @test cmp("(setf a 1 b 2)") == Expr(:block, Expr(:(=), :a, 1), Expr(:(=), :b, 2))
    end

    @testset "Dict e -> no Expr" begin
        @test cmp("{}") == Expr(:call, GlobalRef(Base, :Dict))
        @test cmp("(:k m)") == Expr(:call, GlobalRef(Base, :get), :m, QuoteNode(:k), nothing)
        @test cmp("(-> x (f a) g)") == Expr(:call, :g, Expr(:call, :f, :x, :a))
        @test cmp("(->> x (f a))") == Expr(:call, :f, :a, :x)
        @test ev("(let ((m {:a 1})) (setf (gethash :b m) 2) (+ (:a m) (:b m)))") == 3
    end
end
