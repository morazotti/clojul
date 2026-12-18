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
