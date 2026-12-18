using Lia

@testset "defgeneric/defmethod (edge cases)" begin
    ev(s, env) = Lia.eval_string(s, env)
    cmp(s, env=Lia.new_env()) = Lia.compile_form(Lia.read_string(s), env)

    @testset "clear MethodError" begin
        env = Lia.new_env()
        ev("(defmethod area ((s string)) 1)", env)
        err = try ev("(area 1)", env); nothing catch e; e end
        @test err isa MethodError
        msg = sprint(showerror, err)
        @test occursin("area", msg) && occursin("Int64", msg)
    end

    @testset "&key and &rest with specialized" begin
        env = Lia.new_env()
        ev("(defmethod k ((x fixnum) &key (y 2)) (+ x y))", env)
        @test ev("(k 1)", env) == 3
        @test_throws MethodError ev("(k \"a\")", env)
        ev("(defmethod r ((x string) &rest xs) (length xs))", env)
        @test ev("(r \"a\" 1 2 3)", env) == 3
        @test_throws MethodError ev("(r 1 2)", env)
    end

    @testset "declare + specializer" begin
        env = Lia.new_env()
        ev("(defmethod d ((x fixnum) y) (declare (double-float y)) (+ x y))", env)
        @test ev("(d 1 2.0)", env) == 3.0
        @test_throws MethodError ev("(d 1 2)", env)
        # the specializer wins over declare
        ev("(defmethod e2 ((x fixnum)) (declare (string x)) x)", env)
        @test ev("(e2 1)", env) == 1
        @test_throws MethodError ev("(e2 \"a\")", env)
    end

    @testset "redefinition and hierarchy" begin
        env = Lia.new_env()
        ev("(defmethod f ((x fixnum)) 1)", env)
        ev("(defmethod f ((x fixnum)) 2)", env)
        @test ev("(f 1)", env) == 2
        ev("(defmethod g ((x number)) :num)", env)
        ev("(defmethod g ((x integer)) :int)", env)
        ev("(defmethod g ((x fixnum)) :fix)", env)
        @test ev("(g 1)", env) == :fix
        @test ev("(g 1.5)", env) == :num
    end

    @testset "parametric types and arrays" begin
        env = Lia.new_env()
        ev("(defmethod p ((v (vector double-float))) :vf)", env)
        ev("(defmethod p ((v (vector fixnum))) :vi)", env)
        ev("(defmethod p ((m (simple-array double-float (* *)))) :mat)", env)
        @test ev("(p [1.0 2.0])", env) == :vf
        @test ev("(p [1 2])", env) == :vi
        @test ev("(p (matrix [[1.0 2.0] [3.0 4.0]]))", env) == :mat
        @test_throws MethodError ev("(p [\"a\"])", env)
    end

    @testset "kebab and interop with Julia types" begin
        env = Lia.new_env()
        ev("(defgeneric my-fn (x) \"doc\")", env)
        ev("(defmethod my-fn ((x big-float)) :bf)", env)
        @test cmp("(defmethod my-fn ((x big-float)) 1)").args[1] == :(my_fn(x::BigFloat))
    end

    @testset "defgeneric" begin
        env = Lia.new_env()
        ev("(defgeneric a (x))", env)
        ev("(defgeneric a (x y))", env)   # repeating is harmless
        ev("(defmethod a ((x fixnum)) 1)", env)
        @test ev("(a 1)", env) == 1
        # defgeneric after the method does not erase the method
        ev("(defgeneric a (x))", env)
        @test ev("(a 1)", env) == 1
        @test_throws Lia.CompileError cmp("(defgeneric 1 (x))")
        @test_throws Lia.CompileError cmp("(defgeneric f x)")
        @test_throws Lia.CompileError cmp("(defmethod f)")
    end

    @testset "form errors" begin
        @test_throws Lia.CompileError cmp("(defmethod 1 ((x t)) 1)")
        @test_throws Lia.CompileError cmp("(defmethod f ((x fixnum y)) 1)")
        @test_throws Lia.CompileError cmp("(defmethod f ((1 fixnum)) 1)")
        @test_throws Lia.CompileError cmp("(defmethod f ((x (eql :a)) &key y) 1)")
        @test_throws Lia.CompileError cmp("(defmethod f :around ((x t)) 1)")
        # the issue says CompileError; today it compiles and fails only at the call (UndefVarError)
        @test_broken (try cmp("(defmethod f ((x t)) (call-next-method))"); false catch e; e isa Lia.CompileError end)
    end

    @testset "empty body and docstring" begin
        env = Lia.new_env()
        ev("(defmethod e ((x fixnum)))", env)
        @test ev("(e 1)", env) === nothing
        ev("(defmethod dd ((x fixnum)) \"doc\" (+ x 1))", env)
        @test ev("(dd 1)", env) == 2
    end
end
