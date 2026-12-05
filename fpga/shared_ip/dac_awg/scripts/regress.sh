#!/bin/sh
# regress.sh: regression of the dac_awg testbench (called by `make regress`).
#   1. standalone SPI master TB (make sim TB=tb_spi_master), fresh seed
#   2. every test of verif/tests/ with a fresh random seed (REPEAT times, default 1)
# Tests run in parallel (JOBS, default 4) on private copies of the xsim snapshot; one log
# per run in build/logs/. Prints a summary table; exit status 1 on any FAIL.
# Usage: sh scripts/regress.sh "<tests>"
TESTS="$1"
JOBS="${JOBS:-4}"
REPEAT="${REPEAT:-1}"
MAKE="${MAKE:-make}"
mkdir -p build/logs
RES=build/logs/regress_results.txt
: > "$RES"

newseed() { echo $(( ( $(od -An -N4 -tu4 /dev/urandom) ) % 2147483647 )); }

echo "regress: compile + elaborate"
$MAKE --no-print-directory compile build/.elab_tb_top.stamp > build/logs/regress_build.log 2>&1 \
    || { cat build/logs/regress_build.log; echo "regress: build FAILED"; exit 1; }

JOBLIST=build/logs/regress_jobs.txt
: > "$JOBLIST"
i=0
while [ $i -lt "$REPEAT" ]; do
    for t in $TESTS; do echo "$t $(newseed)" >> "$JOBLIST"; done
    i=$((i + 1))
done

run_one() {
    t=$1; s=$2
    t0=$(date +%s)
    $MAKE --no-print-directory test NOBUILD=1 TEST=$t SEED=$s > /dev/null 2>&1
    rc=$?
    t1=$(date +%s)
    log=build/logs/${t}_s${s}.log
    simt=$(sed -n 's/^\(PASS\|FAIL\) .*sim_time_us=\([0-9.]*\).*/\2/p' "$log" 2>/dev/null | tail -1)
    [ -z "$simt" ] && simt="-"
    if [ $rc -eq 0 ]; then r=PASS; else r=FAIL; fi
    printf "%-22s %11s  %-4s %12s %7s\n" "$t" "$s" "$r" "$simt" "$((t1 - t0))" >> "$RES"
}

echo "regress: SPI master TB"
s=$(newseed)
t0=$(date +%s)
if $MAKE --no-print-directory sim TB=tb_spi_master SEED=$s > build/logs/tb_spi_master_regress.log 2>&1; then r=PASS; else r=FAIL; fi
t1=$(date +%s)
printf "%-22s %11s  %-4s %12s %7s\n" "tb_spi_master" "$s" "$r" "-" "$((t1 - t0))" >> "$RES"

echo "regress: $(wc -l < "$JOBLIST") test runs, $JOBS in parallel"
running=0
while read -r t s; do
    run_one "$t" "$s" &
    running=$((running + 1))
    if [ $running -ge $JOBS ]; then wait -n 2>/dev/null || wait; running=$((running - 1)); fi
done < "$JOBLIST"
wait

echo
printf "%-22s %11s  %-4s %12s %7s\n" "test" "seed" "res" "sim_time_us" "wall_s"
printf "%-22s %11s  %-4s %12s %7s\n" "----" "----" "---" "-----------" "------"
sort "$RES"
npass=$(grep -c " PASS " "$RES")
nfail=$(grep -c " FAIL " "$RES")
echo
echo "regress: $npass PASS, $nfail FAIL (logs: build/logs/<test>_s<seed>.log)"
[ "$nfail" -eq 0 ]
