# Loader: carrega arquivos-fonte uma forma de topo por vez.
#
# Cada forma é lida, macroexpandida/compilada e avaliada antes de a seguinte ser
# compilada: um `defmacro`/`defun` só existe para a forma seguinte depois de
# avaliado (World Age; ver `eval_form`).
#
# Extensão do código-fonte: `.lisp`.

const SOURCE_EXTS = (".lisp",)

"""
    find_source(base; dirs=["."]) -> Union{String,Nothing}

Procura `base` (caminho relativo, com ou sem a extensão `.lisp`) em `dirs`.
"""
function find_source(base::AbstractString; dirs=["."])
    for d in dirs
        p = joinpath(d, base)
        isfile(p) && splitext(p)[2] in SOURCE_EXTS && return p
        for ext in SOURCE_EXTS
            isfile(p * ext) && return p * ext
        end
    end
    nothing
end

"Descreve um erro de leitura, compilação ou execução para o usuário."
function error_message(e)
    e isa ReaderError ? string("Erro de leitura: ", e.msg, " (linha ", e.line, ", coluna ", e.col, ")") :
    e isa CompileError ? string("Erro de compilação: ", e.msg) :
    string("Erro: ", sprint(showerror, e))
end

"""
    load_string(src, env=new_env()) -> valor

Lê e avalia `src` forma a forma em `env`; devolve o valor da última forma. A
leitura é incremental: um erro de leitura depois de uma forma boa não desfaz
a avaliação dela.
"""
function load_string(src::AbstractString, env::CEnv=new_env())
    r = PosReader(IOBuffer(src))
    v = nothing
    while true
        f = read_form(r; eof_error=false, eof_value=EOF_MARK)
        f === EOF_MARK && return v
        v = eval_form(f, env)
    end
end

"""
    load_file(path, env=new_env(); err=stderr) -> Bool

Executa o arquivo forma a forma em `env`. Em erro, imprime `arquivo:linha:coluna`
(leitura) ou `arquivo:linha` (início da forma) em `err`, para e devolve `false`.
"""
function load_file(path::AbstractString, env::CEnv=new_env(); err::IO=stderr)
    isfile(path) || (println(err, "clojul: arquivo não encontrado: ", path); return false)
    r = PosReader(IOBuffer(read(path, String)))
    while true
        line = r.line
        try
            _skip_ws!(r)   # a linha da forma é a do primeiro token, não a de um comentário
            line = r.line
            f = read_form(r; eof_error=false, eof_value=EOF_MARK)
            f === EOF_MARK && return true
            eval_form(f, env)
        catch e
            e isa InterruptException && rethrow()
            where_ = e isa ReaderError ? string(path, ":", e.line, ":", e.col) : string(path, ":", line)
            println(err, where_, ": ", error_message(e))
            return false
        end
    end
end
