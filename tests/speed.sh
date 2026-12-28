#!/bin/bash
# Speed test: "python3 -m pip list" against pip-pulse on this computer.
# Usage: sh tests/speed.sh [RUNS]     RUNS is 20 when it is left out.
# PROGRAM=/path/to/program skips the build and measures that program instead.
[ -n "${BASH_VERSION:-}" ] || exec bash "$0" "$@"
set -u
export LC_ALL=C.UTF-8
unset PYTHONPATH PYTHONHOME PYTHONUSERBASE PYTHONNOUSERSITE PYTHONSAFEPATH VIRTUAL_ENV
for name in $(env | sed -n 's/^\(_*PIP_[A-Z_]*\)=.*/\1/p'); do unset "$name"; done
export PIP_CONFIG_FILE=/dev/null PIP_DISABLE_PIP_VERSION_CHECK=1 PIP_NO_CACHE_DIR=1

runs=${1:-20}
python=/usr/bin/python3
project=$(cd "$(dirname "$0")/.." && pwd) || exit 1

stop() {
    echo "speed.sh: $*" >&2
    exit 1
}

[[ $runs =~ ^[1-9][0-9]*$ ]] || stop "RUNS must be a whole number above 0"
[ -n "${EPOCHREALTIME:-}" ] || stop "bash 5 or newer is needed"
"$python" -m pip --version > /dev/null 2>&1 || stop "pip is missing: the package python3-pip is needed"

if [ -n "${PROGRAM:-}" ]; then
    program=$PROGRAM
else
    command -v blood > /dev/null || stop "the command blood is missing"
    program=$project/build/pip-pulse
    mkdir -p "$project/build" || stop "cannot create $project/build"
    rm -f "$program"
    (cd "$project" && blood build pip_pulse.main --release -o build/pip-pulse) >&2 \
        || stop "the build failed"
fi

work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT

# measure FILE COMMAND...: append the time of one run in microseconds to FILE.
measure() {
    local file=$1 from to
    shift
    from=${EPOCHREALTIME/[.,]/}
    "$@" > /dev/null 2>&1 < /dev/null || stop "$1 failed"
    to=${EPOCHREALTIME/[.,]/}
    echo $((to - from)) >> "$file"
}

median() {
    sort -n "$1" | awk '{ a[NR] = $1 }
        END { m = int((NR + 1) / 2); print (NR % 2) ? a[m] : (a[m] + a[m + 1]) / 2 }'
}

# A fast program with a wrong answer is worth nothing.
formats="columns freeze json"
for format in $formats; do
    "$python" -m pip list --format=$format > "$work/want" 2> /dev/null || stop "the original failed"
    [ "$(wc -c < "$work/want")" -gt 3 ] || stop "the original printed no packages"
    "$program" --format=$format > "$work/got" 2> /dev/null || stop "$program failed"
    cmp -s "$work/want" "$work/got" || stop "the outputs differ; run tests/compare.sh first"
done

# The two programs take turns, so that other work hits both alike.
for ((i = 0; i < runs; i++)); do
    for format in $formats; do
        measure "$work/old.$format" "$python" -m pip list --format=$format
        measure "$work/new.$format" "$program" --format=$format
    done
done

echo "computer: $(awk -F': ' '/^model name/ { print $2; exit }' /proc/cpuinfo)"
echo "packages: $("$program" --format=freeze 2> /dev/null | wc -l)"
echo "original: $("$python" -m pip --version | awk '{ print $1, $2 }')"
echo
echo "| format | runs | pip list, median ms | pip-pulse, median ms | ratio |"
echo "|---|---|---|---|---|"
for format in $formats; do
    awk -v f="$format" -v n="$runs" -v a="$(median "$work/old.$format")" -v b="$(median "$work/new.$format")" \
        'BEGIN { printf "| %s | %d | %.1f | %.1f | %.1f |\n", f, n, a / 1000, b / 1000, a / b }'
done
