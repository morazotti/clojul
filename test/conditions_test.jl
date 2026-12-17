using Test
using Lia

@testset "conditions" begin
    mk() = Lia.new_env()
    ev(env, s) = Lia.eval_string(s, env)

    @testset "error and handler-case" begin
        env = mk()
        @test ev(env, "(handler-case (error \"boom ~a\" 1) (error (e) (format nil \"caught: ~a\" e)))") == "caught: boom 1"
        @test ev(env, "(handler-case (error \"x\") (simple-error () 1))") == 1
        @test ev(env, "(handler-case (error \"x\") (condition () 2))") == 2
        @test ev(env, "(handler-case (error \"x\") (t () 3))") == 3
        @test ev(env, "(handler-case (error \"x\") ((or type-error simple-error) () 4))") == 4
        @test ev(env, "(handler-case 5 (error () 0))") == 5
        @test ev(env, "(handler-case (error \"x\") (type-error () 1) (error () 2))") == 2
        @test_throws ErrorException ev(env, "(handler-case (error \"x\") (type-error () 1))")
        @test_throws ErrorException ev(env, "(handler-case (handler-case (error \"x\") (type-error () 1)) (arithmetic-error () 2))")
        @test ev(env, "(handler-case (handler-case (error \"x\") (type-error () 1)) (simple-error () 2))") == 2
        @test_throws ArgumentError ev(env, "(error 5)")
    end

    @testset "Julia errors map to CL types" begin
        env = mk()
        @test ev(env, "(handler-case (+ 1 \"a\") (type-error () 'te))") === :te
        @test ev(env, "(handler-case (div 1 0) (arithmetic-error () 'ae))") === :ae
        @test ev(env, "(handler-case (div 1 0) (division-by-zero () 'dz))") === :dz
        @test ev(env, "(handler-case (div 1 0) (error () 'e))") === :e
        @test ev(env, "(handler-case (aref (vector 1 2) 5) (error () 'e))") === :e
        @test ev(env, "(handler-case (aref (vector 1 2) 5) (index-error () 'ie))") === :ie
        @test ev(env, "(handler-case (div 1 0) (DivideError () 'jl))") === :jl
        @test_throws BoundsError ev(env, "(handler-case (aref (vector 1 2) 5) (arithmetic-error () 'ae))")
        @test ev(env, "(handler-case (error 'type-error :datum 1) (type-error () 'ok))") === :ok
        @test ev(env, "(handler-case (error 'simple-error :format-control \"n=~a\" :format-arguments (vector 3)) (error (e) (format nil \"~a\" e)))") == "n=3"
    end

    @testset "define-condition" begin
        env = mk()
        ev(env, "(define-condition my-error (error) ((code :initform 7 :reader my-code) (msg :initform \"m\" :type string)) (:report \"my error happened\"))")
        @test ev(env, "(handler-case (error 'my-error :code 3) (my-error (e) (my-code e)))") == 3
        @test ev(env, "(handler-case (error 'my-error) (error (e) (my-error-msg e)))") == "m"
        @test ev(env, "(handler-case (error (make-my-error :code 9)) (my-error (e) (my-error-code e)))") == 9
        @test ev(env, "(handler-case (error 'my-error) (error (e) (format nil \"~a\" e)))") == "my error happened"
        ev(env, "(define-condition sub-error (my-error) ())")
        @test ev(env, "(handler-case (error 'sub-error) (my-error () 'parent))") === :parent
        ev(env, "(define-condition odd () ())")
        @test ev(env, "(handler-case (error 'odd) (condition () 'c))") === :c
        @test_throws Lia.CompileError ev(env, "(define-condition bad (error) ((a :initarg :b)))")
        @test_throws Lia.CompileError ev(env, "(define-condition bad2 (error) () (:foo 1))")
        ev(env, "(define-condition rep (error) ((n :initform 1)) (:report (lambda (c s) (format s \"n is ~a\" (rep-n c)))))")
        @test ev(env, "(handler-case (error 'rep) (error (e) (format nil \"~a\" e)))") == "n is 1"
    end

    @testset "unwind-protect" begin
        env = mk()
        @test ev(env, "(let ((x 0)) (handler-case (unwind-protect (error \"x\") (setq x 1)) (error () x)))") == 1
        @test ev(env, "(let ((x 0)) (unwind-protect (setq x 5) (setq x (+ x 1))) x)") == 6
        @test ev(env, "(unwind-protect 42 1 2)") == 42
        @test_throws ErrorException ev(env, "(unwind-protect (error \"x\") 1)")
    end

    @testset "ignore-errors" begin
        env = mk()
        @test ev(env, "(ignore-errors (error \"x\"))") === nothing
        @test ev(env, "(ignore-errors (div 1 0))") === nothing
        @test ev(env, "(ignore-errors 3)") == 3
    end

    @testset "assert" begin
        env = mk()
        @test ev(env, "(assert (= 1 1))") === nothing
        @test_throws ErrorException ev(env, "(assert (= 1 2))")
        @test ev(env, "(handler-case (assert (= 1 2)) (error (e) (format nil \"~a\" e)))") == "assertion failed: (= 1 2)"
        @test ev(env, "(handler-case (assert nil () \"bad ~a\" 9) (error (e) (format nil \"~a\" e)))") == "bad 9"
        @test ev(env, "(handler-case (assert nil \"worse ~a\" 1) (error (e) (format nil \"~a\" e)))") == "worse 1"
    end

    @testset ":no-error and warn" begin
        env = mk()
        @test ev(env, "(handler-case 5 (error () 0) (:no-error (v) (* v 2)))") == 10
        @test ev(env, "(handler-case (error \"x\") (error () 0) (:no-error (v) (* v 2)))") == 0
        @test_throws Lia.CompileError ev(env, "(handler-case 1 (:no-error (v) v) (error () 0))")
        @test_throws Lia.CompileError ev(env, "(handler-case 1 (error))")
        @test_logs ev(env, "(warn \"careful ~a\" 1)")
    end
end
