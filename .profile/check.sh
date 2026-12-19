#!/usr/bin/env bash
# check: run each exercise and compare its output with ref_output/<name>.txt
#   check            check every exercise that has a reference output
#   check part1      check one exercise (part1.py against ref_output/part1.txt)

source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/lib.sh"
cd "$WS_ROOT" || exit 1
REF=ref_output
TIME_LIMIT=10

bold=$'\e[1m'; dim=$'\e[2m'; red=$'\e[31m'; green=$'\e[32m'; yellow=$'\e[33m'; off=$'\e[0m'

if [[ ! -d $REF ]]; then
    echo "This workshop has no expected outputs to check against (no $REF folder)."
    exit 0
fi

names=()
if (( $# )); then
    for a in "$@"; do a=${a%.py}; a=${a%.txt}; names+=("${a##*/}"); done
else
    for f in "$REF"/*.txt; do [[ -e $f ]] && names+=("$(basename "$f" .txt)"); done
fi

total_ok=0 total=0
for name in "${names[@]}"; do
    expected="$REF/$name.txt"
    echo "${bold}$name.py${off}"
    if [[ ! -f $expected ]]; then echo "  ${yellow}No expected output for $name.${off}"; continue; fi
    if [[ ! -f $name.py ]]; then echo "  ${yellow}$name.py not found.${off}"; continue; fi

    out=$(mktemp); err=$(mktemp)
    timeout "$TIME_LIMIT" python3 "$name.py" < /dev/null > "$out" 2> "$err"
    code=$?

    n=$(grep -c '' "$expected"); good=0
    for (( i = 1; i <= n; i++ )); do
        [[ $(sed -n "${i}p" "$expected") == "$(sed -n "${i}p" "$out")" ]] && (( good++ ))
    done
    extra=$(( $(grep -c '' "$out") - n ))
    (( total_ok += good, total += n ))

    if (( code == 124 )); then
        echo "  ${red}Stopped after ${TIME_LIMIT}s. Is there an endless loop, or an input() waiting?${off}"
    elif (( code != 0 )); then
        echo "  ${red}Your program stopped with an error:${off}"
        tail -n 8 "$err" | sed 's/^/    /'
    fi
    if (( good == n && extra <= 0 && code == 0 )); then
        echo "  ${green}All $n lines match.${off}"
    else
        echo "  $good of $n lines match.$( (( extra > 0 )) && echo " Your program printed $extra extra line(s).")"
        echo "  ${dim}Differences (- expected, + yours):${off}"
        diff -u --label expected --label yours <(sed '$a\' "$expected") <(sed '$a\' "$out") | tail -n +3 | head -n 20 | sed 's/^/    /'
    fi
    rm -f "$out" "$err"
    echo
done
(( total )) && echo "${bold}Total: $total_ok / $total lines match.${off}"
