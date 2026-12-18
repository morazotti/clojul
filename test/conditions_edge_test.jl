using Test
using Lia

@testset "conditions edge" begin
    ev(env, s) = Lia.eval_string(s, env)

    @testset "unwind-protect with non-matching handler" begin
        env = Lia.new_env()
        ev(env, "(defvar *log* nil)")
        @test_throws ErrorException ev(env, "(handler-case (unwind-protect (error \"x\") (setq *log* 'cleaned)) (type-error () 0))")
        @test ev(env, "*log*") === :cleaned
    end

    @testset "cleanup order of nested unwind-protect" begin
        env = Lia.new_env()
        @test ev(env, "(let ((l 0)) (handler-case (unwind-protect (unwind-protect (error \"x\") (setq l (+ (* l 10) 1))) (setq l (+ (* l 10) 2))) (error () l)))") == 12
    end

    @testset "handler var scope and rethrow from clause body" begin
        env = Lia.new_env()
        @test ev(env, "(let ((e 10)) (handler-case (error \"x\") (error (e) 1)) e)") == 10
        @test_throws ErrorException ev(env, "(handler-case (error \"a\") (error (e) (error \"b\")))")
        @test ev(env, "(handler-case (handler-case (error \"a\") (error (e) (error \"b\"))) (error (e) (format nil \"~a\" e)))") == "b"
    end

    @testset "conditions inside functions" begin
        env = Lia.new_env()
        ev(env, "(define-condition neg (error) ((v :initform 0 :reader neg-v)))")
        ev(env, "(defun check (n) (if (< n 0) (error 'neg :v n) n))")
        @test ev(env, "(handler-case (check 5) (neg (e) -1))") == 5
        @test ev(env, "(handler-case (check -3) (neg (e) (neg-v e)))") == -3
        @test ev(env, "(handler-case (check -3) (type-error () 0) (error () 99))") == 99
        @test ev(env, "(ignore-errors (check -1))") === nothing
        @test_throws Exception ev(env, "(check -1)")
    end

    @testset "assert and ignore-errors edge" begin
        env = Lia.new_env()
        @test ev(env, "(handler-case (assert (> 1 2) () \"need ~a\" :big) (error (e) (format nil \"~a\" e)))") == "need big"
        @test ev(env, "(ignore-errors (assert nil))") === nothing
        @test ev(env, "(ignore-errors)") === nothing
    end
end
