using Lia

@testset "special variables (ScopedValue)" begin
    ev(src, env) = Lia.eval_string(src, env)
    newenv() = (env = Lia.new_env(); Core.eval(env.mod, :(spawn_f(f) = fetch(Threads.@spawn f()))); env)
    setup = "(declaim (special *x*)) (defvar *x* 1) (defun f () *x*)"

    @testset "let rebinds and restores" begin
        env = newenv(); ev(setup, env)
        @test ev("(let ((*x* 2)) (f))", env) == 2
        @test ev("(f)", env) == 1
        @test ev("(list (let ((*x* 2)) (let ((*x* 3)) (f))) (f))", env) == Expr(:list, 3, 1)
    end

    @testset "let is parallel, let* is sequential" begin
        env = newenv(); ev(setup, env)
        @test ev("(let ((*x* 5) (y *x*)) (list y (f)))", env) == Expr(:list, 1, 5)
        @test ev("(let* ((a 1) (*x* (+ a 1)) (b *x*)) (list a b (f)))", env) == Expr(:list, 1, 2, 2)
    end

    @testset "setf affects only the dynamic binding" begin
        env = newenv(); ev(setup, env)
        @test ev("(let ((*x* 2)) (setf *x* 7) (f))", env) == 7
        @test ev("(f)", env) == 1
        ev("(setf *x* 9)", env)
        @test ev("(f)", env) == 9
    end

    @testset "restores on non-local exit" begin
        env = newenv(); ev(setup, env)
        @test_throws Exception ev("(let ((*x* 2)) (error \"boom\"))", env)
        @test ev("(f)", env) == 1
    end

    @testset "tasks inherit the binding" begin
        env = newenv(); ev(setup, env)
        @test ev("(let ((*x* 4)) (spawn-f #'f))", env) == 4
        @test ev("(spawn-f #'f)", env) == 1
    end

    @testset "defparameter on a defined special sets its value" begin
        env = newenv(); ev(setup, env)
        ev("(defparameter *x* 10)", env)
        @test ev("(f)", env) == 10
        ev("(defvar *x* 11)", env)   # defvar does not redefine
        @test ev("(f)", env) == 10
    end

    @testset "undeclared variables stay ordinary globals" begin
        env = newenv()
        ev("(defvar *y* 1) (defun g () *y*)", env)
        ex = Lia.compile_form(Lia.read_string("(let ((*y* 2)) (g))"), env)
        @test !occursin("ScopedValue", string(ex)) && !occursin("with", string(ex))
        @test ev("(let ((*y* 2)) (g))", env) == 1   # lexical let: the global is untouched
        @test !occursin("ScopedValue", string(Lia.compile_form(Lia.read_string("(defvar *z* 1)"), env)))
    end

    @testset "lexical shadowing by parameters" begin
        env = newenv(); ev(setup, env)
        @test ev("((lambda (*x*) *x*) 8)", env) == 8
    end

    @testset "AOT" begin
        mktempdir() do dir
            src = joinpath(dir, "sp.lisp")
            write(src, """
            (declaim (special *x*))
            (defvar *x* 1)
            (defun f () *x*)
            (defun result () (list (f) (let ((*x* 2)) (f)) (f)))
            """)
            out = joinpath(dir, "sp.jl")
            Lia.compile_lisp(src; out)
            m = Module()
            Base.include(m, out)
            @test Base.invokelatest(Base.invokelatest(getfield, m, :result)) == Expr(:list, 1, 2, 1)
        end
    end
end
