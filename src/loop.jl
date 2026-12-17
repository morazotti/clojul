# loop, phase 1 (issue 61z.4): for/as in|across|from|upfrom|downfrom|to|upto|below|downto|above|by|=/then,
# with, repeat, while, until, collect, sum (+ into), do, initially, finally, return.
#
# A loop is parsed into a list of LoopClause structs by per-keyword parsers (LOOP_CLAUSES), then each
# clause emits code into a LoopGen through a `_loop_emit!` method. Phase 2 (count, maximize, when, ...)
# adds an entry to LOOP_CLAUSES, a struct and an emit method; nothing else changes.
#
# Expansion: let (bindings) initially; while true (tests/steps/body) end; finally; result.
# Everything is a plain Julia while loop with local accumulators; `return` goes through a block nil.

abstract type LoopClause end
struct LWith <: LoopClause;     var::Symbol; init; end
struct LInitially <: LoopClause; forms::Vector{Any}; end
struct LFinally <: LoopClause;  forms::Vector{Any}; end
struct LForIn <: LoopClause;    var::Symbol; seq; end
struct LForRange <: LoopClause
    var::Symbol; from; limit; limkind::Symbol; down::Bool; by
end
struct LForEq <: LoopClause;    var::Symbol; init; then; has_then::Bool; end
struct LRepeat <: LoopClause;   n; end
struct LTest <: LoopClause;     until::Bool; form; end
struct LCollect <: LoopClause;  form; into::Union{Symbol,Nothing}; end
struct LSum <: LoopClause;      form; into::Union{Symbol,Nothing}; end
struct LDo <: LoopClause;       forms::Vector{Any}; end
struct LReturn <: LoopClause;   form; end

mutable struct LoopParser
    toks::Vector{Any}
    i::Int
    clauses::Vector{LoopClause}
    start::Int   # index of the keyword of the clause being parsed, for messages
end

const LOOP_CLAUSES = Dict{Symbol,Function}()

_lkw(x) = x isa Symbol ? Symbol(lowercase(lstrip(c -> c == ':', String(x)))) : nothing

function _loop_fail(p::LoopParser, msg)
    stop = min(length(p.toks), max(p.i - 1, p.start) + 1)
    clause = join((print_str(t) for t in p.toks[p.start:stop]), " ")
    throw(CompileError("loop: $msg in clause `$clause`"))
end

function _lnext!(p::LoopParser, what)
    p.i > length(p.toks) && _loop_fail(p, "missing $what")
    x = p.toks[p.i]
    p.i += 1
    x
end
_lpeek(p::LoopParser) = p.i <= length(p.toks) ? _lkw(p.toks[p.i]) : nothing

function _lvar!(p::LoopParser, what="variable")
    v = _lnext!(p, what)
    v isa Symbol && !startswith(String(v), ":") || _loop_fail(p, "expected a variable, got $(print_str(v))")
    kebab_to_snake(v)
end

# compound forms up to the next loop keyword (do, initially, finally)
function _lforms!(p::LoopParser)
    forms = Any[]
    while p.i <= length(p.toks) && _islist(p.toks[p.i])
        push!(forms, p.toks[p.i]); p.i += 1
    end
    isempty(forms) && _loop_fail(p, "expected at least one compound form")
    forms
end

function _loop_parse(toks::Vector{Any})
    p = LoopParser(toks, 1, LoopClause[], 1)
    while p.i <= length(toks)
        p.start = p.i
        t = toks[p.i]
        kw = _lkw(t)
        parser = kw === nothing ? nothing : get(LOOP_CLAUSES, kw, nothing)
        if parser === nothing
            p.i = p.start + 1
            _loop_fail(p, kw === nothing ? "expected a loop keyword, got $(print_str(t))" :
                                           "unknown loop keyword $(print_str(t))")
        end
        p.i += 1
        parser(p)
    end
    p.clauses
end

const _RANGE_KW = (:from, :upfrom, :downfrom, :to, :upto, :below, :downto, :above, :by)

function _parse_for(p::LoopParser)
    var = _lvar!(p)
    kw = _lkw(_lnext!(p, "for-clause keyword"))
    if kw === :in || kw === :across
        push!(p.clauses, LForIn(var, _lnext!(p, "sequence")))
    elseif kw === :(=) || kw === Symbol("=")
        init = _lnext!(p, "initial value")
        if _lpeek(p) === :then
            p.i += 1
            push!(p.clauses, LForEq(var, init, _lnext!(p, "then form"), true))
        else
            push!(p.clauses, LForEq(var, init, nothing, false))
        end
    elseif kw in _RANGE_KW
        p.i -= 1
        from = limit = by = missing
        limkind = :none
        down = false
        while (k = _lpeek(p)) in _RANGE_KW
            p.i += 1
            val = _lnext!(p, "value after $k")
            if k in (:from, :upfrom, :downfrom)
                from === missing || _loop_fail(p, "duplicate $k")
                from = val; down |= k === :downfrom
            elseif k === :by
                by === missing || _loop_fail(p, "duplicate by")
                by = val
            else
                limit === missing || _loop_fail(p, "duplicate limit $k")
                limit = val; limkind = k === :upto ? :to : k
                down |= k in (:downto, :above)
            end
        end
        if from === missing
            down && _loop_fail(p, "downward iteration needs a from/downfrom value")
            from = 0
        end
        push!(p.clauses, LForRange(var, from, limit === missing ? nothing : limit, limkind, down,
                                   by === missing ? 1 : by))
    elseif kw === :on || kw === :being
        _loop_fail(p, "`$(print_str(kw))` is not supported yet")
    else
        _loop_fail(p, "unknown for-clause keyword $(print_str(kw))")
    end
end
LOOP_CLAUSES[:for] = _parse_for
LOOP_CLAUSES[:as] = _parse_for

LOOP_CLAUSES[:with] = p -> begin
    var = _lvar!(p)
    init = nothing
    if _lpeek(p) === Symbol("=")
        p.i += 1
        init = _lnext!(p, "initial value")
    end
    push!(p.clauses, LWith(var, init))
end
LOOP_CLAUSES[:repeat] = p -> push!(p.clauses, LRepeat(_lnext!(p, "count")))
LOOP_CLAUSES[:while] = p -> push!(p.clauses, LTest(false, _lnext!(p, "test form")))
LOOP_CLAUSES[:until] = p -> push!(p.clauses, LTest(true, _lnext!(p, "test form")))
LOOP_CLAUSES[:do] = p -> push!(p.clauses, LDo(_lforms!(p)))
LOOP_CLAUSES[:doing] = LOOP_CLAUSES[:do]
LOOP_CLAUSES[:initially] = p -> push!(p.clauses, LInitially(_lforms!(p)))
LOOP_CLAUSES[:finally] = p -> push!(p.clauses, LFinally(_lforms!(p)))
LOOP_CLAUSES[:return] = p -> push!(p.clauses, LReturn(_lnext!(p, "value")))

function _parse_accum(ctor)
    p -> begin
        form = _lnext!(p, "form")
        into = nothing
        if _lpeek(p) === :into
            p.i += 1
            into = _lvar!(p)
        end
        push!(p.clauses, ctor(form, into))
    end
end
LOOP_CLAUSES[:collect] = _parse_accum(LCollect)
LOOP_CLAUSES[:collecting] = LOOP_CLAUSES[:collect]
LOOP_CLAUSES[:sum] = _parse_accum(LSum)
LOOP_CLAUSES[:summing] = LOOP_CLAUSES[:sum]

# ---- code generation ----

mutable struct LoopGen
    env::CEnv
    binds::Vector{Any}      # assignments of the let
    initially::Vector{Any}
    body::Vector{Any}       # per-iteration code, in clause order
    steps::Vector{Any}      # end-of-iteration code
    finally_::Vector{Any}
    acc::Union{Nothing,Tuple{Symbol,Symbol}}   # default accumulator: (kind, var)
    into::Set{Symbol}
    hints::Vector{Any}      # (seq var) usable to sizehint the default collect
end

_lbind!(g::LoopGen, v::Symbol) = (g.env = _bind(g.env, [v]); v)

# binds a temporary to an already compiled expression (numeric literals stay inline)
function _ltmp!(g::LoopGen, name, expr)
    expr isa Number && return expr
    t = _gensym(name)
    push!(g.binds, Expr(:(=), t, expr))
    t
end
_lbreak_if(c) = Expr(:if, c, Expr(:break))

function _loop_emit!(c::LWith, g::LoopGen)
    init = compile_form(c.init, g.env)
    _lbind!(g, c.var)
    push!(g.binds, Expr(:(=), c.var, init))
end
_loop_emit!(c::LInitially, g::LoopGen) = append!(g.initially, compile_form(f, g.env) for f in c.forms)
_loop_emit!(c::LFinally, g::LoopGen) = append!(g.finally_, compile_form(f, g.env) for f in c.forms)
_loop_emit!(c::LDo, g::LoopGen) = append!(g.body, compile_form(f, g.env) for f in c.forms)
_loop_emit!(c::LReturn, g::LoopGen) = push!(g.body, _return_from(nothing, c.form, g.env))
function _loop_emit!(c::LTest, g::LoopGen)
    t = _test(compile_form(c.form, g.env))
    push!(g.body, _lbreak_if(c.until ? t : Expr(:call, :!, t)))
end
function _loop_emit!(c::LRepeat, g::LoopGen)
    n = _gensym("repeat")
    push!(g.binds, Expr(:(=), n, compile_form(c.n, g.env)))
    push!(g.body, _lbreak_if(Expr(:call, :<=, n, 0)), Expr(:(=), n, Expr(:call, :-, n, 1)))
    push!(g.hints, n)
end
function _loop_emit!(c::LForIn, g::LoopGen)
    seq, it = _gensym("seq"), _gensym("iter")
    push!(g.binds, Expr(:(=), seq, Expr(:call, _R(@__MODULE__, :_seq), compile_form(c.seq, g.env))),
                   Expr(:(=), it, Expr(:call, _R(Base, :iterate), seq)))
    _lbind!(g, c.var)
    push!(g.body, _lbreak_if(Expr(:call, :(===), it, nothing)),
                  Expr(:(=), c.var, Expr(:ref, it, 1)))
    push!(g.steps, Expr(:(=), it, Expr(:call, _R(Base, :iterate), seq, Expr(:ref, it, 2))))
    push!(g.hints, Expr(:call, _R(Base, :length), seq))
end
function _loop_emit!(c::LForRange, g::LoopGen)
    from = compile_form(c.from, g.env)
    lim = c.limit === nothing ? nothing : _ltmp!(g, "limit", compile_form(c.limit, g.env))
    by = _ltmp!(g, "by", compile_form(c.by, g.env))
    _lbind!(g, c.var)
    push!(g.binds, Expr(:(=), c.var, from))
    if lim !== nothing
        cmp = c.limkind === :to ? :> : c.limkind === :below ? :(>=) : c.limkind === :downto ? :< : :(<=)
        push!(g.body, _lbreak_if(Expr(:call, cmp, c.var, lim)))
    end
    push!(g.steps, Expr(:(=), c.var, Expr(:call, c.down ? :- : :+, c.var, by)))
end
function _loop_emit!(c::LForEq, g::LoopGen)
    init = compile_form(c.init, g.env)
    _lbind!(g, c.var)
    if c.has_then
        push!(g.binds, Expr(:(=), c.var, init))
        push!(g.steps, Expr(:(=), c.var, compile_form(c.then, g.env)))
    else
        push!(g.body, Expr(:(=), c.var, init))
    end
end

# accumulators: the default one is anonymous (and the loop's value); `into v` binds a user variable
function _accumulator!(g::LoopGen, kind::Symbol, into)
    init = kind === :collect ? Expr(:ref, :Any) : 0
    if into !== nothing
        into in g.into && return into
        push!(g.into, into)
        _lbind!(g, into)
        push!(g.binds, Expr(:(=), into, init))
        return into
    end
    if g.acc === nothing
        v = _gensym(String(kind))
        g.acc = (kind, v)
        push!(g.binds, Expr(:(=), v, init))
        return v
    end
    g.acc[1] === kind || throw(CompileError("loop: cannot mix collect and sum into the default result; use `into`"))
    g.acc[2]
end
function _loop_emit!(c::LCollect, g::LoopGen)
    v = _accumulator!(g, :collect, c.into)
    push!(g.body, Expr(:call, _R(Base, :push!), v, compile_form(c.form, g.env)))
end
function _loop_emit!(c::LSum, g::LoopGen)
    v = _accumulator!(g, :sum, c.into)
    push!(g.body, Expr(:(=), v, Expr(:call, :+, v, compile_form(c.form, g.env))))
end

_loop_hint(acc, n::Integer) = (sizehint!(acc, n); nothing)

function _loop_expand(a, e::CEnv)
    benv, entry = _push_block(e, nothing, :label)
    g = LoopGen(benv, Any[], Any[], Any[], Any[], Any[], nothing, Set{Symbol}(), Any[])
    if isempty(a) || !(a[1] isa Symbol)   # simple loop: (loop form...)
        all(_islist, a) || throw(CompileError("loop: expected a compound form or a loop keyword, got " *
                                              print_str(first(x for x in a if !_islist(x)))))
        push!(g.body, (compile_form(f, g.env) for f in a)...)
    else
        for c in _loop_parse(Vector{Any}(a))
            _loop_emit!(c, g)
        end
    end
    pre = Any[]
    if g.acc !== nothing && g.acc[1] === :collect && !isempty(g.hints)
        # size hint: the first for-in / repeat bounds the number of iterations
        h = g.hints[1]
        push!(pre, Expr(:call, _R(@__MODULE__, :_loop_hint), g.acc[2], h))
    end
    loop = Expr(:while, true, Expr(:block, g.body..., g.steps...))
    result = g.acc === nothing ? nothing : g.acc[2]
    whole = Expr(:let, Expr(:block, g.binds...),
                 Expr(:block, pre..., g.initially..., loop, g.finally_..., result))
    _wrap_block(entry, whole)
end

@special "loop" a e _loop_expand(a, e)
