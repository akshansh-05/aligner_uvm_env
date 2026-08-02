#!/usr/bin/env bash
# ==============================================================================
# Script:      run_sim.sh (Bash Simulation Runner for Linux/macOS)
# Description: Compiles and runs CFS Data Aligner UVM tests
# ==============================================================================

set -e

TOOL="questa"
TEST="cfs_algn_test_random"
VERBOSITY="UVM_MEDIUM"
SEED="random"
CLEAN=0

print_help() {
    echo "======================================================================="
    echo " CFS Data Aligner UVM Simulation Runner"
    echo "======================================================================="
    echo " Usage: ./run_sim.sh [-t <tool>] [-s <testname>] [-v <verbosity>] [-r <seed>] [-c] [-h]"
    echo "   -t : Simulator tool (questa | vcs | xcelium | vivado) [Default: questa]"
    echo "   -s : Test name [Default: cfs_algn_test_random]"
    echo "   -v : UVM Verbosity (UVM_NONE|LOW|MEDIUM|HIGH|DEBUG) [Default: UVM_MEDIUM]"
    echo "   -r : Random seed [Default: random]"
    echo "   -c : Clean simulation directory"
    echo "   -h : Display this help"
    echo "======================================================================="
}

while getopts "t:s:v:r:ch" opt; do
    case ${opt} in
        t ) TOOL=$OPTARG ;;
        s ) TEST=$OPTARG ;;
        v ) VERBOSITY=$OPTARG ;;
        r ) SEED=$OPTARG ;;
        c ) CLEAN=1 ;;
        h ) print_help; exit 0 ;;
        * ) print_help; exit 1 ;;
    esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

if [ $CLEAN -eq 1 ]; then
    echo "Cleaning simulation artifacts..."
    make clean
    exit 0
fi

echo "======================================================================="
echo " Starting CFS Data Aligner Verification"
echo " Tool: $TOOL | Test: $TEST | Verbosity: $VERBOSITY | Seed: $SEED"
echo "======================================================================="

make all TOOL="$TOOL" TEST="$TEST" VERBOSITY="$VERBOSITY" SEED="$SEED"
