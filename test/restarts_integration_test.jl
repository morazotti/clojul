using Lia

@testset "restarts: integration" begin
    ev(src, env) = Lia.eval_string(src, env)
    stacks_empty() = isempty(task_local_storage(:lia_handlers)) && isempty(task_local_storage(:lia_restarts))

    @testset "defmethod bodies can signal and establish restarts" begin
        env = Lia.new_env()
        ev("(defstruct item v)", env)
        ev("(defgeneric val (x))", env)
        ev("(defmethod val ((x item)) (restart-case (if (< (item-v x) 0) (error \"neg\") (item-v x)) (use-value (v) v)))", env)
        @test ev("(handler-bind ((error (lambda (c) (use-value 99)))) (val (make-item :v -1)))", env) == 99
        @test ev("(val (make-item :v 4))", env) == 4
    end

    @testset "error inside a handler" begin
        env = Lia.new_env()
        @test ev("(handler-case (handler-bind ((error (lambda (c) (car 1)))) (error \"x\")) (error () 'caught))", env) === :caught
        @test stacks_empty()
        # handler errors out and an outer handler-bind sees the new error, can restart
        @test ev("""(restart-case
                      (handler-bind ((error (lambda (c) (invoke-restart 'r 5))))
                        (handler-bind ((error (lambda (c) (error "second"))))
                          (error "first")))
                      (r (v) v))""", env) == 5
        @test stacks_empty()
    end

    @testset "handler declines then another restarts; nested restarts from handler-bind order" begin
        env = Lia.new_env()
        @test ev("""(restart-case
                      (handler-bind ((error (lambda (c) (invoke-restart 'a))))
                        (handler-bind ((error (lambda (c) nil)))
                          (error "x")))
                      (a () 'from-a))""", env) === Symbol("from-a")
    end

    @testset "native Julia exceptions skip handler-bind but reach handler-case" begin
        env = Lia.new_env()
        @test ev("(let ((seen nil)) (handler-case (handler-bind ((error (lambda (c) (setq seen t)))) (div 1 0)) (arithmetic-error () nil)) seen)", env) === nothing
        @test ev("(handler-case (handler-bind ((error (lambda (c) nil))) (div 1 0)) (error () 'ok))", env) === :ok
        @test stacks_empty()
    end

    @testset "tasks do not inherit handlers/restarts (documented limit)" begin
        env = Lia.new_env()
        Core.eval(env.mod, :(run_in_task(f) = fetch(Threads.@spawn f())))
        r = ev("(handler-bind ((error (lambda (c) (invoke-restart 'r 1)))) (restart-case (run-in-task (lambda () (compute-restarts))) (r () 0)))", env)
        @test isempty(r)
        # an error in a task is not seen by the parent's handler-bind, only by handler-case around fetch
        @test ev("(handler-case (handler-bind ((error (lambda (c) (invoke-restart 'r 1)))) (run-in-task (lambda () (error \"t\")))) (error () 'task-failed))", env) in (:task_failed, Symbol("task-failed"))
        @test stacks_empty()
    end

    @testset "tasks with their own handlers run independently and concurrently" begin
        env = Lia.new_env()
        Core.eval(env.mod, :(spawn_all(f, n) = fetch.([Threads.@spawn f(i) for i in 1:n])))
        ev("(defun work (i) (handler-bind ((error (lambda (c) (use-value i)))) (restart-case (error \"e\") (use-value (v) (* v 2)))))", env)
        @test ev("(spawn-all #'work 16)", env) == [2i for i in 1:16]
        @test stacks_empty()
    end

    @testset "return through nested extents; leaves stacks clean" begin
        env = Lia.new_env()
        @test ev("(block outer (handler-bind ((error (lambda (c) nil))) (restart-case (handler-case (return-from outer 'out) (error () 'no)) (r () 'no2))) 'after)", env) === :out
        @test stacks_empty()
        @test ev("(let ((acc nil)) (dolist (x (vector 1 2 3)) (restart-case (when (= x 2) (invoke-restart 'skip)) (skip () (setq acc x)))) acc)", env) == 2
        @test ev("(loop for x in (vector 1 2 3) collect (handler-case (if (= x 2) (error \"b\") x) (error () 0)))", env) == [1, 0, 3]
        @test stacks_empty()
    end

    # BUG: return-from a block through unwind-protect does not compile
    # ("goto from a try/finally block is not permitted"); with the restart forms, the
    # same happens when an unwind-protect sits inside them.
    @testset "return-from through unwind-protect" begin
        env = Lia.new_env()
        @test ev("(block b (unwind-protect (return-from b 1) nil) 2)", env) == 1
        @test ev("(let ((l nil)) (list (block b (unwind-protect (return-from b 1) (setq l 'clean)) 2) l))", env) == Expr(:list, 1, :clean)
        @test ev("(block b (restart-case (unwind-protect (return-from b 1) nil) (r () 0)) 2)", env) == 1
        @test stacks_empty()
    end

    @testset "unwind-protect cleanup runs when a restart unwinds" begin
        env = Lia.new_env()
        @test ev("(let ((log nil)) (restart-case (unwind-protect (invoke-restart 'r) (setq log 'cleaned)) (r () nil)) log)", env) === :cleaned
    end

    @testset "restart stack restored after restart invocation from nested function" begin
        env = Lia.new_env()
        ev("(defun inner () (restart-case (invoke-restart 'outer-r 3) (inner-r () 0)))", env)
        @test ev("(list (restart-case (inner) (outer-r (v) v)) (length (compute-restarts)))", env) == Expr(:list, 3, 0)
    end

    @testset "AOT: new forms compile and run" begin
        mktempdir() do dir
            f = joinpath(dir, "r.lisp")
            write(f, """
            (defun parse-item (x) (restart-case (if (< x 0) (error "neg") (* x 10)) (use-value (v) v)))
            (defun run (xs) (handler-bind ((error (lambda (c) (use-value 0)))) (mapcar #'parse-item xs)))
            (defun simple () (with-simple-restart (skip "Skip") (invoke-restart 'skip) 1))
            """)
            env = Lia.new_env()
            Lia.include_lisp(env, f)
            @test ev("(run (vector 1 -1 2))", env) == [10, 0, 20]
            @test ev("(simple)", env) === nothing
        end
    end
end
