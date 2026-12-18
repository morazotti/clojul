using Test
using Lia
using Sockets

const _J = Lia.json_parse

# sends `msgs`, reads messages until a "done" status for each id in `ids`
function _srv_call(sock, msg, ids=[msg["id"]])
    write(sock, Lia.json_string(msg), '\n')
    out = Dict{String,Any}[]
    pending = Set(ids)
    while !isempty(pending)
        m = _J(readline(sock))
        push!(out, m)
        haskey(m, "status") && "done" in m["status"] && delete!(pending, m["id"])
    end
    out
end

@testset "server: JSON" begin
    @test _J("{\"a\":[1,2.5,true,null,\"x\\n\\u00e9\\ud83d\\ude00\"]}") == Dict("a" => Any[1, 2.5, true, nothing, "x\né😀"])
    @test Lia.json_string(Dict("k" => "a\"b\n\x01")) == "{\"k\":\"a\\\"b\\n\\u0001\"}"
    @test _J(Lia.json_string("λ→ \\ \t")) == "λ→ \\ \t"
    @test_throws ArgumentError _J("{\"a\":")
    @test_throws ArgumentError _J("[1] x")
end

@testset "server: ops" begin
    srv = Lia.start_server(0)
    sock = connect(Sockets.localhost, srv.port)
    try
        r = _srv_call(sock, Dict("id" => "1", "op" => "describe"))
        @test r[1]["protocol"] == 1 && haskey(r[1]["ops"], "eval") && haskey(r[1]["ops"], "interrupt")

        # value, stdout and error come separately
        r = _srv_call(sock, Dict("id" => "2", "op" => "eval", "code" => "(println \"oi\") (+ 1 2) (defun f (x) (* x 2)) (f 21)"))
        @test [m["value"] for m in r if haskey(m, "value")][[2, 4]] == ["3", "42"]
        @test join(m["out"] for m in r if haskey(m, "out")) == "oi\n"
        @test r[end]["status"] == ["done"]

        # error with line/column, from the position given; the server goes on, session state is kept
        r = _srv_call(sock, Dict("id" => "3", "op" => "eval", "code" => "1\n\n  (foo-indefinida)\n5",
                                 "file" => "a.lisp", "line" => 10, "column" => 1))
        e = only(m for m in r if haskey(m, "ex"))
        @test occursin("Error", e["ex"]) && e["line"] == 12 && e["column"] == 3 && e["file"] == "a.lisp"
        @test r[end]["status"] == ["done", "error"]
        r = _srv_call(sock, Dict("id" => "4", "op" => "eval", "code" => "(f 4) *1 *e"))
        @test [m["value"] for m in r if haskey(m, "value")][1:2] == ["8", "8"]

        # read error, and malformed messages
        r = _srv_call(sock, Dict("id" => "5", "op" => "eval", "code" => "(+ 1"))
        @test any(haskey(m, "ex") && m["line"] == 1 for m in r)
        write(sock, "not json\n")
        @test haskey(_J(readline(sock)), "err")
        r = _srv_call(sock, Dict("id" => "6", "op" => "nope"))
        @test r[1]["status"] == ["done", "error"]
        r = _srv_call(sock, Dict("id" => "7", "op" => "eval", "code" => "(+ 1 1)"))
        @test r[1]["value"] == "2"

        # sessions are separate
        r = _srv_call(sock, Dict("id" => "8", "op" => "clone"))
        s2 = r[1]["new-session"]
        r = _srv_call(sock, Dict("id" => "9", "op" => "eval", "session" => s2, "code" => "(f 1)"))
        @test any(haskey(m, "ex") for m in r)

        # interrupt cancels a long eval
        write(sock, Lia.json_string(Dict("id" => "10", "op" => "eval", "code" => "(sleep 30)")), '\n')
        sleep(0.5)
        r = _srv_call(sock, Dict("id" => "11", "op" => "interrupt", "interrupt-id" => "10"), ["11", "10"])
        @test any(m["id"] == "10" && m["status"] == ["done", "interrupted"] for m in r)
        r = _srv_call(sock, Dict("id" => "12", "op" => "eval", "code" => "(+ 2 2)"))
        @test r[1]["value"] == "4"

        r = _srv_call(sock, Dict("id" => "13", "op" => "close"))
        @test eof(sock)
    finally
        close(sock)
        Lia.close_server(srv)
    end
end

@testset "server: robustness" begin
    srv = Lia.start_server(0)
    c1 = connect(Sockets.localhost, srv.port)
    c2 = connect(Sockets.localhost, srv.port)
    try
        # unicode in code, values and stdout
        r = _srv_call(c1, Dict("id" => "u1", "op" => "eval", "code" => "(println \"λ→😀\") \"é\""))
        @test join(m["out"] for m in r if haskey(m, "out")) == "λ→😀\n"
        @test [m["value"] for m in r if haskey(m, "value")][end] == "\"é\""

        # large output arrives whole, and the value stays separate
        r = _srv_call(c1, Dict("id" => "l1", "op" => "eval",
                               "code" => "(dotimes (i 20000) (println \"linha longa de saida \" i)) 7"))
        out = join(m["out"] for m in r if haskey(m, "out"))
        @test count(==('\n'), out) == 20000 && endswith(out, "linha longa de saida 19999\n")
        @test [m["value"] for m in r if haskey(m, "value")][end] == "7"

        # a large code payload
        big = "(+ " * join(fill("1", 5000), " ") * ")"
        r = _srv_call(c1, Dict("id" => "l2", "op" => "eval", "code" => big))
        @test r[1]["value"] == "5000"

        # two connections evaluating at once: each gets only its own messages
        write(c1, Lia.json_string(Dict("id" => "a", "op" => "eval", "code" => "(sleep 0.3) (println \"A\") 1")), '\n')
        write(c2, Lia.json_string(Dict("id" => "b", "op" => "eval", "code" => "(sleep 0.3) (println \"B\") 2")), '\n')
        ra, rb = Dict{String,Any}[], Dict{String,Any}[]
        for (sock, acc) in ((c1, ra), (c2, rb))
            while true
                m = _J(readline(sock)); push!(acc, m)
                haskey(m, "status") && break
            end
        end
        @test all(m["id"] == "a" for m in ra) && all(m["id"] == "b" for m in rb)
        @test join(m["out"] for m in ra if haskey(m, "out")) == "A\n"
        @test join(m["out"] for m in rb if haskey(m, "out")) == "B\n"
        @test [m["value"] for m in ra if haskey(m, "value")][end] == "1"
        @test [m["value"] for m in rb if haskey(m, "value")][end] == "2"

        # connections do not share the default session
        _srv_call(c1, Dict("id" => "d1", "op" => "eval", "code" => "(defvar only-c1 5)"))
        r = _srv_call(c2, Dict("id" => "d2", "op" => "eval", "code" => "only-c1"))
        @test any(haskey(m, "ex") for m in r)

        # stderr goes to "err"; a Julia error inside the code is reported, not fatal
        r = _srv_call(c1, Dict("id" => "e1", "op" => "eval", "code" => "(error \"boom\")"))
        @test r[end]["status"] == ["done", "error"] && any(haskey(m, "ex") && occursin("boom", m["ex"]) for m in r)
        r = _srv_call(c1, Dict("id" => "e2", "op" => "eval", "code" => "(+ 1 1)"))
        @test r[1]["value"] == "2"

        # unknown session, missing code, missing op, non-object JSON
        r = _srv_call(c1, Dict("id" => "x1", "op" => "eval", "session" => "nope", "code" => "1"))
        @test r[1]["status"] == ["done", "error"]
        r = _srv_call(c1, Dict("id" => "x2", "op" => "eval"))
        @test r[1]["status"] == ["done", "error"]
        r = _srv_call(c1, Dict("id" => "x3"))
        @test r[1]["status"] == ["done", "error"]
        write(c1, "[1,2]\n")
        @test haskey(_J(readline(c1)), "err")

        # interrupt with nothing running
        r = _srv_call(c1, Dict("id" => "i1", "op" => "interrupt", "interrupt-id" => "zzz"))
        @test r[1]["status"] == ["done", "session-idle"]

        # a client that drops mid-eval does not stop the server
        write(c2, Lia.json_string(Dict("id" => "k", "op" => "eval", "code" => "(sleep 30)")), '\n')
        sleep(0.3); close(c2)
        sleep(0.3)
        r = _srv_call(c1, Dict("id" => "k2", "op" => "eval", "code" => "(+ 3 3)"))
        @test r[1]["value"] == "6"
        c3 = connect(Sockets.localhost, srv.port)
        r = _srv_call(c3, Dict("id" => "k3", "op" => "eval", "code" => "(+ 4 4)"))
        @test r[1]["value"] == "8"
        close(c3)
    finally
        close(c1); isopen(c2) && close(c2)
        Lia.close_server(srv)
    end
end

@testset "server: lia --server (CLI)" begin
    root = dirname(@__DIR__)
    mktempdir() do dir
        pf = joinpath(dir, "port")
        cmd = `$(joinpath(root, "bin", "lia")) --server 0 --port-file $pf`
        proc = open(pipeline(cmd; stderr=devnull), "r")
        try
            banner = readline(proc)
            @test occursin(r"^lia server listening on 127\.0\.0\.1:\d+$", banner)
            port = parse(Int, match(r":(\d+)$", banner).captures[1])
            @test parse(Int, strip(read(pf, String))) == port
            sock = connect(Sockets.localhost, port)
            r = _srv_call(sock, Dict("id" => "1", "op" => "eval", "code" => "(* 6 7)"))
            @test r[1]["value"] == "42"
            close(sock)
            sleep(1)   # a SIGINT that lands while the first connection is still being compiled is lost (Julia)
        finally
            kill(proc, Base.SIGINT)
            # do not hang the suite if it is lost anyway
            timedwait(() -> !process_running(proc), 10.0) === :ok || kill(proc, Base.SIGKILL)
            wait(proc)
        end
        @test !isfile(pf)
    end
end
