using Clojul

@testset "loader: extensões .cljl/.cljc/.clj" begin
    mktempdir() do d
        mkpath(joinpath(d, "foo"))
        for f in ["foo/a.clj", "foo/a.cljc", "foo/a.cljl", "foo/b.cljc", "foo/c.clj", "foo/bar_baz.cljl"]
            write(joinpath(d, f), "(def x 1)\n")
        end
        @test Clojul.find_source("foo/a"; dirs=[d]) == joinpath(d, "foo/a.cljl")
        @test Clojul.find_source("foo/b"; dirs=[d]) == joinpath(d, "foo/b.cljc")
        @test Clojul.find_source("foo/c"; dirs=[d]) == joinpath(d, "foo/c.clj")
        @test Clojul.find_source("foo/c.clj"; dirs=[d]) == joinpath(d, "foo/c.clj")
        @test Clojul.find_source("foo/nada"; dirs=[d]) === nothing
        @test Clojul.find_ns_source(Sym("foo.bar-baz"); dirs=[d]) == joinpath(d, "foo/bar_baz.cljl")
        @test Clojul.is_legacy_source("x.clj") && !Clojul.is_legacy_source("x.cljl")
    end
end

@testset "reader conditionals #?" begin
    reset_namespaces!()
    @test eval_string("#?(:cljl 1 :default 2)") == 1
    @test eval_string("#?(:clj 1 :default 2)") == 2
    @test eval_string("#?(:cljs 1 :clj 2 :cljl 3)") == 3
    @test eval_string("[1 #?(:cljs 2) 3]") == vector(1, 3)
    @test_throws ReaderError read_string("#?(:cljl)")
    @test_throws ReaderError read_string("#?[:cljl 1]")
    @test_throws ReaderError read_string("#?(1 2)")
end

@testset "CLI: aviso para .clj" begin
    mktempdir() do d
        for (n, warns) in ["a.cljl" => false, "a.cljc" => false, "a.clj" => true]
            p = joinpath(d, n); write(p, "(println 1)\n")
            ef = joinpath(d, "err.txt")
            rc = open(ef, "w") do io
                redirect_stdout(Base.DevNull()) do
                    redirect_stderr(io) do
                        Clojul.main([p])
                    end
                end
            end
            @test rc == 0
            @test occursin("legada", read(ef, String)) == warns
        end
    end
end
