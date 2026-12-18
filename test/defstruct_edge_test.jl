using Test
using Lia

@testset "defstruct edge" begin
    mk() = Lia.new_env()
    ev(env, s) = Lia.eval_string(s, env)

    @testset "return and hyphenated names" begin
        env = mk()
        @test ev(env, "(defstruct ponto-3d (eixo-x 1 :type fixnum) eixo-y)") == Symbol("ponto-3d")
        @test ev(env, "(ponto-3d-eixo-x (make-ponto-3d))") == 1
        # hyphenated slot: the :eixo-y key of make-NAME must work (kebab → snake)
        @test ev(env, "(ponto-3d-eixo-y (make-ponto-3d :eixo-y 7))") == 7
        @test ev(env, "(ponto-3d-p (make-ponto-3d))") === true
    end

    @testset "docstring and options" begin
        env = mk()
        ev(env, "(defstruct (a1 (:mutable nil)) \"doc\" x)")
        @test ev(env, "(a1-x (make-a1 :x 4))") == 4
        @test_throws Lia.CompileError ev(env, "(setf (a1-x (make-a1)) 1)")
        ev(env, "(defstruct (a2 (:conc-name nil) (:mutable t)) campo2)")
        @test ev(env, "(campo2 (make-a2 :campo2 9))") == 9
        @test ev(env, "(let ((o (make-a2))) (setf (campo2 o) 3) (campo2 o))") == 3
        @test_throws Lia.CompileError ev(env, "(defstruct (a3 (:bogus 1)) x)")
        @test_throws Lia.CompileError ev(env, "(defstruct 5 x)")
        @test_throws Lia.CompileError ev(env, "(defstruct (a4) (x :foo 1))")
        @test_throws Lia.CompileError ev(env, "(defstruct)")
    end

    @testset "default values and constructor" begin
        env = mk()
        ev(env, "(defstruct d (a (+ 1 2) :type fixnum) (b \"s\"))")
        @test ev(env, "(d-a (make-d))") == 3
        @test ev(env, "(d-b (make-d))") == "s"
        @test ev(env, "(d-a (make-d :a 10))") == 10
        @test_throws Exception ev(env, "(make-d :zzz 1)")
        @test_throws ArgumentError ev(env, "(make-d 1 2)")
        @test_throws InexactError ev(env, "(make-d :a 1.5)")
    end

    @testset "setf: type, return, multiple" begin
        env = mk()
        ev(env, "(defstruct (m (:mutable t)) (n 0 :type fixnum) (s 1.0 :type double-float))")
        @test_throws Exception ev(env, "(let ((o (make-m))) (setf (m-n o) \"x\"))")
        @test ev(env, "(let ((o (make-m))) (setf (m-n o) 4))") == 4
        @test ev(env, "(let ((o (make-m))) (setf (m-n o) 1 (m-s o) 2.5) (+ (m-n o) (m-s o)))") == 3.5
        @test ev(env, "(let ((o (make-m))) (setf (m-n o) (+ (m-n o) 1)) (m-n o))") == 1
        # mutation visible through another reference
        @test ev(env, "(let* ((o (make-m)) (p o)) (setf (m-n o) 8) (m-n p))") == 8
    end

    @testset "immutable, wrong accessor" begin
        env = mk()
        ev(env, "(defstruct im x)")
        @test_throws Exception ev(env, "(im-x 5)")
        @test_throws MethodError ev(env, "(im-x (make-im) 2)")
        @test_throws Lia.CompileError ev(env, "(setf (im-x) 1)")
    end

    @testset "use as type" begin
        env = mk()
        ev(env, "(defstruct pt (x 0 :type fixnum))")
        ev(env, "(defstruct (ln (:mutable t)) (a (make-pt) :type pt))")
        @test ev(env, "(pt-x (ln-a (make-ln)))") == 0
        @test_throws MethodError ev(env, "(make-ln :a 3)")
        @test ev(env, "(defun g (p::pt) (pt-x p))  (g (make-pt :x 6))") == 6
        @test_throws MethodError ev(env, "(g 1)")
        @test ev(env, "(let ((v (vector (make-pt :x 1) (make-pt :x 2)))) (map (lambda (p::pt) (pt-x p)) v))") == [1, 2]
    end

    @testset "redefinition and envs" begin
        env = mk()
        ev(env, "(defstruct r1 x)")
        @test_throws Lia.CompileError ev(env, "(defstruct r1 (x 0 :type fixnum))")
        @test_throws Lia.CompileError ev(env, "(defstruct (r1 (:mutable t)) x)")
        # same form, after a failure, still works
        @test ev(env, "(r1-x (make-r1 :x 2))") == 2
    end
end
