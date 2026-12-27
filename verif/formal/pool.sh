#!/usr/bin/env bash
# pool.sh prep <plan> | run <plan> <jobs> | status <plan>
# Runs the checks of several cores from one list, <jobs> at a time. A plan has one group per line:
#   <group> <core> <SECURE> <isa> <depth> <trigger> <liveness depth> <solver> <filter regex>
# prep makes the checks of every group (run.sh). run works through all checks that have no result
# yet, in the order of the plan. xargs takes one more job on SIGUSR1, one less on SIGUSR2.
# <work>/pool.log gets: group, check, result, CPU seconds, wall seconds.
# Environment: WORK (work directory with one source directory per core), T CPU limit per process.
set -uo pipefail
H=$(cd "$(dirname "$0")" && pwd); : "${WORK:?}" "${RISCV_FORMAL:?}"; PLAN=$2; export T=${T:-3600} WORK RISCV_FORMAL
list(){ while read -r g c s isa d t l sol f; do case "$g" in ''|\#*) continue;; esac
  for x in $(cd "$RISCV_FORMAL/cores/or5_p_$g/checks" && ls *.sby | sed 's/.sby//' | grep -E "$f"); do echo "$g $x"; done; done < "$PLAN"; }
res(){ cut -d' ' -f1 "$RISCV_FORMAL/cores/or5_p_$1/checks/$2/status" 2>/dev/null | head -1; }
job(){ cd "$RISCV_FORMAL/cores/or5_p_$1/checks" || exit; case "$(cut -d' ' -f1 $2/status 2>/dev/null | head -1)" in PASS|FAIL) exit;; esac
  a=$(date +%s); (ulimit -t $T; sby -f $2.sby > $2.out 2>&1); s=$(cut -d' ' -f1,3 $2/status 2>/dev/null | head -1)
  case "$s" in PASS*|FAIL*) ;; *) grep -qE 'returncode=(137|152|-9|-24)|Killed|CPU time' $2.out && s="LIMIT -" || s="${s:-ERROR -}";; esac
  echo "$1 $2 $s $(( $(date +%s)-a ))" >> "$WORK/pool.log"; }
export -f job
case $1 in
prep) while read -r g c s isa d t l sol f; do case "$g" in ''|\#*) continue;; esac
  CORE=$c D=$d TRIG=$t L=$l SOLVER=$sol FILTER='^$' bash $H/run.sh $WORK/$c $WORK/p_$g $isa $s < /dev/null | head -1; done < "$PLAN";;
run) list | xargs -P "$3" -L1 bash -c 'job $0 $1';;
status) while read -r g x; do echo "$g $(res $g $x)"; done < <(list) | sort | uniq -c;;
esac
