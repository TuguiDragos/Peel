#!/bin/zsh
# Runs PeelCore's tests as the Checks workflow runs them, and says in plain words what went wrong when they fail or
# hang. The workflow runs them as two parts side by side: the suites that make disk images, and the rest.
#
#   zsh Scripts/test_package.sh            every test
#   zsh Scripts/test_package.sh disks      the suites that make disk images
#   zsh Scripts/test_package.sh rest       every other suite

set -euo pipefail
cd ${0:A:h}/..

part=${1:-}
package=Packages/PeelCore
log=${RUNNER_TEMP:-$(mktemp -d)}/package-tests.log

# The suites that make disk images are found in the tests, so one written later is never left out.
suites=(${(f)"$(grep -lE 'ScratchVolume\(|AttachedImage\(|DiskImageTool\.' $package/Tests/PeelCoreTests/*.swift \
    | xargs sed -nE 's/^(@Suite[^)]*\) *)?(struct|final class|extension|actor|enum) +([A-Za-z0-9_]+).*/\3/p' \
    | sort -u || true)"})
(( ${#suites} > 0 )) || { echo "::error::No suite that makes disk images was found."; exit 1 }
making_disks="^PeelCoreTests\\.(${(j:|:)suites})/"
case $part in
    disks) chosen=(--filter $making_disks) ;;
    # The rest is told it makes no disks, so a suite the search above missed fails there and says so.
    rest) chosen=(--skip $making_disks); export PEEL_TESTS_WITHOUT_DISKS=1 ;;
    "") chosen=() ;;
    *) echo "usage: zsh Scripts/test_package.sh [disks | rest]"; exit 64 ;;
esac

# Tests still running after this many minutes have hung. A part that takes half of it says so, in time to raise it.
patience=30

# The tests write to a file, since a test that writes a line waits for whoever reads it.
began=$SECONDS
swift test --package-path $package -Xswiftc -warnings-as-errors $chosen > $log 2>&1 &
tests=$!

# What a run that failed or was stopped says first: the tests that failed, each with its line and what it recorded.
# On GitHub's runner a service of the Simulator has taken the tests' disks away (actions/runner-images#14946), so
# a part that makes disks also shows whether it ran and what it logged meanwhile.
report() {
    python3 Scripts/test_report.py $log --package || true
    [[ $part != rest ]] || return 0
    echo "The Simulator's disk service while the tests ran:"
    pgrep -lx simdiskimaged || echo "  it is not running"
    /usr/bin/log show --last $(( (SECONDS - began) / 60 + 1 ))m --style compact \
        --predicate 'process == "simdiskimaged"' 2> /dev/null | tail -n 30 || true
}
whole_log() {
    echo "::group::Everything the tests wrote"
    cat $log
    echo "::endgroup::"
}

# `swift test` keeps the last lines the tests wrote until it ends, and the report needs them to name the tests that
# never ended. So when the tests hang, what it started is stopped, not `swift test` itself, which then writes them
# and ends.
while kill -0 $tests 2> /dev/null && (( SECONDS - began < patience * 60 )); do sleep 5; done
if kill -0 $tests 2> /dev/null; then
    descendants() { for child in $(pgrep -P $1); do echo $child; descendants $child; done }
    started=($(descendants $tests))
    running=($tests $started)
    programs=$(ps -o pid,ppid,etime,command -p ${(j:,:)running} || true)
    helper=$(pgrep -P $tests -f swiftpm-testing-helper | head -1 || true)
    if [[ -n $helper ]]; then
        sample $helper 5 -file $log.sample > /dev/null 2>&1 \
            || sudo -n sample $helper 5 -file $log.sample > /dev/null 2>&1 || true
    fi
    # `peel`'s removals ignore SIGTERM while they run, in its tests too, so the tests are stopped with SIGKILL.
    kill -KILL $started 2> /dev/null || true
    for _ in {1..30}; do kill -0 $tests 2> /dev/null || break; sleep 1; done
    kill -KILL $tests 2> /dev/null || true
    echo "::error::The tests were still running after $patience minutes."
    report
    echo "The tests and every program they started:"
    print -r -- $programs
    whole_log
    if [[ -s $log.sample ]]; then
        echo "::group::Where each thread of the tests stood"
        cat $log.sample
        echo "::endgroup::"
    fi
    exit 1
fi

if ! wait $tests; then
    report
    whole_log
    exit 1
fi
# Some warnings stay warnings whatever the compiler is told, so the log is read for them, colored or not.
if grep -E '\.swift:[0-9]+:[0-9]+: (.\[[0-9;]*m)?warning: ' $log; then
    echo "::error::The compiler warned while it built the tests."
    exit 1
fi
grep -E "Test run with" $log
grep -E " skipped" $log || true
if (( (SECONDS - began) * 2 > patience * 60 )); then
    echo "::warning::The tests took $(( (SECONDS - began) / 60 )) minutes, over half the $patience they are given."
fi

# A suite that stops running would pass as quietly as a whole run. So the package must hold at least as many tests
# as .github/test-floor.txt names, and every test of the part must have run.
listed=(${(f)"$(swift test list --skip-build --package-path $package | grep '^PeelCoreTests\.')"})
with_disks=$(print -l $listed | grep -cE $making_disks || true)
case $part in
    disks) expected=$with_disks ;;
    rest) expected=$(( ${#listed} - with_disks )) ;;
    "") expected=${#listed} ;;
esac
ran=$(grep -oE "Test run with [0-9]+ tests" $log | tail -1 | grep -oE "[0-9]+" || true)
least=$(awk '$1 == "PeelCore" { print $2 }' .github/test-floor.txt)
if (( ${#listed} < least )); then
    echo "::error::The package holds ${#listed} tests, fewer than the $least .github/test-floor.txt names."
    exit 1
fi
if (( ${ran:-0} != expected )); then
    echo "::error::${ran:-0} tests ran, and this part holds $expected."
    exit 1
fi
echo "Every test of this part ran: $ran of the ${#listed} the package holds."
