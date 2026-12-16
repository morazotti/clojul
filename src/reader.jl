# reader: lê texto Clojure e devolve formas (dados de data.jl).
#
# - read_form(io)       lê uma forma de um stream (EOF -> erro, ou eof_value)
# - read_string(s)      lê a primeira forma de uma string
# - read_all(s)         lê todas as formas, em um Vector{Any}
#
# Formas de leitura: 'x -> (quote x); `x -> (syntax-quote x);
# ~x -> (clojure.core/unquote x); ~@x -> (clojure.core/unquote-splicing x);
# @x -> (clojure.core/deref x); #'x -> (var x); #_ descarta a próxima forma.
# Metadados (^:k, ^{...}, ^Tipo) devolvem WithMeta(forma, mapa).

struct ReaderError <: Exception
    msg::String
    line::Int
    col::Int
end

Base.showerror(io::IO, e::ReaderError) =
    print(io, "ReaderError: ", e.msg, " (linha ", e.line, ", coluna ", e.col, ")")

# Forma com metadados. Não afeta a igualdade das coleções; é o analyzer
# quem decide o que fazer com ela.
struct WithMeta
    form::Any
    meta::PMap
end

Base.:(==)(a::WithMeta, b::WithMeta) = a.form == b.form && a.meta == b.meta
Base.isequal(a::WithMeta, b::WithMeta) = a == b
Base.hash(a::WithMeta, h::UInt) = hash(a.form, hash(a.meta, hash(:WithMeta, h)))
print_str(io::IO, x::WithMeta) = (print(io, '^'); print_str(io, x.meta); print(io, ' '); print_str(io, x.form))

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

const EOF_MARK = :__clojul_eof__
struct Discard end   # resultado de #_ (nada lido)
const DISCARD = Discard()
struct Closer end    # o delimitador de fechamento esperado pelo contexto
const CLOSE = Closer()

_iswhite(c) = isspace(c) || c == ','
_isdelim(c) = c === nothing || _iswhite(c) || c in "()[]{}\";"
_isterminating(c) = c === nothing || _iswhite(c) || c in "()[]{}\";"

const CLOSERS = Dict('(' => ')', '[' => ']', '{' => '}')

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
        c = _next!(r)
        c == '\\' && buf.size == 0 && (write(buf, c); continue)
        write(buf, c)
    end
    String(take!(buf))
end

# Lê uma forma; devolve DISCARD para #_ e fecha-delimitador via `closer`.
# `closer` é o char de fechamento esperado pelo contexto (ou nothing).
function _read_one!(r::PosReader, closer)
    _skip_ws!(r)
    c = _peek(r)
    c === nothing && return EOF_MARK
    if c in ")]}"
        c == closer && return CLOSE
        line, col = r.line, r.col
        _next!(r)
        throw(ReaderError("delimitador inesperado '$c'", line, col))
    end
    _dispatch!(r, c)
end

# Lê a próxima forma de verdade (pulando #_); `what` descreve o contexto para EOF.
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
        _next!(r); items, = _read_seq!(r, ')', "lista"); PList(items)
    elseif c == '['
        _next!(r); items, = _read_seq!(r, ']', "vetor"); PVector(items)
    elseif c == '{'
        _next!(r); items, line, col = _read_seq!(r, '}', "mapa")
        isodd(length(items)) && throw(ReaderError("mapa precisa de número par de formas", line, col))
        m = hashmap()
        for i in 1:2:length(items)
            haskey(m.d, items[i]) && throw(ReaderError("chave duplicada no mapa: $(print_str(items[i]))", line, col))
            _put!(m, items[i], items[i+1])
        end
        m
    elseif c == '"'
        _read_string!(r)
    elseif c == '\\'
        _read_char!(r)
    elseif c == '\''
        _wrap!(r, "quote")
    elseif c == '`'
        _wrap!(r, "syntax-quote")
    elseif c == '~'
        _next!(r)
        if _peek(r) == '@'
            _next!(r); _wrap_next!(r, "clojure.core/unquote-splicing")
        else
            _wrap_next!(r, "clojure.core/unquote")
        end
    elseif c == '@'
        _wrap!(r, "clojure.core/deref")
    elseif c == '^'
        _read_meta!(r)
    elseif c == '#'
        _read_hash!(r)
    else
        _read_atom!(r)
    end
end

function _wrap!(r::PosReader, name)
    _next!(r)
    _wrap_next!(r, name)
end

function _wrap_next!(r::PosReader, name)
    line, col = r.line, r.col
    x = _read_form!(r, nothing, "forma após '$name'", line, col)
    PList(Any[Sym(name), x])
end

function _read_meta!(r::PosReader)
    line, col = r.line, r.col
    _next!(r)
    m = _read_form!(r, nothing, "metadado", line, col)
    meta = m isa Keyword ? hashmap(m, true) :
           m isa Sym || m isa AbstractString ? hashmap(keyword("tag"), m) :
           m isa PMap ? m :
           throw(ReaderError("metadado deve ser keyword, símbolo, string ou mapa", line, col))
    x = _read_form!(r, nothing, "forma após metadado", line, col)
    x isa Union{Sym,PList,PVector,PMap,PSet,WithMeta} ||
        throw(ReaderError("metadado só se aplica a símbolos e coleções", line, col))
    if x isa WithMeta
        merged = x.meta
        for k in meta.ks
            merged = assoc(merged, k, meta.d[k])
        end
        return WithMeta(x.form, merged)
    end
    WithMeta(x, meta)
end

function _read_hash!(r::PosReader)
    line, col = r.line, r.col
    _next!(r)
    c = _peek(r)
    if c == '{'
        _next!(r)
        items, = _read_seq!(r, '}', "conjunto")
        s = hashset()
        for x in items
            haskey(s.d, x) && throw(ReaderError("elemento duplicado no conjunto: $(print_str(x))", line, col))
            _add!(s, x)
        end
        s
    elseif c == '_'
        _next!(r)
        _read_form!(r, nothing, "forma após #_", line, col)
        DISCARD
    elseif c == '?'
        _next!(r)
        _peek(r) == '(' || throw(ReaderError("#? espera uma lista (#?(:cljl x :default y))", line, col))
        _next!(r)
        items, = _read_seq!(r, ')', "reader conditional")
        isodd(length(items)) && throw(ReaderError("#? precisa de pares característica/forma", line, col))
        for i in 1:2:length(items)
            k = items[i]
            k isa Keyword || throw(ReaderError("#? espera keywords de característica", line, col))
            (k == keyword("cljl") || k == keyword("default")) && return items[i+1]
        end
        DISCARD   # nenhum ramo serve: a forma some
    elseif c == '\''
        _next!(r)
        x = _read_form!(r, nothing, "forma após #'", line, col)
        PList(Any[Sym("var"), x])
    elseif c == '#'
        _next!(r)
        tok = _read_token!(r)
        tok == "Inf" ? Inf : tok == "-Inf" ? -Inf : tok == "NaN" ? NaN :
            throw(ReaderError("valor simbólico desconhecido ##$tok", line, col))
    else
        throw(ReaderError("dispatch '#$(c === nothing ? "" : c)' não suportado", line, col))
    end
end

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
                n = tryparse(UInt32, hex; base=16)
                n === nothing && _err(r, "escape \\u inválido: \\u$hex")
                write(buf, Char(n))
            else
                esc = e == 'n' ? '\n' : e == 't' ? '\t' : e == 'r' ? '\r' :
                      e == 'b' ? '\b' : e == 'f' ? '\f' :
                      e in "\"\\" ? e : nothing
                esc === nothing && _err(r, "escape inválido em string: \\$e")
                write(buf, esc)
            end
        else
            write(buf, c)
        end
    end
end

const NAMED_CHARS = Dict("newline" => '\n', "space" => ' ', "tab" => '\t',
                         "return" => '\r', "backspace" => '\b', "formfeed" => '\f')

function _read_char!(r::PosReader)
    line, col = r.line, r.col
    _next!(r)
    first = _next!(r)
    first === nothing && throw(ReaderError("EOF depois de '\\'", line, col))
    buf = IOBuffer()
    write(buf, first)
    while !_isterminating(_peek(r))
        write(buf, _next!(r))
    end
    tok = String(take!(buf))
    length(tok) == 1 && return first
    haskey(NAMED_CHARS, tok) && return NAMED_CHARS[tok]
    if tok[1] == 'u' && length(tok) == 5
        n = tryparse(UInt32, tok[2:end]; base=16)
        n !== nothing && return Char(n)
    end
    throw(ReaderError("char desconhecido: \\$tok", line, col))
end

const INT_RE = r"^[+-]?(\d+|0[xX][0-9a-fA-F]+|0[0-7]+)N?$"
const FLOAT_RE = r"^[+-]?\d+(\.\d*)?([eE][+-]?\d+)?M?$"

function _parse_number(tok::String)
    if occursin(r"^[+-]?0\d+N?$", tok)
        s = endswith(tok, "N") ? tok[1:end-1] : tok
        occursin(r"^[+-]?0[0-7]+$", s) || return nothing
        v = parse(BigInt, lstrip(s, ['+', '-']); base=8)
        v = s[1] == '-' ? -v : v
        return typemin(Int) <= v <= typemax(Int) ? Int(v) : v
    elseif occursin(r"^[+-]?\d+N?$", tok)
        s = endswith(tok, "N") ? tok[1:end-1] : tok
        return something(tryparse(Int, s), parse(BigInt, s))
    elseif occursin(r"^[+-]?0[xX][0-9a-fA-F]+$", tok)
        neg = tok[1] == '-'
        s = lstrip(tok, ['+', '-'])
        v = parse(BigInt, s[3:end]; base=16)
        v = neg ? -v : v
        return typemin(Int) <= v <= typemax(Int) ? Int(v) : v
    elseif occursin(FLOAT_RE, tok)
        return parse(Float64, endswith(tok, "M") ? tok[1:end-1] : tok)
    end
    nothing
end

function _read_atom!(r::PosReader)
    line, col = r.line, r.col
    tok = _read_token!(r)
    isempty(tok) && throw(ReaderError("caractere inesperado '$(_next!(r))'", line, col))
    if tok[1] in "0123456789" || (length(tok) > 1 && tok[1] in "+-" && isdigit(tok[2]))
        n = _parse_number(tok)
        n === nothing && throw(ReaderError("número inválido: $tok", line, col))
        return n
    end
    tok == "nil" && return nothing
    tok == "true" && return true
    tok == "false" && return false
    if tok[1] == ':'
        (length(tok) == 1 || tok == "::" || tok[2] == ':' || endswith(tok, "/")) &&
            throw(ReaderError("keyword inválida: $tok", line, col))
        return keyword(tok[2:end])
    end
    (endswith(tok, "/") && tok != "/") && throw(ReaderError("símbolo inválido: $tok", line, col))
    Sym(tok)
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
