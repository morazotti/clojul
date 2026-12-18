using Lia

@testset "declaim" begin
    cmp(src, env=Lia.new_env()) = Lia.compile_form(read_string(src), env)

    @testset "declare fixnum becomes ::Int" begin
        @test cmp("(defun f (x) (declare (fixnum x)) x)") == cmp("(defun f (x::fixnum) x)")
        env = Lia.new_env()
        Lia.eval_string("(defun f (x) (declare (fixnum x)) (* 2 x))", env)
        @test Lia.eval_string("(f 4)", env) == 8
        @test_throws MethodError Lia.eval_string("(f \"a\")", env)
        @test_throws MethodError Lia.eval_string("(f 1.5)", env)
    end

    @testset "without declarations nothing changes" begin
        @test cmp("(defun f (x) (* 2 x))").args[1] == :(f(x))
        env = Lia.new_env()
        @test Lia.eval_string("(declaim (inline f)) (defun f (x) x) (f \"s\")", env) == "s"
    end

    @testset "ftype types parameters and return" begin
        env = Lia.new_env()
        Lia.eval_string("(declaim (ftype (function (fixnum) double-float) f))", env)
        ex = cmp("(defun f (n) (* 1.5 n))", env)
        @test ex.args[1] == :(f(n::Int))
        @test ex.args[2].args[end] isa Expr && ex.args[2].args[end].head === :(::)
        Lia.eval_string("(defun f (n) (* 1.5 n))", env)
        @test Lia.eval_string("(f 2)", env) === 3.0
        @test_throws MethodError Lia.eval_string("(f \"a\")", env)
        Lia.eval_string("(defun g (n) n)", env)   # without ftype: free
        @test Lia.eval_string("(g \"a\")", env) == "a"
    end

    @testset "wrong return gives TypeError" begin
        env = Lia.new_env()
        Lia.eval_string("(declaim (ftype (function (t) fixnum) h)) (defun h (x) x)", env)
        @test Lia.eval_string("(h 3)", env) == 3
        @test_throws TypeError Lia.eval_string("(h \"a\")", env)
    end

    @testset "declare wins over ftype" begin
        env = Lia.new_env()
        Lia.eval_string("(declaim (ftype (function (fixnum) t) k)) (defun k (x) (declare (double-float x)) x)", env)
        @test Lia.eval_string("(k 1.5)", env) == 1.5
        @test_throws MethodError Lia.eval_string("(k 1)", env)
    end

    @testset "ftype with &optional and return *" begin
        env = Lia.new_env()
        Lia.eval_string("(declaim (ftype (function (fixnum &optional t) *) m)) (defun m (a &optional (b 1)) (+ a b))", env)
        @test Lia.eval_string("(m 1)", env) == 2
        @test_throws MethodError Lia.eval_string("(m \"a\")", env)
    end

    @testset "safety 0 turns off assertions" begin
        env = Lia.new_env()
        Lia.eval_string("(declaim (optimize (safety 0)) (ftype (function (t) fixnum) h))", env)
        ex = cmp("(defun h (x) x)", env)
        @test !(ex.args[2].args[end] isa Expr && ex.args[2].args[end].head === :(::))
        Lia.eval_string("(defun h (x) x)", env)
        @test Lia.eval_string("(h \"a\")", env) == "a"
        @test cmp("(the fixnum x)", env) == :x
        Lia.eval_string("(declaim (optimize (safety 1)))", env)
        @test cmp("(the fixnum x)", env) == :(x::Int)
    end

    @testset "errors" begin
        @test_throws Lia.CompileError cmp("(declaim 3)")
        @test_throws Lia.CompileError cmp("(declaim (ftype))")
        @test_throws Lia.CompileError cmp("(declaim (ftype fixnum f))")
        @test_throws Lia.CompileError cmp("(declaim (optimize (safety x)))")
    end
end
