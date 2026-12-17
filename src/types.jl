# Especificadores de tipo CL -> tipos Julia (Expr/Symbol), e declarações
# (declare (type T x...)). Usado por the, declare, x::T e pelo compilador.
#
# Tabela fechada de nomes de CL; símbolos capitalizados (Int, Vector, Float64) e
# Mod:Tipo passam direto; (Vector T) vira Vector{T}. Especificador desconhecido
# gera aviso (não erro) e vira Any.

const TYPE_TABLE = Dict{Symbol,Any}(
    :t => :Any, :null => :Nothing, :fixnum => :Int, :integer => :Integer,
    :bignum => :BigInt, :real => :Real, :number => :Number, :rational => :Rational,
    :ratio => :Rational, :float => :AbstractFloat, :double_float => :Float64,
    :single_float => :Float32, :short_float => :Float32, :long_float => :Float64,
    :string => :String, :character => :Char, :symbol => :Symbol, :keyword => :Symbol,
    :boolean => :Bool, :complex => :Complex, :function => :Function,
    :hash_table => :Dict, :vector => :Vector, :array => :Array,
    :simple_vector => :(Vector{Any}), :unsigned_byte => :UInt)

# Declarações que não são de tipo: aceitas e ignoradas.
const NON_TYPE_DECLS = Set{Symbol}([:ignore, :ignorable, :optimize, :special, :inline,
    :notinline, :ftype, :dynamic_extent, :declaration])

_type_warn(spec) = (@warn "especificador de tipo desconhecido: $(print_str(spec)); usando Any"; :Any)

# Nomes de tipos de CL (kebab) -> chave da tabela.
_type_key(s::Symbol) = (k = kebab_to_snake(s); haskey(TYPE_TABLE, k) ? k : nothing)

_is_dim(x) = x === Symbol("*") || x isa Integer

"""
    julia_type(spec) -> Symbol | Expr

Traduz um especificador de tipo de CL para um tipo do Julia (como Expr).
"""
function julia_type(spec)
    if spec isa Symbol
        k = _type_key(spec)
        k === nothing || return TYPE_TABLE[k]
        haskey(STRUCT_TYPES, kebab_to_snake(spec)) && return STRUCT_TYPES[kebab_to_snake(spec)]
        str = String(spec)
        isuppercase(first(str)) && return kebab_to_snake(spec)
        return _type_warn(spec)
    elseif spec === nothing
        return :Nothing
    elseif spec === true || spec === :t
        return :Any
    elseif spec isa Expr && spec.head === :.   # Mod:Tipo
        return Expr(:., spec.args[1], spec.args[2])
    elseif _islist(spec) && !isempty(spec.args) && spec.args[1] isa Symbol
        h, args = spec.args[1], spec.args[2:end]
        k = _type_key(h)
        if k === :vector && length(args) in (1, 2)
            return Expr(:curly, :Vector, julia_type(args[1]))
        elseif k === :array || h === Symbol("simple-array")
            isempty(args) && return :Array
            et = args[1] === Symbol("*") ? :Any : julia_type(args[1])
            dims = length(args) < 2 || args[2] === Symbol("*") ? nothing :
                   args[2] isa Integer ? args[2] :
                   _islist(args[2]) && all(_is_dim, args[2].args) ? length(args[2].args) :
                   (return _type_warn(spec))
            dims === nothing && return Expr(:curly, :Array, et)
            return dims == 1 ? Expr(:curly, :Vector, et) : dims == 2 ? Expr(:curly, :Matrix, et) :
                   Expr(:curly, :Array, et, dims)
        elseif k === :complex && length(args) == 1
            return Expr(:curly, :Complex, julia_type(args[1]))
        elseif k === :integer && length(args) in (1, 2)   # (integer lo hi)
            return :Integer
        elseif h === :or && !isempty(args)
            return Expr(:curly, :Union, map(julia_type, args)...)
        elseif k === nothing && isuppercase(first(String(h)))   # (Vector Float64)
            return Expr(:curly, kebab_to_snake(h), map(julia_type, args)...)
        end
    end
    _type_warn(spec)
end

"""
    parse_declarations(forms) -> (decls::Dict{Symbol,Any}, resto)

Separa os `(declare ...)` do início de `forms`. `decls` mapeia o nome (snake_case)
de cada variável ao tipo Julia declarado por `(type T x...)` ou `(T x...)`.
"""
function parse_declarations(forms)
    decls = Dict{Symbol,Any}()
    i = 1
    while i <= length(forms) && _islist(forms[i]) && _head(forms[i]) === :declare
        for d in forms[i].args[2:end]
            _islist(d) && !isempty(d.args) && d.args[1] isa Symbol ||
                throw(CompileError("declare: declaração inválida $(print_str(d))"))
            h, rest = d.args[1], d.args[2:end]
            kebab_to_snake(h) in NON_TYPE_DECLS && continue
            if h === :type
                isempty(rest) && throw(CompileError("declare: (type T var...) sem tipo"))
                T, vars = julia_type(rest[1]), rest[2:end]
            else
                T, vars = julia_type(h), rest
            end
            for v in vars
                v isa Symbol || throw(CompileError("declare: variável inválida $(print_str(v))"))
                decls[kebab_to_snake(v)] = T
            end
        end
        i += 1
    end
    decls, forms[i:end]
end

# ---- defstruct: registro dos tipos e acessores definidos -------------------

# nome Lisp (snake) -> nome do tipo Julia (CamelCase); usado por julia_type
# para aceitar (x::ponto) / (the ponto x) além de Ponto.
const STRUCT_TYPES = Dict{Symbol,Symbol}()
# acessor (snake) -> (campo, mutável?); usado por setf.
const STRUCT_ACCESSORS = Dict{Symbol,Tuple{Symbol,Bool}}()
# (módulo, tipo) -> assinatura, para recusar redefinição incompatível.
const STRUCT_SIGS = Dict{Tuple{Module,Symbol},Any}()
