using Lia

@testset "declaim (edge cases)" begin
    ev(s, env) = Lia.eval_string(s, env)

    @testset "ftype only applies to later defuns" begin
        env = Lia.new_env()
        @test ev("(defun a (x) x) (declaim (ftype (function (fixnum) fixnum) a)) (a \"s\")", env) == "s"
        @test ev("(defun a (x) x) (a \"s\")", env) == "s"
    end

    @testset "type error is clear" begin
        env = Lia.new_env()
        ev("(defun f (x) (declare (fixnum x)) x)", env)
        err = try ev("(f \"a\")", env); nothing catch e; e end
        @test err isa MethodError
        msg = sprint(showerror, err)
        @test occursin("String", msg) && occursin("Int", msg)
        ev("(declaim (ftype (function (t) fixnum) h)) (defun h (x) x)", env)
        err = try ev("(h \"a\")", env); nothing catch e; e end
        @test err isa TypeError
        @test err.expected === Int
    end

    @testset "ftype with &rest and &key: only the required ones" begin
        env = Lia.new_env()
        ev("(declaim (ftype (function (fixnum &rest t) fixnum) r)) (defun r (a &rest xs) a)", env)
        @test ev("(r 1 2 3)", env) == 1
        @test_throws MethodError ev("(r \"a\")", env)
        ev("(declaim (ftype (function (fixnum &key (k t)) t) kk)) (defun kk (a &key k) a)", env)
        @test ev("(kk 1)", env) == 1
        @test_throws MethodError ev("(kk \"a\")", env)
    end

    @testset "kebab names and several names per ftype" begin
        env = Lia.new_env()
        ev("(declaim (ftype (function (fixnum) fixnum) my-fn)) (defun my-fn (x) x)", env)
        @test ev("(my-fn 3)", env) == 3
        @test_throws MethodError ev("(my-fn \"a\")", env)
        ev("(declaim (ftype (function (fixnum) fixnum) f1 f2)) (defun f1 (x) x) (defun f2 (x) x)", env)
        @test_throws MethodError ev("(f1 \"a\")", env)
        @test_throws MethodError ev("(f2 \"a\")", env)
    end

    @testset "several parameters and returns" begin
        env = Lia.new_env()
        ev("(declaim (ftype (function (fixnum fixnum) fixnum) two)) (defun two (a b) (+ a b))", env)
        @test ev("(two 1 2)", env) == 3
        @test_throws MethodError ev("(two 1 2.0)", env)
        ev("(declaim (ftype (function (fixnum) double-float) fl)) (defun fl (n) n)", env)
        @test_throws TypeError ev("(fl 1)", env)   # Int is not Float64
        ev("(declaim (ftype (function (fixnum) null) nn)) (defun nn (x) nil)", env)
        @test ev("(nn 1)", env) === nothing
    end

    @testset "ftype with docstring, declare ignore and body with let" begin
        env = Lia.new_env()
        ev("(declaim (ftype (function (fixnum) fixnum) d1)) (defun d1 (x) \"doc\" x)", env)
        @test_throws MethodError ev("(d1 \"a\")", env)
        ev("(declaim (ftype (function (fixnum) fixnum) ff)) (defun ff (x) (declare (ignore x)) 1)", env)
        @test ev("(ff 2)", env) == 1
        @test_throws MethodError ev("(ff \"a\")", env)
        ev("(declaim (ftype (function (fixnum) fixnum) tl)) (defun tl (x) (let ((y x)) y))", env)
        @test ev("(tl 5)", env) == 5
    end

    @testset "redefining without a new ftype keeps the ftype; local declare wins" begin
        env = Lia.new_env()
        ev("(declaim (ftype (function (t) fixnum) z)) (defun z (x) x)", env)
        @test_throws TypeError ev("(z \"a\")", env)
        ev("(defun z (x) x)", env)
        @test_throws TypeError ev("(z \"a\")", env)
    end

    @testset "optimize: qualities and values" begin
        env = Lia.new_env()
        ev("(declaim (optimize (speed 3) (safety 0))) (declaim (ftype (function (t) fixnum) z)) (defun z (x) x)", env)
        @test ev("(z \"a\")", env) == "a"
        for q in ("(safety 2)", "safety", "(safety 3)")
            ev("(declaim (optimize $q)) (defun z (x) x)", env)
            @test_throws TypeError ev("(z \"a\")", env)
        end
        ev("(declaim (optimize (safety 0) (safety 3))) (defun z (x) x)", env)   # the last one wins
        @test_throws TypeError ev("(z \"a\")", env)
        ev("(declaim (optimize (speed 3))) (defun z (x) x)", env)   # speed does not affect safety
        @test_throws TypeError ev("(z \"a\")", env)
    end

    @testset "safety 0 does not turn off parameter types" begin
        env = Lia.new_env()
        ev("(declaim (optimize (safety 0))) (defun p (x) (declare (fixnum x)) x)", env)
        @test_throws MethodError ev("(p \"a\")", env)
    end

    @testset "independent envs" begin
        e1, e2 = Lia.new_env(), Lia.new_env()
        ev("(declaim (optimize (safety 0)))", e1)
        @test Lia.compile_form(Lia.read_string("(the fixnum x)"), e2) == :(x::Int)
    end

    @testset "empty, ignored and invalid declaim" begin
        env = Lia.new_env()
        @test ev("(declaim)", env) === nothing
        @test ev("(declaim (special *x*) (inline foo))", env) === nothing
        @test_throws Lia.CompileError ev("(declaim (ftype (function fixnum fixnum) f))", env)
        @test_throws Lia.CompileError ev("(declaim (ftype (function (fixnum)) f))", env)
        @test_throws Lia.CompileError ev("(declaim (ftype (function (fixnum) fixnum) 3))", env)
        @test_throws Lia.CompileError ev("(declaim (optimize (safety 1.5)))", env)
        @test_throws Lia.CompileError ev("(declaim ())", env)
    end

    @testset "unknown type in ftype warns" begin
        env = Lia.new_env()
        @test_logs (:warn, r"xyzzy") ev("(declaim (ftype (function (xyzzy) t) uk))", env)
    end
end
