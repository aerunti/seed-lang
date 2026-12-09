#!/usr/bin/env bash
# Shell twin of reference.py: the independent oracle for the comparative
# corpus. Computes the result each workload must produce for a given n in
# shapes no corpus target uses, so a shared bug is unlikely. The oracle
# validates itself (--selftest) against published values.
#
# Exact integer arithmetic rules: mawk doubles are exact below 2^53, so the
# LCG (product ~2.4e18) and sum's 5e17-scale closed form run in bash int64
# arithmetic; everything awk computes stays provably below 2^53.
set -u

usage() {
    echo "usage: reference.sh --selftest | reference.sh <wordcount|sortfield|logscan> <n> <input> | reference.sh <collatz|sort|sum> <n>" >&2
    exit 2
}

expected_sum() {
    local n="$1"
    # closed form, no loop: n*(n-1)/2, exact in int64 for n <= ~4e9
    echo $(( n * (n - 1) / 2 ))
}

pi_count() {
    # count of primes below n via an odd-only Eratosthenes sieve.
    # The corpus counts with trial division (prime) and a per-element loop
    # (sieve); neither shape appears here.
    awk -v n="$1" 'BEGIN {
        if (n <= 2) { print 0; exit }
        limit = int(sqrt(n - 1))
        for (m = 3; m < n; m += 2) flags[m] = 1
        flags[2] = 1
        for (p = 3; p <= limit; p += 2) {
            if (p in flags) {
                for (m = p * p; m < n; m += 2 * p) delete flags[m]
            }
        }
        print length(flags)
    }'
}

expected_collatz() {
    # longest total stopping time below n, with a memo the corpus does not use
    awk -v n="$1" 'BEGIN {
        memo[1] = 0; best = 0
        for (i = 1; i < n; i++) {
            value = i; steps = 0
            while (!(value in memo)) {
                if (value % 2 == 0) value = value / 2
                else value = 3 * value + 1
                steps++
            }
            total = steps + memo[value]
            memo[i] = total
            if (total > best) best = total
        }
        print best
    }'
}

fib_fd() {
    # fast doubling over the bits of n: no call tree, so no resemblance
    # to the corpus fib. Exact while F(n) < 2^53 (n <= 77).
    awk -v n="$1" 'BEGIN {
        if (n < 0 || n > 77) { print "fib: n out of exact range" > "/dev/stderr"; exit 1 }
        a = 0; b = 1
        bits = ""; t = n
        do { bits = (t % 2) bits; t = int(t / 2) } while (t > 0)
        for (k = 1; k <= length(bits); k++) {
            c = a * (2 * b - a)
            d = a * a + b * b
            if (substr(bits, k, 1) == "0") { a = c; b = d }
            else { a = d; b = c + d }
        }
        print a
    }'
}

# sort observations of the LCG stream, derived without sorting: counts over
# the 251 possible values in one pass. The corpus sorts with heapsort.
sort_observations() {
    local n="$1"
    local v=1 k
    local -a c
    for k in $(seq 0 250); do c[k]=0; done
    for ((k = 0; k < n; k++)); do
        v=$(( (v * 1103515245 + 12345) % 2147483647 ))
        c[v % 251]=$(( c[v % 251] + 1 ))
    done
    local seen=0 low="" middle="" high="" distinct=0
    for ((k = 0; k < 251; k++)); do
        [[ ${c[k]} -eq 0 ]] && continue
        [[ -z "$low" ]] && low=$k
        high=$k
        (( seen <= n / 2 && n / 2 < seen + c[k] )) && middle=$k
        seen=$(( seen + c[k] ))
        distinct=$(( distinct + 1 ))
    done
    [[ -z "$low" ]] && { echo "sort needs n >= 1" >&2; return 1; }
    printf '%s\n%s\n%s\n%s\n' "$low" "$middle" "$high" "$distinct"
}

# chunk total: the LCG payload weighted by the chunk-local position, summed
# closed-form over positions — no slicing, no copying, no checksum loop.
# The corpus slices 64-byte windows and checksums each. The step
# (v * 1103515245 + 12345) % 2147483647 is limb-split for awk exactness
# (same trick as the sort selftest); every product stays below 2^53.
chunk_total() {
    awk -v n="$1" 'BEGIN {
        v = 1; M = 2147483647; total = 0
        for (k = 0; k < n; k++) {
            hi = int(v / 32768); lo = v % 32768
            v = (((hi * 1103515245 % M) * 32768 % M \
                  + lo * 1103515245 % M + 12345)) % M
            total += (v % 256) * (((k % 64) % 7) + 1)
        }
        printf "%.0f\n", total
    }'
}

# sweep total: one LCG stream read in rounds of 8, weighted by position —
# derived without building, copying or destroying any list.
sweep_total() {
    awk -v n="$1" 'BEGIN {
        v = 1; M = 2147483647; total = 0
        for (k = 0; k < n * 8; k++) {
            hi = int(v / 32768); lo = v % 32768
            v = (((hi * 1103515245 % M) * 32768 % M \
                  + lo * 1103515245 % M + 12345)) % M
            total += (v % 1000) * ((k % 8) + 1)
        }
        printf "%.0f\n", total
    }'
}

# resscope total: the first and last filled byte of each 16-byte window —
# derived without opening a single file.
resscope_total() {
    awk -v n="$1" 'BEGIN {
        v = 1; M = 2147483647; total = 0
        for (k = 0; k < n * 16; k++) {
            hi = int(v / 32768); lo = v % 32768
            v = (((hi * 1103515245 % M) * 32768 % M \
                  + lo * 1103515245 % M + 12345)) % M
            m = k % 16
            if (m == 0 || m == 15) total += v % 251
        }
        printf "%.0f\n", total
    }'
}

expected_wordcount() { # file
    awk '{ lines++; bytes += length($0) + 1; words += NF }
         END { printf "%d %d %d\n", lines, words, bytes }' "$1"
}

expected_sortfield() { # file: key<TAB>payload, sorted numerically by key
    awk -F '\t' '{ print $1 }' "$1" |
    sort -n |
    awk '{ a[NR] = $1 }
         END {
             n = NR
             if (n == 0) { print "0 0 0 0 0"; exit }
             sum = 0
             for (i = 1; i <= n; i += 100) sum += a[i]
             print n, a[1], a[n], a[int(n / 2) + 1], sum
         }'
}

expected_logscan() { # file
    awk '/ERROR/ { errors++ } /WARN/ { warns++ }
         END { printf "%d %d %d\n", NR, errors + 0, warns + 0 }' "$1"
}

expected() {
    case "$1" in
        wordcount) expected_wordcount "$3" ;;
        sortfield) expected_sortfield "$3" ;;
        logscan) expected_logscan "$3" ;;
        sum) expected_sum "$2" ;;
        prime|sieve) pi_count "$2" ;;
        collatz) expected_collatz "$2" ;;
        fib) fib_fd "$2" ;;
        sort) sort_observations "$2" ;;
        chunk) chunk_total "$2" ;;
        sweep) sweep_total "$2" ;;
        resscope) resscope_total "$2" ;;
        *) usage ;;
    esac
}

selftest() {
    local failures=0
    check() { # label want got
        if [ "$2" = "$3" ]; then
            echo "reference ok: $1"
        else
            echo "reference FAIL: $1: computed $3"
            failures=$(( failures + 1 ))
        fi
    }
    local tmp
    tmp=$(mktemp)
    printf 'alpha beta\n' > "$tmp"
    check "wordcount small" "1 2 11" "$(expected_wordcount "$tmp")"
    printf '5\ta\n3\tb\n4\tc\n' > "$tmp"
    check "sortfield small" "3 3 5 4 3" "$(expected_sortfield "$tmp")"
    printf 'a INFO\nb ERROR\nc WARN\n' > "$tmp"
    check "logscan small" "3 1 1" "$(expected_logscan "$tmp")"
    check "primes below 2" 0 "$(pi_count 2)"
    check "primes below 3" 1 "$(pi_count 3)"
    rm -f "$tmp"

    check "longest Collatz chain below 10^6 = 524" 524 "$(expected_collatz 1000000)"
    check "sum over [0, 10^9) = 499999999500000000" 499999999500000000 "$(expected_sum 1000000000)"

    # sort observations against a real sort at sizes small enough to sort here
    local n
    for n in 1 2 7 100 1000; do
        local direct obs
        direct=$(LCG_N="$n" awk 'BEGIN {
            v = 1
            for (k = 0; k < ENVIRON["LCG_N"]; k++) {
                # (v * 1103515245 + 12345) % 2147483647, limb-split for exactness:
                hi = int(v / 32768); lo = v % 32768
                M = 2147483647
                v = (((hi * 1103515245 % M) * 32768 % M \
                      + lo * 1103515245 % M + 12345)) % M
                print v % 251
            }
        }' | sort -n | awk -v n="$n" '
            { a[NR - 1] = $1 }
            END {
                runs = 1
                for (i = 1; i < n; i++) if (a[i] != a[i-1]) runs++
                print a[0]; print a[int(n/2)]; print a[n-1]; print runs
            }')
        obs=$(sort_observations "$n" | paste -sd' ' -)
        local want
        want=$(printf '%s\n' "$direct" | paste -sd' ' -)
        if [ "$obs" != "$want" ]; then
            echo "reference FAIL: sort n=$n: [$obs] != [$want]"
            failures=$(( failures + 1 ))
        fi
    done
    if [ "$failures" -ne 0 ]; then
        echo "reference: FAIL ($failures)" >&2
        return 1
    fi
    echo "reference: ok"
    return 0
}

if [ "${1:-}" = "--selftest" ]; then
    selftest
    exit $?
fi
[ $# -ge 2 ] && [ $# -le 3 ] || usage
expected "$1" "$2" "${3:-}"
