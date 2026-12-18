# Restarts: handler-bind, signal, restart-case, with-simple-restart, invoke-restart.
using Test
using Lia

@testset "restarts" begin
    mk() = Lia.new_env()
    ev(env, s) = Lia.eval_string(s, env)

    @testset "classic: handler-bind + restart-case use-value from a deep error" begin
        env = mk()
        ev(env, "(defun parse-item (x) (restart-case (if (< x 0) (error \"negative ~a\" x) (* x 10)) (use-value (v) v)))")
        ev(env, "(defun deep (xs) (mapcar (lambda (x) (parse-item x)) xs))")
        @test ev(env, "(handler-bind ((error (lambda (c) (invoke-restart 'use-value 0)))) (deep (vector 1 -2 3)))") == [10, 0, 30]
        @test ev(env, "(handler-bind ((error (lambda (c) (use-value 7)))) (deep (vector -1)))") == [7]
        @test_throws ErrorException ev(env, "(deep (vector 1 -2))")
    end

    @testset "handler runs without unwinding" begin
        env = mk()
        @test ev(env, "(let ((trace nil)) (handler-case (handler-bind ((error (lambda (c) (setq trace 'handler)))) (unwind-protect (error \"x\") (setq trace (vector trace 'cleanup)))) (error () trace)))") == Any[:handler, :cleanup]
    end

    @testset "signal returns nil when handlers decline; declining goes outward" begin
        env = mk()
        @test ev(env, "(signal \"nobody home\")") === nothing
        @test ev(env, """(let ((l ""))
            (handler-bind ((condition (lambda (c) (setq l (format nil "~a~a" l "outer")))))
              (handler-bind ((condition (lambda (c) (setq l (format nil "~a~a" l "inner")))))
                (signal "x")))
            l)""") == "innerouter"
        @test ev(env, "(let ((n 0)) (handler-bind ((condition (lambda (c) (setq n (+ n 1))))) (signal \"a\") (signal \"b\")) n)") == 2
        ev(env, "(define-condition my-cond (condition) ((v :initform 5)))")
        @test ev(env, "(let ((r nil)) (handler-bind ((my-cond (lambda (c) (setq r (my-cond-v c))))) (signal 'my-cond)) r)") == 5
    end

    @testset "handler-case is innermost: outer handler-bind does not see it" begin
        env = mk()
        @test ev(env, "(let ((seen nil)) (handler-bind ((error (lambda (c) (setq seen t)))) (handler-case (error \"x\") (error () 1))) seen)") === nothing
        @test ev(env, "(handler-case (handler-bind ((type-error (lambda (c) (error \"other\")))) (error \"x\")) (error (e) (format nil \"~a\" e)))") == "x"
    end

    @testset "handler runs with outer handlers only" begin
        env = mk()
        @test ev(env, "(handler-case (handler-bind ((error (lambda (c) (error \"second\")))) (error \"first\")) (error (e) (format nil \"~a\" e)))") == "second"
    end

    @testset "with-simple-restart" begin
        env = mk()
        @test ev(env, "(with-simple-restart (skip \"Skip it ~a\" 1) 42)") == 42
        @test ev(env, "(with-simple-restart (skip \"Skip\") (invoke-restart 'skip) 42)") === nothing
        @test ev(env, "(handler-bind ((error (lambda (c) (invoke-restart 'skip)))) (with-simple-restart (skip \"Skip\") (error \"x\") 1))") === nothing
        @test ev(env, "(with-simple-restart (skip \"Skip it ~a\" 1) (restart-name (first (compute-restarts))))") === :skip
    end

    @testset "invoke-restart of a missing restart" begin
        env = mk()
        r = try; ev(env, "(invoke-restart 'nope)"); catch e; e; end
        @test r isa Lia.BuiltinCondition
        @test occursin("no restart named nope", sprint(showerror, r))
        @test ev(env, "(handler-case (invoke-restart 'nope) (error (e) 'caught))") === :caught
        @test occursin("(available: a)", sprint(showerror, try; ev(env, "(restart-case (invoke-restart 'nope) (a () 1))"); catch e; e; end))
    end

    @testset "restart-case arguments, options and nesting" begin
        env = mk()
        @test ev(env, "(restart-case (invoke-restart 'r 1 2) (r (a b) (+ a b)))") == 3
        @test ev(env, "(restart-case (invoke-restart 'r 1) (r (a &optional b) (vector a b)))") == Any[1, nothing]
        @test ev(env, "(restart-case (invoke-restart 'r 1 2 3) (r (a &rest xs) (vector a xs)))") == Any[1, Any[2, 3]]
        @test ev(env, "(restart-case 5 (r () 0))") == 5
        @test_throws ArgumentError ev(env, "(restart-case (invoke-restart 'r) (r (a) a))")
        @test ev(env, "(restart-case (restart-case (invoke-restart 'outer) (inner () 1)) (outer () 2))") == 2
        @test ev(env, "(restart-case (restart-case (invoke-restart 'r) (r () 1)) (r () 2))") == 1
        @test ev(env, "(restart-case (invoke-restart (find-restart 'r)) (r () 9))") == 9
        @test ev(env, "(find-restart 'zzz)") === nothing
        @test ev(env, "(length (restart-case (compute-restarts) (a () 1) (b () 2)))") == 2
        @test ev(env, "(length (restart-case (compute-restarts) (a () 1 :test (lambda (c) nil))))") == 1
        @test ev(env, "(restart-case (invoke-restart 'r) (r () :report \"do it\" 3))") == 3
        @test_throws Lia.CompileError ev(env, "(restart-case 1 (r))")
    end

    @testset "handler-case does not swallow restart invocations" begin
        env = mk()
        @test ev(env, "(restart-case (handler-case (invoke-restart 'r) (error () 'wrong)) (r () 'right))") === :right
        @test ev(env, "(restart-case (ignore-errors (invoke-restart 'r)) (r () 'right))") === :right
    end

    @testset "return-from through handler-bind / restart-case / handler-case" begin
        env = mk()
        @test ev(env, "(block b (handler-bind ((error (lambda (c) nil))) (return-from b 1)) 2)") == 1
        @test ev(env, "(block b (restart-case (return-from b 1) (r () 0)) 2)") == 1
        @test ev(env, "(block b (handler-case (return-from b 1) (error () 0)) 2)") == 1
        @test ev(env, "(block b (restart-case (invoke-restart 'r) (r () (return-from b 5))) 2)") == 5
        ev(env, "(defun early () (handler-bind ((error (lambda (c) nil))) (restart-case (return-from early 3) (r () 0))))")
        @test ev(env, "(early)") == 3
        @test ev(env, "(dolist (x (vector 1 2 3)) (handler-case (when (= x 2) (return x)) (error () 0)))") == 2
        @test isempty(task_local_storage(:lia_handlers)) && isempty(task_local_storage(:lia_restarts))
    end

    @testset "standard restarts" begin
        env = mk()
        @test ev(env, "(use-value 1)") === nothing
        @test ev(env, "(continue)") === nothing
        @test ev(env, "(restart-case (continue) (continue () 'went))") === :went
        @test ev(env, "(restart-case (store-value 4) (store-value (v) (* v 2)))") == 8
        @test ev(env, "(restart-case (abort) (abort () 'aborted))") === :aborted
        @test_throws Lia.BuiltinCondition ev(env, "(abort)")
        ev(env, "(defun f (x) (if (< x 0) (restart-case (error \"neg\") (continue () 0)) x))")
        @test ev(env, "(handler-bind ((error (lambda (c) (continue)))) (f -1))") == 0
    end

    @testset "warn: muffle-warning and handlers" begin
        env = mk()
        @test ev(env, "(handler-bind ((warning (lambda (c) (muffle-warning)))) (warn \"w\") 7)") == 7
        @test ev(env, "(let ((n 0)) (handler-bind ((warning (lambda (c) (setq n 1) (muffle-warning)))) (warn \"w\")) n)") == 1
        @test ev(env, "(handler-case (warn \"w\") (warning (w) 'caught))") === :caught
        @test_logs ev(env, "(handler-bind ((error (lambda (c) nil))) (warn \"still printed\"))")
    end

    @testset "unhandled error lists the restarts" begin
        env = mk()
        e = try; ev(env, "(restart-case (error \"boom\") (use-value (v) :report \"Use a value.\" v))"); catch e; e; end
        @test e isa ErrorException
        msg = Lia.error_message(e)
        @test occursin("Restarts available", msg)
        @test occursin("(use-value) Use a value.", msg)
        @test Lia.error_message(ErrorException("plain")) == "Error: plain"
    end

    @testset "handlers do not leak out of their extent" begin
        env = mk()
        ev(env, "(handler-bind ((error (lambda (c) nil))) 1)")
        @test isempty(task_local_storage(:lia_handlers))
        try; ev(env, "(handler-bind ((error (lambda (c) nil))) (error \"x\"))"); catch; end
        @test isempty(task_local_storage(:lia_handlers))
        try; ev(env, "(restart-case (error \"x\") (r () 1))"); catch; end
        @test isempty(task_local_storage(:lia_restarts))
    end
end
