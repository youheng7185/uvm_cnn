`timescale 1ns/1ps

`include "uvm_axi4lite_if.sv"

import uvm_pkg::*;
`include "uvm_macros.svh"

`include "conv2d_input_pkg.sv"
`include "uvm_axi4lite_txn.sv"
`include "uvm_axi4lite_sqr.sv"
`include "uvm_axi4lite_drv.sv"
`include "uvm_axi4lite_mon.sv"
`include "uvm_axi4lite_agt.sv"
`include "uvm_axi4lite_env.sv"
`include "uvm_axi4lite_seq_lib.sv"

`include "axi4lite_tests.sv"

module top;

    logic clk;
    logic rst_n;

    initial clk = 0;
    always #5 clk = ~clk;

    initial begin
        rst_n = 1'b0;
        repeat (8) @(posedge clk);
        rst_n = 1'b1;
    end

    uvm_axi4lite_if axi_if();

    assign axi_if.clk = clk;
    assign axi_if.rst = rst_n;

    wire irq_wire;

    axi_cnn #(
        .C_AXI_ADDR_WIDTH (12),
        .OPT_LOWPOWER     (0)
    ) dut (
        .S_AXI_ACLK    (clk),
        .S_AXI_ARESETN (rst_n),

        .S_AXI_AWVALID (axi_if.AWVALID),
        .S_AXI_AWREADY (axi_if.AWREADY),
        .S_AXI_AWADDR  (axi_if.AWADDR[11:0]),
        .S_AXI_AWPROT  (axi_if.AWPROT),

        .S_AXI_WVALID  (axi_if.WVALID),
        .S_AXI_WREADY  (axi_if.WREADY),
        .S_AXI_WDATA   (axi_if.WDATA),
        .S_AXI_WSTRB   (axi_if.WSTRB),

        .S_AXI_BVALID  (axi_if.BVALID),
        .S_AXI_BREADY  (axi_if.BREADY),
        .S_AXI_BRESP   (axi_if.BRESP),

        .S_AXI_ARVALID (axi_if.ARVALID),
        .S_AXI_ARREADY (axi_if.ARREADY),
        .S_AXI_ARADDR  (axi_if.ARADDR[11:0]),
        .S_AXI_ARPROT  (axi_if.ARPROT),

        .S_AXI_RVALID  (axi_if.RVALID),
        .S_AXI_RREADY  (axi_if.RREADY),
        .S_AXI_RDATA   (axi_if.RDATA),
        .S_AXI_RRESP   (axi_if.RRESP),

        .irq_o         (irq_wire)
    );

    assign axi_if.IRQ = irq_wire;

    initial begin
        uvm_config_db #(virtual uvm_axi4lite_if)::set(
            null, "uvm_test_top*", "vif", axi_if);

        run_test();
    end

    initial begin
        #90_000_000;
        `uvm_fatal("TIMEOUT", "Simulation watchdog expired at 90 ms")
    end

    export "DPI-C" task force_reset;
    task force_reset();
        rst_n = 1'b0;
        repeat(10) @(posedge clk);
        rst_n = 1'b1;
    endtask

endmodule