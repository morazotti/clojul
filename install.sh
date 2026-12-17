#!/usr/bin/env bash
# Instala o Lia fora do checkout (enquanto não está no registro do Julia).
#   ./install.sh [--prefix DIR] [--repo URL_OU_CAMINHO] [--ref REF] [--uninstall]
# Clona o repositório em PREFIX/share/lia, instancia as dependências e liga
# PREFIX/bin/lia. Idempotente: rodar de novo atualiza a instalação.
# Variáveis equivalentes: LIA_PREFIX, LIA_REPO, LIA_REF, LIA_MIN_JULIA.
set -euo pipefail

# Um ambiente Julia herdado (ex.: de Pkg.test) não deve vazar para o julia filho.
unset JULIA_PROJECT JULIA_LOAD_PATH

prefix="${LIA_PREFIX:-$HOME/.local}"
repo="${LIA_REPO:-git@github.com:morazotti/lia.jl.git}"
ref="${LIA_REF:-}"
min_julia="${LIA_MIN_JULIA:-1.10}"
uninstall=0

die() { echo "install.sh: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --prefix) [ $# -ge 2 ] || die "--prefix precisa de um valor"; prefix="$2"; shift 2 ;;
    --repo) [ $# -ge 2 ] || die "--repo precisa de um valor"; repo="$2"; shift 2 ;;
    --ref) [ $# -ge 2 ] || die "--ref precisa de um valor"; ref="$2"; shift 2 ;;
    --uninstall) uninstall=1; shift ;;
    -h|--help) sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "opção desconhecida: $1" ;;
  esac
done

case "$prefix" in /*) ;; *) prefix="$PWD/$prefix" ;; esac
case "$repo" in
  */*) if [ -e "$repo" ]; then repo="$(cd "$repo" && pwd)"; fi ;;
esac
share="$prefix/share/lia"
link="$prefix/bin/lia"

if [ "$uninstall" = 1 ]; then
  if [ -L "$link" ] && [[ "$(readlink "$link")" == "$share/"* ]]; then
    rm "$link"
  elif [ -e "$link" ]; then
    echo "mantendo $link (não aponta para $share)" >&2
  fi
  rm -rf "$share"
  echo "Lia removido de $prefix"
  exit 0
fi

command -v julia >/dev/null 2>&1 || die "julia não encontrado no PATH (https://julialang.org/downloads/)"
command -v git >/dev/null 2>&1 || die "git não encontrado no PATH"

have="$(julia --startup-file=no -e 'print(VERSION.major, ".", VERSION.minor)')"
ok="$(julia --startup-file=no -e 'print(VERSION >= VersionNumber(ARGS[1]))' "$min_julia.0")"
[ "$ok" = true ] || die "Julia $have é antigo demais (mínimo $min_julia)"

if [ -d "$share/.git" ]; then
  git -C "$share" remote set-url origin "$repo"
  git -C "$share" fetch --quiet origin ${ref:-HEAD}
  git -C "$share" checkout --quiet --force --detach FETCH_HEAD
else
  [ ! -e "$share" ] || die "$share existe e não é uma instalação do Lia"
  mkdir -p "$(dirname "$share")"
  git clone --quiet "$repo" "$share"
  [ -z "$ref" ] || git -C "$share" checkout --quiet --detach "$ref"
fi

julia --startup-file=no --project="$share" -e 'using Pkg; Pkg.instantiate(); Pkg.precompile()'

mkdir -p "$prefix/bin"
if [ -e "$link" ] && [ ! -L "$link" ]; then die "$link existe e não é um link"; fi
ln -sfn "$share/bin/lia" "$link"

echo "Lia instalado em $share (comando: $link)"
case ":$PATH:" in
  *":$prefix/bin:"*) ;;
  *) echo "Adicione $prefix/bin ao PATH:  export PATH=\"$prefix/bin:\$PATH\"" ;;
esac
