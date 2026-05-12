#!/bin/bash
# =============================================================================
# regress.sh — Compile once, run all three tests, report pass/fail
# =============================================================================
set -e

TESTS=("test_random" "test_corner" "test_regression")
PASS=0
FAIL=0

echo "========================================"
echo " FULL REGRESSION — axi_data_mem UVM TB"
echo "========================================"

# ─── [1/2] Compile ───────────────────────────────────────────────────────────
# Source files expected alongside this script (copy UVM VIP files here first):
#
#   axi_data_mem.v          — DUT (the easyaxil-based 8 KB memory)
#   uvm_axi4lite_if.sv      — AXI4-Lite interface
#   uvm_axi4lite_txn.sv     — Transaction
#   uvm_axi4lite_sqr.sv     — Sequencer
#   uvm_axi4lite_drv.sv     — Driver
#   uvm_axi4lite_mon.sv     — Monitor
#   uvm_axi4lite_agt.sv     — Agent
#   uvm_axi4lite_env.sv     — Environment
#   uvm_axi4lite_seq_lib.sv — Sequence library
#   axi4lite_tests.sv       — Test classes  (generated)
#   top.sv                  — Testbench top (generated)

echo ""
echo "[1/2] Analyzing and elaborating..."

dsim -top work.top      \
     -genimage image    \
     -uvm 1.2           \
     -timescale 1ns/1ps \
     axi_data_mem.sv     \
     top.sv

# ─── [2/2] Simulate each test ────────────────────────────────────────────────
echo ""
echo "[2/2] Running tests..."

for TEST in "${TESTS[@]}"; do
    echo ""
    echo "  --- $TEST ---"

    if dsim -image image          \
            -uvm 1.2              \
            +UVM_NO_RELNOTES      \
            +UVM_TESTNAME=$TEST   \
            +UVM_VERBOSITY=UVM_LOW \
            -l sim_${TEST}.log 2>&1 ; then

        # A UVM_FATAL or UVM_ERROR still exits 0 in some tool versions,
        # so also grep the log for error signatures.
        if grep -qiE "UVM_ERROR|UVM_FATAL|\*\* FAILED" sim_${TEST}.log 2>/dev/null; then
            echo "  [FAIL] $TEST — UVM errors found (see sim_${TEST}.log)"
            FAIL=$((FAIL + 1))
        else
            echo "  [PASS] $TEST"
            PASS=$((PASS + 1))
        fi
    else
        echo "  [FAIL] $TEST — simulator returned non-zero exit"
        FAIL=$((FAIL + 1))
    fi
done

# ─── Summary ─────────────────────────────────────────────────────────────────
echo ""
echo "========================================"
echo " RESULTS:  PASS=$PASS  FAIL=$FAIL"
echo "========================================"

[ $FAIL -eq 0 ] && exit 0 || exit 1