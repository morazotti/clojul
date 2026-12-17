using Lia

@testset "special variables: integration" begin
    ev(src, env) = Lia.eval_string(src, env)
    setup = "(declaim (special *x*)) (defvar *x* 1) (defun f () *x*)"

    @testset "closures see the dynamic binding of their caller, not their definer" begin
        env = Lia.new_env(); ev(setup, env)
        @test ev("(let ((g (let ((*x* 2)) (lambda () *x*)))) (g))", env) == 1
        @test ev("(let ((*x* 2)) (let ((g (lambda () (f)))) (g)))", env) == 2
    end

    @testset "a function that rebinds, called from nested contexts" begin
        env = Lia.new_env(); ev(setup, env)
        @test ev("(defun k () (let ((*x* 5)) (f))) (list (k) (f))", env) == Expr(:list, 5, 1)
        @test ev("(let ((*x* 2)) (list (k) (f)))", env) == Expr(:list, 5, 2)
    end

    @testset "setf in an inner let does not leak to the outer binding" begin
        env = Lia.new_env(); ev(setup, env)
        @test ev("(let ((*x* 2)) (let ((*x* 3)) (setf *x* 4)) (f))", env) == 2
        @test ev("(let ((*x* 2)) (dotimes (i 2) (setf *x* (+ *x* 1))) (f))", env) == 4
        @test ev("(let ((*x* 2)) (mapcar (lambda (i) (+ i *x*)) '(1 2)))", env) == [3, 4]
    end

    @testset "a repeated declaim is harmless" begin
        env = Lia.new_env(); ev(setup, env)
        @test ev("(declaim (special *x*)) (f)", env) == 1
    end

    @testset "declaim without defvar: let binds, body reads" begin
        env = Lia.new_env()
        ev("(declaim (special *w*))", env)
        @test ev("(let ((*w* 1)) *w*)", env) == 1
    end

    @testset "many tasks each see the binding at spawn time" begin
        env = Lia.new_env(); ev(setup, env)
        Core.eval(env.mod, :(spawn_all(f, n) = fetch.([Threads.@spawn f() for _ in 1:n])))
        @test ev("(let ((*x* 6)) (spawn-all #'f 8))", env) == fill(6, 8)
        @test ev("(spawn-all #'f 8)", env) == fill(1, 8)
    end

    @testset "AOT: several files share one special" begin
        mktempdir() do dir
            a = joinpath(dir, "a.lisp"); b = joinpath(dir, "b.lisp")
            write(a, "(declaim (special *x*))\n(defvar *x* 1)\n(defun f () *x*)\n")
            write(b, "(declaim (special *x*))\n(defun result () (list (f) (let ((*x* 3)) (f)) (f)))\n")
            m = Module()
            for (src, name) in ((a, "a.jl"), (b, "b.jl"))
                out = joinpath(dir, name)
                Lia.compile_lisp(src; out)
                Base.include(m, out)
            end
            @test Base.invokelatest(Base.invokelatest(getfield, m, :result)) == Expr(:list, 1, 3, 1)
        end
    end
end
