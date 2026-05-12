////////////////////////////////////////////////////////////////////////////////
// top.sv — Testbench top for axi_data_mem (8 KB AXI4-Lite memory)
//
// Glue logic only. Instantiates the DUT and the UVM interface, drives
// clock/reset, and kicks off the UVM test selected by +UVM_TESTNAME.
////////////////////////////////////////////////////////////////////////////////

`timescale 1ns/1ps

// Pull in the UVM AXI4-Lite VIP package (interface + all UVM classes)
`include "uvm_axi4lite_if.sv"

import uvm_pkg::*;
`include "uvm_macros.svh"

`include "uvm_axi4lite_txn.sv"
`include "uvm_axi4lite_sqr.sv"
`include "uvm_axi4lite_drv.sv"
`include "uvm_axi4lite_mon.sv"
`include "uvm_axi4lite_agt.sv"
`include "uvm_axi4lite_env.sv"
`include "uvm_axi4lite_seq_lib.sv"

// Tests (defined in axi4lite_tests.sv, included here)
`include "axi4lite_tests.sv"

module top;

    // -------------------------------------------------------------------------
    // Clock & reset generation
    // -------------------------------------------------------------------------
    logic clk;
    logic rst_n;   // active-low reset fed to DUT (S_AXI_ARESETN)

    initial clk = 0;
    always #5 clk = ~clk;   // 100 MHz

    initial begin
        rst_n = 1'b0;
        repeat (8) @(posedge clk);   // hold reset for 8 cycles
        rst_n = 1'b1;
    end

    // -------------------------------------------------------------------------
    // Interface instance
    // -------------------------------------------------------------------------
    uvm_axi4lite_if axi_if();

    // Wire the interface clock/reset to the generated signals.
    // The driver uses vif.rst (active-HIGH), so invert here.
    assign axi_if.clk = clk;
    assign axi_if.rst = rst_n;   // rst=1 → out of reset (active-high convention in driver)

    // Tie off unused sideband inputs (GPIN is driven by driver reset_signals)
    // GPOUT / INT are outputs from the DUT that this memory doesn't have —
    // leave them undriven (Z); the monitor never checks them.

    // -------------------------------------------------------------------------
    // DUT — axi_data_mem (C_AXI_ADDR_WIDTH=13 → 8 KB = 2048 × 32-bit words)
    // -------------------------------------------------------------------------
    axi_data_mem #(
        .C_AXI_ADDR_WIDTH (13),
        .OPT_LOWPOWER     (0)
    ) dut (
        .S_AXI_ACLK    (clk),
        .S_AXI_ARESETN (rst_n),

        // Write address channel
        .S_AXI_AWVALID (axi_if.AWVALID),
        .S_AXI_AWREADY (axi_if.AWREADY),
        .S_AXI_AWADDR  (axi_if.AWADDR[12:0]),
        .S_AXI_AWPROT  (axi_if.AWPROT),

        // Write data channel
        .S_AXI_WVALID  (axi_if.WVALID),
        .S_AXI_WREADY  (axi_if.WREADY),
        .S_AXI_WDATA   (axi_if.WDATA),
        .S_AXI_WSTRB   (axi_if.WSTRB),

        // Write response channel
        .S_AXI_BVALID  (axi_if.BVALID),
        .S_AXI_BREADY  (axi_if.BREADY),
        .S_AXI_BRESP   (axi_if.BRESP),

        // Read address channel
        .S_AXI_ARVALID (axi_if.ARVALID),
        .S_AXI_ARREADY (axi_if.ARREADY),
        .S_AXI_ARADDR  (axi_if.ARADDR[12:0]),
        .S_AXI_ARPROT  (axi_if.ARPROT),

        // Read data channel
        .S_AXI_RVALID  (axi_if.RVALID),
        .S_AXI_RREADY  (axi_if.RREADY),
        .S_AXI_RDATA   (axi_if.RDATA),
        .S_AXI_RRESP   (axi_if.RRESP)
    );

    // -------------------------------------------------------------------------
    // UVM startup
    // -------------------------------------------------------------------------
    initial begin
        // Publish the virtual interface to the config DB so every UVM
        // component that calls uvm_config_db::get(..., "vif", vif) finds it.
        uvm_config_db #(virtual uvm_axi4lite_if)::set(
            null, "uvm_test_top.*", "vif", axi_if);

        run_test();   // +UVM_TESTNAME selects the test
    end

    // -------------------------------------------------------------------------
    // Timeout watchdog — prevents hang on simulation errors
    // -------------------------------------------------------------------------
    initial begin
        #1_000_000;
        `uvm_fatal("TIMEOUT", "Simulation watchdog expired at 1 ms")
    end

endmodule