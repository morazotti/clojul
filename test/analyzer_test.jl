using Clojul

@testset "analyzer" begin
    an(s, globals=Sym[]; kw...) = analyze(read_string(s), Env(globals); kw...)
    err(s, globals=Sym[]) = try; an(s, globals); nothing; catch e; e isa AnalyzerError ? e.msg : rethrow(); end
    S = Sym

    @testset "constantes e símbolos" begin
        @test an("42") == Const(42) && an(":k") == Const(keyword("k"))
        @test an("nil") == Const(nothing) && an("\"s\"") == Const("s")
        @test an("x", [S("x")]) == VarRef(S("x"))
        @test occursin("não foi possível resolver", err("foo"))
        @test occursin("foo", err("(+ foo 1)", [S("+")]))
        @test an("(quote (a b))").value == read_string("(a b)")
        @test an("'x").value == S("x")
        @test an("()").value == list()
        @test occursin("quote", err("(quote)"))
        @test an("[1 2]") isa VectorNode && an("{1 2}") isa MapNode && an("#{1}") isa SetNode
    end

    @testset "if / do" begin
        n = an("(if true 1 2)")
        @test n isa If && n.then == Const(1) && n.else_ == Const(2)
        @test an("(if true 1)").else_ == Const(nothing)
        @test occursin("if espera", err("(if 1)"))
        @test an("(do)") == Const(nothing)
        d = an("(do 1 2 3)")
        @test d isa Do && length(d.body) == 3
    end

    @testset "let e escopo" begin
        n = an("(let [a 1 b a] b)")
        @test n isa Let && length(n.bindings) == 2
        @test n.bindings[2][2] isa LocalRef && n.bindings[2][2].binding === n.bindings[1][1]
        @test n.body isa LocalRef && n.body.binding === n.bindings[2][1]
        # sombreamento: ids distintos
        s = an("(let [a 1] (let [a 2] a))")
        @test s.body.body.binding === s.body.bindings[1][1]
        @test s.body.body.binding !== s.bindings[1][1]
        @test occursin("não foi possível", err("(do (let [a 1] a) a)"))
        @test occursin("par", err("(let [a] a)"))
        @test occursin("vetor", err("(let (a 1) a)"))
        @test occursin("destructuring", err("(let [[a] 1] a)"))
        @test an("(let [a 1])").body == Const(nothing)
        @test occursin("forma especial", err("(let [a if] a)"))
    end

    @testset "def" begin
        env = Env()
        d = analyze(read_string("(def x 1)"), env)
        @test d isa Def && d.sym == S("x") && d.init == Const(1)
        @test analyze(read_string("x"), env) == VarRef(S("x"))
        @test analyze(read_string("(def y \"doc\" 2)"), env).doc == "doc"
        @test analyze(read_string("(def z)"), env).init === nothing
        f = analyze(read_string("(def f (fn [n] (f n)))"), env)  # recursão via var
        @test f.init isa Fn
        @test occursin("símbolo", err("(def 1 2)"))
    end

    @testset "fn" begin
        f = an("(fn [a b] a)")
        @test f isa Fn && f.name === nothing && length(f.methods) == 1
        m = f.methods[1]
        @test length(m.params) == 2 && m.rest === nothing && m.body.binding === m.params[1]
        v = an("(fn [a & r] r)").methods[1]
        @test length(v.params) == 1 && v.rest !== nothing && v.body.binding === v.rest
        multi = an("(fn ([] 0) ([a] a) ([a b & c] c))")
        @test [length(m.params) for m in multi.methods] == [0, 1, 2]
        @test multi.methods[3].rest !== nothing
        named = an("(fn me [n] (me n))")
        @test named.name !== nothing && named.methods[1].body isa Invoke
        @test named.methods[1].body.f.binding === named.name
        @test occursin("duas aridades", err("(fn ([a] 1) ([b] 2))"))
        @test occursin("variádica", err("(fn ([& a] 1) ([b & c] 2))"))
        @test occursin("mais parâmetros", err("(fn ([a b c] 1) ([a & r] 2))"))
        @test occursin("&", err("(fn [a & b c] 1)"))
        @test occursin("vetor de parâmetros", err("(fn)"))
        @test occursin("simples", err("(fn [1] 1)"))
        @test an("(fn [])").methods[1].body isa Const  # corpo vazio vira nil
    end

    @testset "invoke" begin
        n = an("(f 1 x)", [S("f"), S("x")])
        @test n isa Invoke && n.f == VarRef(S("f")) && n.args[2] == VarRef(S("x"))
        @test an("((fn [x] x) 1)") isa Invoke
    end

    @testset "loop / recur" begin
        n = an("(loop [i 0] (if (< i 3) (recur (+ i 1)) i))", [S("<"), S("+")])
        @test n isa Loop && n.body.then isa Recur
        @test an("(fn [n] (recur (dec n)))", [S("dec")]) isa Fn
        @test an("(fn [a & r] (recur 1 2))") isa Fn           # varargs conta como 1 param
        @test an("(loop [i 0] (do 1 (let [j 2] (recur j))))") isa Loop
        @test an("(fn [] (loop [i 0] (recur 1)))") isa Fn
        @test occursin("tail position", err("(loop [i 0] (do (recur 1) 2))"))
        @test occursin("tail position", err("(loop [i 0] (+ 1 (recur 1)))", [S("+")]))
        @test occursin("tail position", err("(loop [i 0] (if (recur 1) 1 2))"))
        @test occursin("tail position", err("(loop [i 0] (let [x (recur 1)] x))"))
        @test occursin("tail position", err("(fn [] [(recur)])"))
        @test occursin("tail position", err("(recur 1)"))
        @test occursin("esperava 1", err("(loop [i 0] (recur 1 2))"))
        # fn aninhada: o recur dela mira a fn, não o loop de fora
        @test occursin("esperava 0", err("(loop [i 0] (fn [] (recur 1)))"))
        @test occursin("tail position", err("(loop [i 0] (fn [] (do (recur) 1)))"))
    end

    @testset "metadados e formas especiais como valor" begin
        @test an("^:a (quote x)") isa Const
        @test occursin("forma especial", err("(let [f if] f)"))
    end

    @testset "casos de borda (tester)" begin
        # recur mira o loop mais interno; loop interno fora de tail não vaza o alvo
        @test occursin("esperava 1", err("(loop [i 0] (loop [j 0] (recur 1 2)))"))
        @test an("(loop [i 0] (loop [j 0] (recur 1)) 2)") isa Loop
        @test an("(loop [i 0] (if true (recur 1) (recur 2)))") isa Loop
        @test an("(loop [i 0] (do (recur 1)))") isa Loop
        @test an("(loop [] 1)") isa Loop
        # recur em literais de coleção, na posição de função e no init de loop
        @test occursin("tail position", err("(loop [i 0] {:a (recur 1)})"))
        @test occursin("tail position", err("(loop [i 0] #{(recur 1)})"))
        @test occursin("tail position", err("(loop [i 0] ((recur 1) 2))"))
        @test occursin("tail position", err("(loop [i (recur 1)] 1)"))
        @test occursin("tail position", err("(fn [x] (recur x) 1)"))
        @test an("(loop [i 0] (quote (recur 1)))") isa Loop   # quote não analisa o conteúdo
        # varargs: aridade de recur conta o rest como 1
        @test occursin("esperava 1", err("(fn [& r] (recur))"))
        @test occursin("esperava 2", err("(fn [a & r] (recur 1))"))
        # def dentro de fn e def/doc malformados
        @test an("(fn [x] (def y 1))") isa Fn
        @test occursin("docstring", err("(def a 1 2)"))
        @test occursin("def espera", err("(def)"))
        @test occursin("def espera", err("(def a \"d\" 1 2)"))
        # multi-aridade: variádica com mesmo número de fixos que outra fixa é válida
        @test an("(fn ([a] 1) ([a & r] 2))") isa Fn
        @test occursin("duas aridades", err("(fn ([] 1) ([] 2))"))
        # bindings sequenciais com mesmo nome: o último vence, ids distintos
        l = an("(let [x 1 x 2] x)")
        @test l.body.binding === l.bindings[2][1] && l.bindings[1][1] !== l.bindings[2][1]
        # mensagem do símbolo qualificado
        @test occursin("foo/bar", err("(foo/bar 1)"))
        # fn com nome não-símbolo e aridade que não é lista
        @test occursin("lista", err("(fn 1 [] 1)"))
        @test occursin("vetor de parâmetros", err("(fn ([] 1) (2 3))"))
    end
end

@testset "analyzer: erros de loop e formas especiais (tester)" begin
    err(s) = try; analyze(read_string(s), Env()); nothing; catch e; e isa AnalyzerError ? e.msg : rethrow(); end
    @test occursin("vetor", err("(loop (i 0) i)"))
    @test occursin("par", err("(loop [i] i)"))
    @test occursin("destructuring", err("(loop [[a] 1] a)"))
    @test occursin("loop espera", err("(loop)"))
    @test occursin("let espera", err("(let)"))
    @test occursin("quote", err("(quote a b)"))
    @test occursin("if espera", err("(if 1 2 3 4)"))
    # erros do analyzer chegam por eval_form
    @test_throws AnalyzerError Clojul.eval_form(read_string("(if)"), Clojul.new_namespace(), Env())
    @test_throws AnalyzerError Clojul.eval_form(read_string("(loop [i 0] (+ 1 (recur 1)))"), Clojul.new_namespace(), Env([Sym("+")]))
end
