#!/bin/bash
# regress.sh — Compile once, run all tests, report pass/fail

TESTS=("test_random" "test_corner" "test_regression")
PASS=0
FAIL=0

echo "========================================"
echo " FULL REGRESSION — axi_data_mem UVM TB"
echo "========================================"

echo ""
echo "[1/2] Compiling..."
dsim -top work.top   \
     -genimage image \
     -uvm 1.2        \
     -timescale 1ns/1ps \
     axi_data_mem.sv \
     top.sv

echo ""
echo "[2/2] Running tests..."
for TEST in "${TESTS[@]}"; do
    echo ""
    echo "  --- $TEST ---"
    dsim -image image          \
         -uvm 1.2              \
         +UVM_NO_RELNOTES      \
         +UVM_TESTNAME=$TEST   \
         +UVM_VERBOSITY=UVM_LOW \
         -l sim_${TEST}.log 2>&1
done
