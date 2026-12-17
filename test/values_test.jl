using Lia

@testset "multiple values" begin
    ev(src) = Lia.eval_string(src)
    @test ev("(values 1 2)") == (1, 2)
    @test ev("(values 5)") == 5
    @test ev("(values)") === nothing
    @test ev("(multiple-value-bind (q r) (values 7 2) #(q r))") == [7, 2]
    @test ev("(multiple-value-bind (q r) (divrem 7 2) #(q r))") == [3, 1]
    @test ev("(multiple-value-bind (a b c) (values 1 2) #(a b c))") == [1, 2, nothing]
    @test ev("(multiple-value-bind (a) (values 1 2 3) a)") == 1
    @test ev("(multiple-value-bind (a b) 9 #(a b))") == [9, nothing]
    @test ev("(multiple-value-bind (a b) (values) #(a b))") == [nothing, nothing]
    @test ev("(multiple-value-bind () (values 1 2) 3)") == 3
    @test ev("(multiple-value-list (values 1 2 3))") == [1, 2, 3]
    @test ev("(multiple-value-list (values))") == []
    @test ev("(multiple-value-list 4)") == [4]
    @test ev("(nth-value 1 (values 10 20))") == 20
    @test ev("(nth-value 0 (values 10 20))") == 10
    @test ev("(nth-value 5 (values 10 20))") === nothing
    @test ev("(multiple-value-call + (values 1 2) (values 3 4) 5)") == 15
    @test_throws Lia.CompileError ev("(multiple-value-bind (a 1) (values 1 2) a)")
end
