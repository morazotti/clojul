using Lia

@testset "defgeneric/defmethod" begin
    cmp(src, env=Lia.new_env()) = Lia.compile_form(read_string(src), env)
    ev(src, env) = Lia.eval_string(src, env)

    @testset "emite assinatura especializada" begin
        @test cmp("(defmethod area ((s circle)) 1)").args[1] == :(area(s::Circle))
        @test cmp("(defmethod f ((x fixnum) (y double-float) z) 1)").args[1] == :(f(x::Int, y::Float64, z))
        @test cmp("(defmethod f ((x t) (y nil)) 1)").args[1] == :(f(x::Any, y::Nothing))
        @test cmp("(defmethod f ((v (vector double-float))) 1)").args[1] == :(f(v::Vector{Float64}))
        @test cmp("(defmethod f ((s my-shape)) 1)").args[1] == :(f(s::MyShape))
    end

    @testset "despacho por tipo e vários argumentos" begin
        env = Lia.new_env()
        ev("(defgeneric describe (x) \"descreve\")", env)
        ev("(defmethod describe ((x fixnum)) :int)", env)
        ev("(defmethod describe ((x string)) :str)", env)
        ev("(defmethod describe ((x nil)) :nothing)", env)
        ev("(defmethod describe ((x t)) :any)", env)
        @test ev("(describe 1)", env) == :int
        @test ev("(describe \"a\")", env) == :str
        @test ev("(describe nil)", env) == :nothing
        @test ev("(describe 1.5)", env) == :any
        ev("(defmethod combine ((a fixnum) (b string)) :is)", env)
        ev("(defmethod combine ((a string) (b fixnum)) :si)", env)
        ev("(defmethod combine ((a fixnum) (b fixnum)) :ii)", env)
        @test ev("(combine 1 \"x\")", env) == :is
        @test ev("(combine \"x\" 1)", env) == :si
        @test ev("(combine 1 2)", env) == :ii
    end

    @testset "método ausente dá MethodError" begin
        env = Lia.new_env()
        ev("(defgeneric g (x))", env)
        @test_throws MethodError ev("(g 1)", env)
        ev("(defmethod g ((x fixnum)) x)", env)
        @test_throws MethodError ev("(g \"a\")", env)
        @test_throws MethodError ev("(g 1 2)", env)
    end

    @testset "corpo, opcionais e erros" begin
        env = Lia.new_env()
        ev("(defmethod h ((x fixnum) &optional (y 10)) (+ x y))", env)
        @test ev("(h 1)", env) == 11
        @test ev("(h 1 2)", env) == 3
        @test_throws Lia.CompileError cmp("(defmethod f ((x (eql 1))) 1)")
        @test_throws Lia.CompileError cmp("(defmethod f :before ((x t)) 1)")
        @test_throws Lia.CompileError cmp("(defmethod f ((x)) 1)")
        @test_throws Lia.CompileError cmp("(defgeneric f)")
    end
end
