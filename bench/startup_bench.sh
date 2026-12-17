#!/usr/bin/env bash
# Tempo de início: `using Lia`, primeiro eval (-e) e REPL com uma sessão curta.
# Uso: bench/startup_bench.sh [N]   (N repetições; mediana em ms)
root="$(cd "$(dirname "$0")/.." && pwd)"
n=${1:-5}
med() { sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}'; }
now() { date +%s%N; }
t() { local s=$(now); "$@" >/dev/null 2>&1; echo $(( ($(now) - s) / 1000000 )); }
J=(julia --startup-file=no --project="$root")
for spec in \
  "using Lia|using Lia" \
  "primeiro eval|using Lia; Lia.eval_string(\"(+ 1 2)\")" \
  "eval de defun/let/cond|using Lia; Lia.eval_string(\"(defun f (x) (let ((y (* x 2))) (cond ((> y 3) y) (t 0)))) (mapcar #'f '(1 2 3))\")" ; do
  name=${spec%%|*}; code=${spec#*|}
  printf '%-26s %s ms\n' "$name" "$(for _ in $(seq $n); do t "${J[@]}" -e "$code"; done | med)"
done
printf '%-26s %s ms\n' "REPL (3 linhas)" "$(for _ in $(seq $n); do
  s=$(now); printf '(defun f (x) (* x 2))\n(mapcar (function f) (list 1 2 3))\n(+ 1 2)\n' | "${J[@]}" -e 'using Lia; Lia.repl(stdin, stdout; prompt=false)' >/dev/null 2>&1; echo $(( ($(now) - s) / 1000000 )); done | med)"
