using Clojul

@testset "loader edge: busca e precedência" begin
    mktempdir() do d2; mktempdir() do d1
        write(joinpath(d1, "x.clj"), "1")
        write(joinpath(d2, "x.cljl"), "1")
        # primeiro diretório vence, mesmo com extensão menos prioritária
        @test Clojul.find_source("x"; dirs=[d1, d2]) == joinpath(d1, "x.clj")
        @test Clojul.find_source("x"; dirs=[d2, d1]) == joinpath(d2, "x.cljl")
        @test Clojul.find_source("x"; dirs=String[]) === nothing
        # extensão desconhecida não é fonte
        write(joinpath(d1, "y.txt"), "1")
        @test Clojul.find_source("y.txt"; dirs=[d1]) === nothing
        # diretório com nome de fonte não conta
        mkpath(joinpath(d1, "z.cljl"))
        @test Clojul.find_source("z"; dirs=[d1]) === nothing
    end end
    @test Clojul.ns_path(Sym("a")) == "a"
    @test Clojul.ns_path(Sym("a.b-c.d")) == "a/b_c/d"
    @test Clojul.is_legacy_source("X.CLJ")
    @test !Clojul.is_legacy_source("x.cljc")
    @test !Clojul.is_legacy_source("x")
end

@testset "reader conditionals edge" begin
    reset_namespaces!()
    # primeiro ramo aplicável vence
    @test eval_string("#?(:default 1 :cljl 2)") == 1
    @test eval_string("#?(:cljl 1 :cljl 2)") == 1
    # aninhado e em coleções
    @test eval_string("[#?(:cljl 1) #?(:cljs 9) #?(:default 3)]") == vector(1, 3)
    @test eval_string("#?(:cljl #?(:cljl 7 :default 8) :default 9)") == 7
    @test eval_string("(+ 1 #?(:cljl 2 :default 3))") == 3
    @test eval_string("(+ 1 #?(:cljs 2) 5)") == 6
    @test eval_string("{:a #?(:cljl 1 :default 2)}") == eval_string("{:a 1}")
    # sem ramo aplicável no topo: forma some
    @test eval_string("#?(:clj 1) 42") == 42
    # ramo não escolhido pode ter símbolos inexistentes
    @test eval_string("#?(:cljl 1 :cljs (js/foo))") == 1
    # erros
    @test_throws ReaderError read_string("#?")
    @test_throws ReaderError read_string("#?(:cljl 1")
    @test_throws ReaderError read_string("#?(:cljl 1 :default)")
end

@testset "CLI: .cljc com #? e código executado" begin
    mktempdir() do d
        p = joinpath(d, "c.cljc")
        write(p, "(println #?(:cljl \"julia\" :default \"outro\"))\n")
        out = joinpath(d, "out.txt")
        rc = open(out, "w") do io
            redirect_stdout(io) do
                redirect_stderr(Base.DevNull()) do
                    Clojul.main([p])
                end
            end
        end
        @test rc == 0
        @test strip(read(out, String)) == "julia"
    end
end
