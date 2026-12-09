#!/usr/bin/env bash
# Deterministic text inputs for the consumer comparative workloads.
# usage: input.sh <wordcount|sortfield|logscan> <target-bytes>
set -eu
export LC_ALL=C
wl="${1:?usage: input.sh <wordcount|sortfield|logscan> <bytes>}"
target="${2:?usage: input.sh <wordcount|sortfield|logscan> <bytes>}"
[[ "$target" =~ ^[0-9]+$ ]] || { echo "input: invalid target: $target" >&2; exit 2; }

awk -v wl="$wl" -v target="$target" '
function rnd() { state = (state * 48271) % 2147483647; return state }
BEGIN {
    state = 1
    bytes = 0
    if (wl == "wordcount") {
        nw = split("alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau upsilon phi chi psi omega", w, " ")
        while (bytes < target) {
            k = 6 + rnd() % 8
            line = ""
            for (i = 0; i < k; i++) {
                if (i) line = line " "
                line = line w[1 + rnd() % nw]
            }
            print line
            bytes += length(line) + 1
        }
    } else if (wl == "sortfield") {
        nw = split("red green blue amber cyan magenta yellow black white silver", w, " ")
        while (bytes < target) {
            key = rnd() % 1000000
            line = key "\t" w[1 + rnd() % nw]
            print line
            bytes += length(line) + 1
        }
    } else if (wl == "logscan") {
        nw = split("started finished retrying connected disconnected parsed wrote read", w, " ")
        lv[0] = "INFO"; lv[1] = "WARN"; lv[2] = "ERROR"; lv[3] = "INFO"; lv[4] = "ERROR"
        while (bytes < target) {
            k = rnd()
            line = "2026-11-20T12:00:00Z " lv[k % 5] " " w[1 + rnd() % nw] " id=" (k % 100000)
            print line
            bytes += length(line) + 1
        }
    } else {
        print "input: unknown workload: " wl > "/dev/stderr"
        exit 2
    }
}'
