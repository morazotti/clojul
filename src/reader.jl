# reader: lê texto Common Lisp (Lisp-1, case-sensitive, Unicode) e devolve
# formas feitas de valores nativos do Julia (veja data.jl).
#
# - read_form(io)       lê uma forma de um stream (EOF -> erro, ou eof_value)
# - read_string(s)      lê a primeira forma de uma string
# - read_all(s)         lê todas as formas, em um Vector{Any}
#
# Açúcar: 'x -> (quote x); `x -> (quasiquote x); ,x -> (unquote x);
# ,@x -> (unquote_splice x), todos como Expr. Comentários: ; e #| |# (aninhável).
# Dispatch #: #'f (lido como f), #(...), #nA(...), #c(re im), #x #b #o, #\c.
# Fora da v1: #+ #- #. #p.

struct ReaderError <: Exception
    msg::String
    line::Int
    col::Int
end

Base.showerror(io::IO, e::ReaderError) =
    print(io, "ReaderError: ", e.msg, " (linha ", e.line, ", coluna ", e.col, ")")

# Stream com posição (linha/coluna, 1-based).
mutable struct PosReader{T<:IO}
    io::T
    line::Int
    col::Int
end

PosReader(io::IO) = PosReader(io, 1, 1)

_peek(r::PosReader) = eof(r.io) ? nothing : peek(r.io, Char)

function _next!(r::PosReader)
    eof(r.io) && return nothing
    c = read(r.io, Char)
    if c == '\n'
        r.line += 1
        r.col = 1
    else
        r.col += 1
    end
    c
end

_err(r::PosReader, msg) = throw(ReaderError(msg, r.line, r.col))

struct EofMark end   # fim do texto
const EOF_MARK = EofMark()
struct Discard end   # resultado de #| |# (nada lido)
const DISCARD = Discard()
struct Closer end    # o delimitador de fechamento esperado pelo contexto
const CLOSE = Closer()

_iswhite(c) = isspace(c)
_isterminating(c) = c === nothing || _iswhite(c) || c in "()[]\"';`,{}"

function _skip_ws!(r::PosReader)
    while true
        c = _peek(r)
        if c !== nothing && _iswhite(c)
            _next!(r)
        elseif c == ';'
            while (c = _peek(r)) !== nothing && c != '\n'
                _next!(r)
            end
        else
            return
        end
    end
end

function _read_token!(r::PosReader)
    buf = IOBuffer()
    while !_isterminating(_peek(r))
        write(buf, _next!(r))
    end
    String(take!(buf))
end

# Lê uma forma; devolve DISCARD para #| |# e CLOSE ao ver o fechamento esperado.
function _read_one!(r::PosReader, closer)
    _skip_ws!(r)
    c = _peek(r)
    c === nothing && return EOF_MARK
    if c in "[]"
        line, col = r.line, r.col
        _next!(r)
        throw(ReaderError("colchetes não existem no dialeto; use #(...) para vetor", line, col))
    end
    if c in ")}"
        c == closer && return CLOSE
        line, col = r.line, r.col
        _next!(r)
        throw(ReaderError("delimitador inesperado '$c'", line, col))
    end
    _dispatch!(r, c)
end

# Lê a próxima forma de verdade (pulando comentários de bloco).
function _read_form!(r::PosReader, closer, what, line, col)
    while true
        x = _read_one!(r, closer)
        x === EOF_MARK && throw(ReaderError("EOF dentro de $what", line, col))
        x === DISCARD && continue
        return x
    end
end

function _read_seq!(r::PosReader, closer, what)
    line, col = r.line, r.col - 1
    items = Any[]
    while true
        x = _read_one!(r, closer)
        x === EOF_MARK && throw(ReaderError("EOF dentro de $what (aberto aqui); faltou '$closer'", line, col))
        x === CLOSE && (_next!(r); return items, line, col)
        x === DISCARD && continue
        push!(items, x)
    end
end

function _dispatch!(r::PosReader, c::Char)
    if c == '('
        _next!(r); items, = _read_seq!(r, ')', "lista"); Expr(:list, items...)
    elseif c == '{'
        _next!(r); items, line, col = _read_seq!(r, '}', "dicionário")
        isodd(length(items)) && throw(ReaderError("dicionário precisa de número par de formas", line, col))
        d = Dict{Any,Any}()
        for i in 1:2:length(items)
            d[items[i]] = items[i+1]
        end
        d
    elseif c == '"'
        _read_string!(r)
    elseif c == '\''
        _wrap!(r, :quote)
    elseif c == '`'
        _wrap!(r, :quasiquote)
    elseif c == ','
        _next!(r)
        if _peek(r) == '@'
            _next!(r); _wrap_next!(r, :unquote_splice)
        else
            _wrap_next!(r, :unquote)
        end
    elseif c == '#'
        _read_hash!(r)
    else
        _read_atom!(r)
    end
end

function _wrap!(r::PosReader, head)
    _next!(r)
    _wrap_next!(r, head)
end

function _wrap_next!(r::PosReader, head)
    line, col = r.line, r.col
    x = _read_form!(r, nothing, "forma após '$head'", line, col)
    Expr(head, x)
end

# ---- dispatch # -------------------------------------------------------------

# Os elementos de uma "sequência" para #nA: lista ou vetor.
_seq_items(x::Expr) = x.head === :list ? x.args : nothing
_seq_items(x::Vector) = x
_seq_items(x) = nothing

function _read_array!(r::PosReader, n::Int, line, col)
    n >= 1 || throw(ReaderError("#nA precisa de n >= 1", line, col))
    x = _read_form!(r, nothing, "forma após #$(n)A", line, col)
    _seq_items(x) === nothing && throw(ReaderError("#$(n)A espera uma lista de elementos", line, col))
    dims = Int[]
    cur = x
    for k in 1:n
        items = _seq_items(cur)
        items === nothing && throw(ReaderError("#$(n)A: faltam níveis de aninhamento (nível $k)", line, col))
        push!(dims, length(items))
        k < n && (isempty(items) ? (dims = vcat(dims, zeros(Int, n - k)); break) : (cur = items[1]))
    end
    a = Array{Any}(undef, dims...)
    function fill_level!(sub, depth, idx)
        items = _seq_items(sub)
        (items === nothing || length(items) != dims[depth]) &&
            throw(ReaderError("#$(n)A: dimensões irregulares (nível $depth)", line, col))
        for (i, it) in enumerate(items)
            depth == n ? (a[idx..., i] = it) : fill_level!(it, depth + 1, (idx..., i))
        end
    end
    isempty(a) && return a
    fill_level!(x, 1, ())
    a
end

function _read_radix!(r::PosReader, base::Int, line, col, name)
    tok = _read_token!(r)
    v = tryparse(BigInt, tok; base=base)
    v === nothing && throw(ReaderError("número inválido após #$name: $tok", line, col))
    typemin(Int) <= v <= typemax(Int) ? Int(v) : v
end

function _read_hash!(r::PosReader)
    line, col = r.line, r.col
    _next!(r)
    c = _peek(r)
    if c == '('
        _next!(r)
        items, = _read_seq!(r, ')', "vetor")
        convert(Vector{Any}, items)
    elseif c == '\''
        _next!(r)
        _read_form!(r, nothing, "forma após #'", line, col)
    elseif c == '|'
        _next!(r)
        _skip_block_comment!(r, line, col)
        DISCARD
    elseif c == '\\'
        _next!(r)
        _read_char!(r, line, col)
    elseif c !== nothing && isdigit(c)
        buf = IOBuffer()
        while (d = _peek(r)) !== nothing && isdigit(d)
            write(buf, _next!(r))
        end
        n = parse(Int, String(take!(buf)))
        _peek(r) in ('A', 'a') || throw(ReaderError("dispatch '#$n' não suportado (só #nA)", line, col))
        _next!(r)
        _read_array!(r, n, line, col)
    elseif c in ('c', 'C')
        _next!(r)
        _peek(r) == '(' || throw(ReaderError("#c espera uma lista (#c(re im))", line, col))
        _next!(r)
        items, = _read_seq!(r, ')', "número complexo")
        (length(items) == 2 && all(x -> x isa Real, items)) ||
            throw(ReaderError("#c espera dois números reais (#c(re im))", line, col))
        Complex(items[1], items[2])
    elseif c in ('x', 'X')
        _next!(r); _read_radix!(r, 16, line, col, "x")
    elseif c in ('b', 'B')
        _next!(r); _read_radix!(r, 2, line, col, "b")
    elseif c in ('o', 'O')
        _next!(r); _read_radix!(r, 8, line, col, "o")
    else
        throw(ReaderError("dispatch '#$(c === nothing ? "" : c)' não suportado", line, col))
    end
end

# #| ... |# com aninhamento; o "#|" inicial já foi consumido.
function _skip_block_comment!(r::PosReader, line, col)
    depth = 1
    prev = nothing
    while depth > 0
        c = _next!(r)
        c === nothing && throw(ReaderError("EOF dentro de comentário de bloco (aberto aqui)", line, col))
        if prev == '|' && c == '#'
            depth -= 1
            prev = nothing
        elseif prev == '#' && c == '|'
            depth += 1
            prev = nothing
        else
            prev = c
        end
    end
end

# ---- strings e caracteres ---------------------------------------------------

function _read_string!(r::PosReader)
    line, col = r.line, r.col
    _next!(r)
    buf = IOBuffer()
    while true
        c = _next!(r)
        c === nothing && throw(ReaderError("EOF dentro de string (aberta aqui)", line, col))
        c == '"' && return String(take!(buf))
        if c == '\\'
            e = _next!(r)
            e === nothing && throw(ReaderError("EOF dentro de string (aberta aqui)", line, col))
            if e == 'u'
                hex = String([something(_next!(r), ' ') for _ in 1:4])
                hex = replace(hex, '"' => '?')
                n = tryparse(UInt32, hex; base=16)
                n === nothing && _err(r, "escape \\u inválido: \\u$hex")
                write(buf, Char(n))
            else
                esc = e == 'n' ? '\n' : e == 't' ? '\t' : e == 'r' ? '\r' :
                      e == '0' ? '\0' : e in "\"\\" ? e : nothing
                esc === nothing && _err(r, "escape inválido em string: \\$e")
                write(buf, esc)
            end
        else
            write(buf, c)
        end
    end
end

const NAMED_CHARS = Dict("newline" => '\n', "linefeed" => '\n', "space" => ' ', "tab" => '\t',
                         "return" => '\r', "backspace" => '\b', "page" => '\f',
                         "rubout" => '\x7f', "delete" => '\x7f', "nul" => '\0', "null" => '\0')

# #\c: o "#\" já foi consumido. O primeiro caractere vale mesmo se for delimitador.
function _read_char!(r::PosReader, line, col)
    first = _next!(r)
    first === nothing && throw(ReaderError("EOF depois de '#\\'", line, col))
    buf = IOBuffer()
    write(buf, first)
    while !_isterminating(_peek(r))
        write(buf, _next!(r))
    end
    tok = String(take!(buf))
    length(tok) == 1 && return first
    haskey(NAMED_CHARS, lowercase(tok)) && return NAMED_CHARS[lowercase(tok)]
    if (tok[1] == 'u' || tok[1] == 'U') && length(tok) in 5:9
        n = tryparse(UInt32, tok[2:end]; base=16)
        n !== nothing && isvalid(Char, n) && return Char(n)
    end
    throw(ReaderError("caractere desconhecido: #\\$tok", line, col))
end

# ---- átomos -----------------------------------------------------------------

_isdig(c) = '0' <= c <= '9'

const INT_RE = r"^[+-]?\d+$"
const FLOAT_RE = r"^[+-]?(\d+\.\d*|\.\d+|\d+)([eE][+-]?\d+)?$"
const FLOAT32_RE = r"^[+-]?(\d+\.?\d*|\.\d+)f[+-]?\d+$"

# Número ou nothing (então o token é um símbolo, como `1+` ou `-`).
function _parse_number(tok::String, line=0, col=0)
    if occursin(INT_RE, tok)
        return something(tryparse(Int, tok), parse(BigInt, tok))
    elseif occursin(FLOAT32_RE, tok)
        return _finite(tryparse(Float32, replace(tok, 'f' => 'e')), tok, line, col)
    elseif occursin(FLOAT_RE, tok) && any(c -> c in ".eE", tok)
        return _finite(tryparse(Float64, tok), tok, line, col)
    end
    nothing
end

function _finite(x, tok, line, col)
    (x === nothing || isinf(x)) && throw(ReaderError("número fora do intervalo: $tok", line, col))
    x
end

_list(args...) = Expr(:list, args...)

# Caminho Plot:plot -> Expr(:., :Plot, QuoteNode(:plot)); A:B:c aninha à esquerda.
function _path(tok::AbstractString, r::PosReader, line, col)
    parts = split(tok, ':'; keepempty=true)
    any(isempty, parts) && throw(ReaderError("símbolo inválido: $tok", line, col))
    ex = Symbol(parts[1])
    for p in parts[2:end]
        ex = Expr(:., ex, QuoteNode(Symbol(p)))
    end
    ex
end

function _read_atom!(r::PosReader)
    line, col = r.line, r.col
    tok = _read_token!(r)
    isempty(tok) && throw(ReaderError("caractere inesperado '$(_next!(r))'", line, col))
    c = tok[1]
    if _isdig(c) || (length(tok) > 1 && c in "+-." && (_isdig(tok[2]) || (tok[2] == '.' && length(tok) > 2 && _isdig(tok[3]))))
        n = _parse_number(tok, line, col)
        n === nothing || return n
    end
    tok == "nil" && return nothing
    tok == "true" && return true
    tok == "false" && return false
    tok == "::" && return Symbol("::")
    # x::T e ::T -> (:: x T) / (:: T)
    if (i = findfirst("::", tok)) !== nothing
        left = tok[1:prevind(tok, first(i))]
        right = tok[nextind(tok, last(i)):end]
        (isempty(right) || startswith(right, ":")) && throw(ReaderError("anotação de tipo inválida: $tok", line, col))
        T = _path(right, r, line, col)
        isempty(left) && return _list(Symbol("::"), T)
        return _list(Symbol("::"), _path(left, r, line, col), T)
    end
    if c == ':'
        length(tok) == 1 && throw(ReaderError("keyword inválida: $tok", line, col))
        return QuoteNode(Symbol(tok[2:end]))
    end
    occursin(':', tok) && return _path(tok, r, line, col)
    Symbol(tok)
end

# ---- API --------------------------------------------------------------------

"""
    read_form(io; eof_error=true, eof_value=nothing)

Lê uma forma de `io` (um `IO` ou um `PosReader`). No EOF antes de qualquer
forma, lança `ReaderError` se `eof_error`, senão devolve `eof_value`.
"""
function read_form(r::PosReader; eof_error::Bool=true, eof_value=nothing)
    while true
        x = _read_one!(r, nothing)
        if x === EOF_MARK
            eof_error && throw(ReaderError("EOF: nenhuma forma para ler", r.line, r.col))
            return eof_value
        end
        x === DISCARD && continue
        return x
    end
end

read_form(io::IO; kw...) = read_form(PosReader(io); kw...)

read_string(s::AbstractString; kw...) = read_form(IOBuffer(s); kw...)

function read_all(s::AbstractString)
    r = PosReader(IOBuffer(s))
    forms = Any[]
    while true
        x = read_form(r; eof_error=false, eof_value=EOF_MARK)
        x === EOF_MARK && return forms
        push!(forms, x)
    end
end
