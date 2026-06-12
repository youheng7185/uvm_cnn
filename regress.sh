#!/bin/bash
CNN_DIR="2026_rv1480_axi_cnn_core"
TESTS=("test_cnn_no" "test_cnn_yes" "test_cnn_silence" "test_cnn_noise")
PASS=0
FAIL=0

echo "========================================"
echo " FULL REGRESSION — axi_cnn UVM TB"
echo "========================================"

echo ""
echo "[1/2] Compiling..."
dsim -top work.top      \
     -genimage ./image  \
     -uvm 1.2           \
     -timescale 1ns/1ps \
     +incdir+.          \
     +incdir+${CNN_DIR} \
     ${CNN_DIR}/axi_cnn.sv                          \
     ${CNN_DIR}/cnn_controller.sv                   \
     ${CNN_DIR}/conv.sv                             \
     ${CNN_DIR}/fc.sv                               \
     ${CNN_DIR}/mac.sv                              \
     ${CNN_DIR}/softmax.sv                          \
     ${CNN_DIR}/exp.sv                              \
     ${CNN_DIR}/exp_last.sv                         \
     ${CNN_DIR}/prepare_data.sv                     \
     ${CNN_DIR}/first_weights_seperate_filter.sv    \
     ${CNN_DIR}/final_weights_seperate_class.sv     \
     ${CNN_DIR}/sram_1kbyte_sim_model.v             \
     top.sv

if [ $? -ne 0 ]; then
    echo ""
    echo "ERROR: Compilation failed. Aborting."
    exit 1
fi

echo ""
echo "[2/2] Running tests..."
for TEST in "${TESTS[@]}"; do
    echo ""
    echo "  --- $TEST ---"
    dsim -image ./image        \
         -uvm 1.2              \
         +UVM_NO_RELNOTES      \
         +UVM_TESTNAME=$TEST   \
         +UVM_VERBOSITY=UVM_LOW \
         -l sim_${TEST}.log 2>&1

    if [ $? -eq 0 ]; then
        echo "  PASS: $TEST"
        ((PASS++))
    else
        echo "  FAIL: $TEST"
        ((FAIL++))
    fi
done

echo ""
echo "========================================"
echo " RESULTS: $PASS passed, $FAIL failed"
echo "========================================"