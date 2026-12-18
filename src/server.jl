# nREPL-like server: `lia --server [port]`.
#
# Local TCP socket (127.0.0.1); each message is one line of JSON (see docs/server.md).
# Ops: eval, interrupt, describe, clone, close. Sessions have their own environment
# (and so their own *1 *2 *3 *e); value, stdout, stderr and error come in separate
# messages. Errors never take the server down.

using Sockets

# ---- JSON (just what the protocol needs; no dependency) ----------------------

"Serializes `x` (Dict, Vector, String, Number, Bool, nothing) as JSON in one line."
function json_write(io::IO, x)
    if x === nothing
        print(io, "null")
    elseif x isa Bool
        print(io, x ? "true" : "false")
    elseif x isa Integer
        print(io, x)
    elseif x isa AbstractFloat
        isfinite(x) ? print(io, x) : print(io, "null")
    elseif x isa AbstractString || x isa Symbol
        print(io, '"')
        for c in String(x)
            c == '"' ? print(io, "\\\"") :
            c == '\\' ? print(io, "\\\\") :
            c == '\n' ? print(io, "\\n") :
            c == '\r' ? print(io, "\\r") :
            c == '\t' ? print(io, "\\t") :
            c < ' ' ? print(io, "\\u", string(UInt16(c), base=16, pad=4)) : print(io, c)
        end
        print(io, '"')
    elseif x isa AbstractDict
        print(io, '{')
        first = true
        for (k, v) in x
            first || print(io, ',')
            first = false
            json_write(io, string(k)); print(io, ':'); json_write(io, v)
        end
        print(io, '}')
    elseif x isa AbstractVector || x isa Tuple
        print(io, '[')
        for (i, v) in enumerate(x)
            i > 1 && print(io, ',')
            json_write(io, v)
        end
        print(io, ']')
    else
        throw(ArgumentError("json_write: cannot serialize $(typeof(x))"))
    end
end

json_string(x) = (io = IOBuffer(); json_write(io, x); String(take!(io)))

"Parses one JSON value from `s` (Dict, Vector, String, Int/Float64, Bool, nothing). Throws `ArgumentError`."
function json_parse(s::AbstractString)
    v, i = _json_value(s, _json_ws(s, firstindex(s)))
    i = _json_ws(s, i)
    i > lastindex(s) || throw(ArgumentError("JSON: extra text after the value"))
    v
end

function _json_ws(s, i)
    while i <= lastindex(s) && isspace(s[i])
        i = nextind(s, i)
    end
    i
end

function _json_value(s, i)
    i <= lastindex(s) || throw(ArgumentError("JSON: unexpected end"))
    c = s[i]
    if c == '{'
        d = Dict{String,Any}()
        i = _json_ws(s, nextind(s, i))
        if i <= lastindex(s) && s[i] == '}'
            return d, nextind(s, i)
        end
        while true
            i <= lastindex(s) && s[i] == '"' || throw(ArgumentError("JSON: key expected"))
            k, i = _json_string(s, i)
            i = _json_ws(s, i)
            i <= lastindex(s) && s[i] == ':' || throw(ArgumentError("JSON: ':' expected"))
            v, i = _json_value(s, _json_ws(s, nextind(s, i)))
            d[k] = v
            i = _json_ws(s, i)
            i <= lastindex(s) || throw(ArgumentError("JSON: unexpected end"))
            s[i] == ',' && (i = _json_ws(s, nextind(s, i)); continue)
            s[i] == '}' && return d, nextind(s, i)
            throw(ArgumentError("JSON: ',' or '}' expected"))
        end
    elseif c == '['
        a = Any[]
        i = _json_ws(s, nextind(s, i))
        if i <= lastindex(s) && s[i] == ']'
            return a, nextind(s, i)
        end
        while true
            v, i = _json_value(s, i)
            push!(a, v)
            i = _json_ws(s, i)
            i <= lastindex(s) || throw(ArgumentError("JSON: unexpected end"))
            s[i] == ',' && (i = _json_ws(s, nextind(s, i)); continue)
            s[i] == ']' && return a, nextind(s, i)
            throw(ArgumentError("JSON: ',' or ']' expected"))
        end
    elseif c == '"'
        return _json_string(s, i)
    end
    for (word, val) in (("true", true), ("false", false), ("null", nothing))
        startswith(SubString(s, i), word) && return val, i + ncodeunits(word)
    end
    m = match(r"^-?\d+(\.\d+)?([eE][-+]?\d+)?", SubString(s, i))
    m === nothing && throw(ArgumentError("JSON: unexpected '$c'"))
    num = m.match
    (occursin('.', num) || occursin(r"[eE]", num) ? parse(Float64, num) : parse(Int, num)), i + ncodeunits(num)
end

function _json_string(s, i)
    io = IOBuffer()
    i = nextind(s, i)
    while true
        i <= lastindex(s) || throw(ArgumentError("JSON: unterminated string"))
        c = s[i]
        if c == '"'
            return String(take!(io)), nextind(s, i)
        elseif c == '\\'
            i = nextind(s, i)
            i <= lastindex(s) || throw(ArgumentError("JSON: unterminated string"))
            e = s[i]
            if e == 'u'
                cp = _json_hex4(s, i)
                i += 4
                if 0xD800 <= cp < 0xDC00 && SubString(s, nextind(s, i), nextind(s, i, 2)) == "\\u"
                    lo = _json_hex4(s, nextind(s, i, 2))
                    if 0xDC00 <= lo < 0xE000
                        cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00)
                        i = nextind(s, i, 6)
                    end
                end
                print(io, Char(cp))
            else
                print(io, e == 'n' ? '\n' : e == 't' ? '\t' : e == 'r' ? '\r' : e == 'b' ? '\b' : e == 'f' ? '\f' : e)
            end
        else
            print(io, c)
        end
        i = nextind(s, i)
    end
end

function _json_hex4(s, i)   # `i` is at the 'u'
    h = SubString(s, i + 1, min(i + 4, lastindex(s)))
    length(h) == 4 || throw(ArgumentError("JSON: bad \\u escape"))
    v = tryparse(UInt32, h; base=16)
    v === nothing && throw(ArgumentError("JSON: bad \\u escape"))
    v
end

# ---- sessions ----------------------------------------------------------------

mutable struct Session
    id::String
    env::CEnv
    lock::ReentrantLock      # one eval at a time per session
    running::Dict{String,Task}   # message id -> eval task
end

mutable struct LiaServer
    listener::Sockets.TCPServer
    port::Int
    sessions::Dict{String,Session}
    closed::Base.Event
end

const PROTOCOL_VERSION = 1

# process-wide: stdout/stderr are redirected during an eval, so only one at a time
const EVAL_LOCK = ReentrantLock()

new_session!(srv::LiaServer) =
    (s = Session(string(Base.UUID(rand(UInt128))), new_env(Module(:user)), ReentrantLock(), Dict{String,Task}());
     srv.sessions[s.id] = s; s)

# ---- eval --------------------------------------------------------------------

"Runs `f()` with stdout/stderr redirected; each chunk goes to `emit(:out | :err, text)`."
function _capture_output(f, emit)
    old_out, old_err = stdout, stderr
    rout, wout = redirect_stdout()
    rerr, werr = redirect_stderr()
    pump(r, k) = @async while !eof(r)
        chunk = String(readavailable(r))
        isempty(chunk) || emit(k, chunk)
    end
    t1, t2 = pump(rout, :out), pump(rerr, :err)
    try
        f()
    finally
        flush(stdout); flush(stderr)
        redirect_stdout(old_out); redirect_stderr(old_err)
        close(wout); close(werr)
        wait(t1); wait(t2)
    end
end

"""
    eval_text(emit, text, env; line=1, column=1) -> Symbol

Evaluates the forms of `text` (positions start at `line`/`column`, for text that
comes from the middle of a file). Calls `emit(:value, str)` per form, and
`emit(:error, (message, line, column))` on an error, which ends the evaluation.
Returns `:ok`, `:error` or `:interrupted`.
"""
function eval_text(emit, text::AbstractString, env::CEnv; line::Int=1, column::Int=1)
    r = PosReader(IOBuffer(text), line, column)
    with_interactive_read_eval() do
        while true
            fline, fcol = r.line, r.col
            try
                _skip_ws!(r)
                fline, fcol = r.line, r.col
                f = read_form(r; eof_error=false, eof_value=EOF_MARK)
                f === EOF_MARK && return :ok
                v = eval_form(f, env)
                _push_result!(env, v)
                emit(:value, Base.invokelatest(print_str, v))
            catch e
                e isa InterruptException && return :interrupted
                _record_error!(env, e)
                e isa ReaderError ? emit(:error, (error_message(e), e.line, e.col)) :
                                    emit(:error, (error_message(e), fline, fcol))
                return :error
            end
        end
    end
end

# ---- protocol ----------------------------------------------------------------

_str(msg, k, default="") = (v = get(msg, k, default); v isa AbstractString ? String(v) : default)
_int(msg, k, default) = (v = get(msg, k, default); v isa Integer ? Int(v) : default)

function _handle_eval(srv, sess::Session, msg, send)
    id = _str(msg, "id")
    code = get(msg, "code", nothing)
    if !(code isa AbstractString)
        return send(Dict("id" => id, "session" => sess.id, "err" => "eval: \"code\" (string) is required",
                         "status" => ["done", "error"]))
    end
    line, col = _int(msg, "line", 1), _int(msg, "column", 1)
    file = _str(msg, "file")
    reply(extra) = send(merge(Dict("id" => id, "session" => sess.id), extra))
    task = @async begin
        lock(sess.lock) do
            lock(EVAL_LOCK) do
                status = :ok
                try
                    _capture_output((k, s) -> reply(Dict(String(k) => s))) do
                        status = eval_text(code, sess.env; line=line, column=col) do kind, x
                            kind === :value ? reply(Dict("value" => x)) :
                            reply(Dict("ex" => x[1], "line" => x[2], "column" => x[3], "file" => file))
                        end
                    end
                catch e   # a bug of ours, or an interrupt outside of an eval: report it, do not die
                    status = e isa InterruptException ? :interrupted : :error
                    e isa InterruptException || reply(Dict("ex" => string("Error: ", sprint(showerror, e))))
                end
                delete!(sess.running, id)
                reply(Dict("status" => status === :ok ? ["done"] : ["done", String(status)]))
            end
        end
    end
    sess.running[id] = task
end

function _handle(srv::LiaServer, conn_sessions::Vector{Session}, msg, send)
    id = _str(msg, "id")
    op = _str(msg, "op")
    sid = _str(msg, "session")
    done(extra=Dict()) = send(merge(Dict("id" => id, "status" => ["done"]), extra))
    fail(text) = send(Dict("id" => id, "err" => text, "status" => ["done", "error"]))
    if op == "describe"
        done(Dict("protocol" => PROTOCOL_VERSION,
                  "versions" => Dict("lia" => string(something(pkgversion(@__MODULE__), "unknown")),
                                     "julia" => string(VERSION)),
                  "ops" => Dict("eval" => "evaluates \"code\" (optional \"file\", \"line\", \"column\")",
                                "interrupt" => "cancels the eval \"interrupt-id\" of the session",
                                "describe" => "this description",
                                "clone" => "creates a session (own environment)",
                                "close" => "closes the session, or the connection if none is given")))
    elseif op == "clone"
        s = new_session!(srv); push!(conn_sessions, s)
        done(Dict("new-session" => s.id))
    elseif op == "close"
        if isempty(sid)
            for s in conn_sessions; delete!(srv.sessions, s.id); end
            done(); return :close
        end
        haskey(srv.sessions, sid) || return fail("unknown session: $sid")
        delete!(srv.sessions, sid); filter!(s -> s.id != sid, conn_sessions)
        done()
    elseif op == "eval" || op == "interrupt"
        sess = if isempty(sid)
            isempty(conn_sessions) && push!(conn_sessions, new_session!(srv))
            conn_sessions[1]
        else
            get(srv.sessions, sid, nothing)
        end
        sess === nothing && return fail("unknown session: $sid")
        if op == "eval"
            _handle_eval(srv, sess, msg, send)
        else
            iid = _str(msg, "interrupt-id")
            t = get(sess.running, iid, nothing)
            if t === nothing || istaskdone(t)
                send(Dict("id" => id, "session" => sess.id, "status" => ["done", "session-idle"]))
            else
                schedule(t, InterruptException(); error=true)
                send(Dict("id" => id, "session" => sess.id, "status" => ["done"]))
            end
        end
    else
        fail(isempty(op) ? "missing \"op\"" : "unknown op: $op")
    end
    nothing
end

function _serve_connection(srv::LiaServer, sock::TCPSocket)
    wlock = ReentrantLock()
    send(m) = lock(wlock) do
        try
            write(sock, json_string(m), '\n'); flush(sock)
        catch e
            e isa InterruptException && rethrow()   # the client went away: nobody to tell
        end
    end
    conn_sessions = Session[]
    try
        while !eof(sock)
            line = readline(sock)
            isempty(strip(line)) && continue
            msg = try
                json_parse(line)
            catch e
                e isa ArgumentError || rethrow()
                send(Dict("err" => string("bad message: ", e.msg), "status" => ["done", "error"]))
                continue
            end
            if !(msg isa AbstractDict)
                send(Dict("err" => "bad message: a JSON object is expected", "status" => ["done", "error"]))
                continue
            end
            try
                _handle(srv, conn_sessions, msg, send) === :close && break
            catch e
                e isa InterruptException && rethrow()
                send(Dict("id" => _str(msg, "id"), "err" => string("Error: ", sprint(showerror, e)),
                          "status" => ["done", "error"]))
            end
        end
    catch e
        e isa InterruptException && rethrow()
        e isa Base.IOError || e isa EOFError || @warn "lia server: connection failed" exception=e
    finally
        for s in conn_sessions
            delete!(srv.sessions, s.id)
            foreach(t -> istaskdone(t) || schedule(t, InterruptException(); error=true), values(s.running))
        end
        close(sock)
    end
end

"""
    start_server(port=0; host=ip"127.0.0.1") -> LiaServer

Starts the server in the background (accepting connections in a task) and returns it.
Port 0 picks a free port; the real one is in `server.port`. `close_server(srv)` stops it.
"""
function start_server(port::Integer=0; host=Sockets.localhost)
    listener = listen(host, port)
    srv = LiaServer(listener, Int(getsockname(listener)[2]), Dict{String,Session}(), Base.Event())
    @async while isopen(listener)
        sock = try
            accept(listener)
        catch e
            e isa InterruptException && rethrow()
            break
        end
        @async try
            _serve_connection(srv, sock)
        catch e
            e isa InterruptException || @warn "lia server: connection failed" exception=e
        end
    end
    srv
end

function close_server(srv::LiaServer)
    close(srv.listener)
    for s in values(srv.sessions), t in values(s.running)
        istaskdone(t) || schedule(t, InterruptException(); error=true)
    end
    empty!(srv.sessions)
    notify(srv.closed)
    nothing
end

"`lia --server [port] [--port-file FILE]`: serves until interrupted (Ctrl-C). Returns the exit code."
function server_main(args::AbstractVector{<:AbstractString})
    port = 0
    portfile = ".lia-port"
    args = collect(args)
    while !isempty(args)
        a = popfirst!(args)
        if a == "--port-file"
            isempty(args) && (println(stderr, "lia: --port-file needs a path"); return 2)
            portfile = popfirst!(args)
        elseif (p = tryparse(Int, a)) !== nothing && 0 <= p <= 65535
            port = p
        else
            println(stderr, "lia: --server: unexpected argument: ", a); return 2
        end
    end
    srv = try
        start_server(port)
    catch e
        e isa InterruptException && rethrow()
        println(stderr, "lia: cannot listen on port ", port, ": ", sprint(showerror, e))
        return 1
    end
    write(portfile, string(srv.port, "\n"))   # before the banner: whoever waits for the banner reads the file
    println(stdout, "lia server listening on 127.0.0.1:", srv.port); flush(stdout)
    try
        wait(srv.closed)
    catch e
        e isa InterruptException || rethrow()
    finally
        rm(portfile; force=true)
        close_server(srv)
    end
    0
end
