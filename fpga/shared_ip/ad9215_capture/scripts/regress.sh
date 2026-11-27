#!/bin/sh
# regress.sh: regression of the ad9215_capture testbench (called by `make regress`).
#   1. BFM self-test (make sim TB=tb_ad9215_bfm)
#   2. every test of verif/tests/ at DEPTH=12, fresh random seed each
#   3. the tests in $2 again at DEPTH=15 (the real core size)
# Tests run in parallel (JOBS, default 4) on the shared xsim snapshots; one log per
# run in build/logs/. Prints a summary table; exit status 1 on any FAIL.
# Usage: sh scripts/regress.sh "<tests>" "<depth-15 tests>"
TESTS="$1"
D15="$2"
JOBS="${JOBS:-4}"
MAKE="${MAKE:-make}"
mkdir -p build/logs
RES=build/logs/regress_results.txt
: > "$RES"

newseed() { echo $(( ( $(od -An -N4 -tu4 /dev/urandom) ) % 2147483647 )); }

echo "regress: compile + elaborate"
$MAKE --no-print-directory compile build/.elab_tb_top_d12.stamp build/.elab_tb_top_d15.stamp > build/logs/regress_build.log 2>&1 \
    || { cat build/logs/regress_build.log; echo "regress: build FAILED"; exit 1; }

# job list: "<test> <depth> <seed>"
JOBLIST=build/logs/regress_jobs.txt
: > "$JOBLIST"
for t in $TESTS; do echo "$t 12 $(newseed)" >> "$JOBLIST"; done
for t in $D15;   do echo "$t 15 $(newseed)" >> "$JOBLIST"; done

run_one() {
    t=$1; d=$2; s=$3
    t0=$(date +%s)
    $MAKE --no-print-directory test NOBUILD=1 TEST=$t DEPTH=$d SEED=$s > /dev/null 2>&1
    rc=$?
    t1=$(date +%s)
    log=build/logs/${t}_d${d}_s${s}.log
    simt=$(sed -n 's/^\(PASS\|FAIL\) .*sim_time_us=\([0-9.]*\).*/\2/p' "$log" 2>/dev/null | tail -1)
    [ -z "$simt" ] && simt="-"
    if [ $rc -eq 0 ]; then r=PASS; else r=FAIL; fi
    printf "%-26s %5s %11s  %-4s %12s %7s\n" "$t" "$d" "$s" "$r" "$simt" "$((t1 - t0))" >> "$RES"
}

echo "regress: BFM self-test"
t0=$(date +%s)
if $MAKE --no-print-directory sim TB=tb_ad9215_bfm > build/logs/tb_ad9215_bfm.log 2>&1; then r=PASS; else r=FAIL; fi
t1=$(date +%s)
printf "%-26s %5s %11s  %-4s %12s %7s\n" "tb_ad9215_bfm" "-" "-" "$r" "-" "$((t1 - t0))" >> "$RES"

echo "regress: $(wc -l < "$JOBLIST") test runs, $JOBS in parallel"
running=0
while read -r t d s; do
    run_one "$t" "$d" "$s" &
    running=$((running + 1))
    if [ $running -ge $JOBS ]; then wait -n 2>/dev/null || wait; running=$((running - 1)); fi
done < "$JOBLIST"
wait

echo
printf "%-26s %5s %11s  %-4s %12s %7s\n" "test" "depth" "seed" "res" "sim_time_us" "wall_s"
printf "%-26s %5s %11s  %-4s %12s %7s\n" "----" "-----" "----" "---" "-----------" "------"
sort "$RES"
npass=$(grep -c " PASS " "$RES")
nfail=$(grep -c " FAIL " "$RES")
echo
echo "regress: $npass PASS, $nfail FAIL (logs: build/logs/<test>_d<depth>_s<seed>.log)"
[ "$nfail" -eq 0 ]
