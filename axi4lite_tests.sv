////////////////////////////////////////////////////////////////////////////////
// axi4lite_tests.sv — UVM test classes for axi_data_mem
//
// Three tests, each selectable via +UVM_TESTNAME=<name>:
//
//   test_random     — random read/write transactions (uses uvm_axi4lite_random_seq)
//   test_corner     — directed corner-case addresses: 0x0000, 0x1FFC (last word)
//   test_regression — write-then-read-back every address in a small walking
//                     pattern and self-check the returned data
////////////////////////////////////////////////////////////////////////////////

// ---------------------------------------------------------------------------
// Base test — builds env and sets the virtual interface in the config DB
// (the top module already sets "uvm_test_top.*"; the base test just provides
// a convenient place for shared logic)
// ---------------------------------------------------------------------------
class base_test extends uvm_test;
    `uvm_component_utils(base_test)

    uvm_axi4lite_env env;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = uvm_axi4lite_env::type_id::create("env", this);
        // The virtual interface is already in the DB under "uvm_test_top.*"
        // so env and its children will find it automatically.
    endfunction

    // Raise/drop objection in each leaf test so the base keeps it simple.
endclass

// ---------------------------------------------------------------------------
// test_random — fires uvm_axi4lite_random_seq (5–20 random read/write txns)
// ---------------------------------------------------------------------------
class test_random extends base_test;
    `uvm_component_utils(test_random)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_phase(uvm_phase phase);
        uvm_axi4lite_random_seq seq;
        phase.raise_objection(this);
        seq = uvm_axi4lite_random_seq::type_id::create("seq");
        `uvm_info("TEST", "Starting test_random", UVM_LOW)
        seq.start(env.agt.sqr);
        #200;
        `uvm_info("TEST", "test_random DONE", UVM_LOW)
        phase.drop_objection(this);
    endtask
endclass

// ---------------------------------------------------------------------------
// test_corner — directed sequence hitting the first and last valid addresses
//               of the 8 KB memory (word addresses 0x000 and 0x7FF)
// ---------------------------------------------------------------------------
class corner_seq extends uvm_axi4lite_base_seq;
    `uvm_object_utils(corner_seq)

    function new(string name = "corner_seq");
        super.new(name);
    endfunction

    task body();
        uvm_axi4lite_txn item;
        // List of {addr[12:0], data} pairs to write then read back
        // Addresses are byte addresses; LSB[1:0] unused (word aligned)
        bit [15:0] corner_addrs[4] = '{
            16'h0000,          // word 0  — first word
            16'h0004,          // word 1  — second word
            16'h1FF8,          // word 2046 — second-to-last
            16'h1FFC           // word 2047 — last word (addr = 13'h1FFC)
        };
        bit [31:0] wr_data[4]  = '{32'hDEAD_BEEF,
                                    32'hCAFE_BABE,
                                    32'hA5A5_A5A5,
                                    32'h1234_5678};

        `uvm_info("SEQ", "corner_seq: writing corner addresses", UVM_LOW)

        // Write phase
        foreach (corner_addrs[i]) begin
            `uvm_create(item)
            item.trans  = WRITE;
            item.addr   = corner_addrs[i];
            item.data   = wr_data[i];
            item.cycles = 1;
            `uvm_send(item)
        end

        // Read-back phase
        `uvm_info("SEQ", "corner_seq: reading back corner addresses", UVM_LOW)
        foreach (corner_addrs[i]) begin
            `uvm_create(item)
            item.trans  = READ;
            item.addr   = corner_addrs[i];
            item.cycles = 1;
            `uvm_send(item)
        end
    endtask
endclass

class test_corner extends base_test;
    `uvm_component_utils(test_corner)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_phase(uvm_phase phase);
        corner_seq seq;
        phase.raise_objection(this);
        seq = corner_seq::type_id::create("seq");
        `uvm_info("TEST", "Starting test_corner", UVM_LOW)
        seq.start(env.agt.sqr);
        #200;
        `uvm_info("TEST", "test_corner DONE", UVM_LOW)
        phase.drop_objection(this);
    endtask
endclass

// ---------------------------------------------------------------------------
// test_regression — walking-ones data pattern:
//   Write 32 words with data = 32'h1 << word_index,
//   then read each one back and compare in the scoreboard below.
//
// Scoreboard: subscribes to the monitor's analysis port and checks that
// every READ transaction returns the last value written to that address.
// ---------------------------------------------------------------------------

// Lightweight scoreboard (self-contained inside this file)
class mem_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(mem_scoreboard)

    uvm_analysis_imp #(uvm_axi4lite_txn, mem_scoreboard) analysis_export;

    // Shadow memory: byte-address → expected data
    bit [31:0] shadow [bit [15:0]];

    int pass_count;
    int fail_count;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        analysis_export = new("analysis_export", this);
        pass_count = 0;
        fail_count = 0;
    endfunction

    function void write(uvm_axi4lite_txn txn);
        bit [15:0] word_addr;
        // Mask to 13-bit byte address, word-align
        word_addr = txn.addr & 16'h1FFC;

        if (txn.trans == WRITE) begin
            shadow[word_addr] = txn.data;
            `uvm_info("SCB", $sformatf("WR addr=%0h data=%0h (stored)",
                                        word_addr, txn.data), UVM_HIGH)
        end else begin  // READ
            if (shadow.exists(word_addr)) begin
                if (txn.data === shadow[word_addr]) begin
                    pass_count++;
                    `uvm_info("SCB", $sformatf(
                        "PASS RD addr=%0h exp=%0h got=%0h",
                        word_addr, shadow[word_addr], txn.data), UVM_LOW)
                end else begin
                    fail_count++;
                    `uvm_error("SCB", $sformatf(
                        "FAIL RD addr=%0h exp=%0h got=%0h",
                        word_addr, shadow[word_addr], txn.data))
                end
            end else begin
                // Read before write — memory resets to 0
                if (txn.data === 32'h0) begin
                    pass_count++;
                    `uvm_info("SCB", $sformatf(
                        "PASS RD (uninit) addr=%0h got=0", word_addr), UVM_LOW)
                end else begin
                    fail_count++;
                    `uvm_error("SCB", $sformatf(
                        "FAIL RD (uninit) addr=%0h expected 0 got=%0h",
                        word_addr, txn.data))
                end
            end
        end
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("SCB", $sformatf(
            "Scoreboard summary: PASS=%0d  FAIL=%0d",
            pass_count, fail_count), UVM_LOW)
        if (fail_count > 0)
            `uvm_error("SCB", "*** REGRESSION FAILED ***")
        else
            `uvm_info("SCB", "*** REGRESSION PASSED ***", UVM_LOW)
    endfunction
endclass

// Regression environment — adds the scoreboard and wires monitor → scoreboard
class regression_env extends uvm_axi4lite_env;
    `uvm_component_utils(regression_env)

    mem_scoreboard scb;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        scb = mem_scoreboard::type_id::create("scb", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        // Connect monitor's analysis port to the scoreboard
        agt.mon.item_collected_port.connect(scb.analysis_export);
    endfunction
endclass

// Walking-ones write-then-read sequence
class regression_seq extends uvm_axi4lite_base_seq;
    `uvm_object_utils(regression_seq)

    parameter int NUM_WORDS = 32;   // 32 words = 128 bytes

    function new(string name = "regression_seq");
        super.new(name);
    endfunction

    task body();
        uvm_axi4lite_txn item;

        `uvm_info("SEQ", $sformatf(
            "regression_seq: writing %0d words (walking-ones)", NUM_WORDS), UVM_LOW)

        // Write: word i at byte address i*4, data = 1 << (i % 32)
        for (int i = 0; i < NUM_WORDS; i++) begin
            `uvm_create(item)
            item.trans  = WRITE;
            item.addr   = 16'(i * 4);
            item.data   = 32'(1 << (i % 32));
            item.cycles = 1;
            `uvm_send(item)
        end

        `uvm_info("SEQ", "regression_seq: reading back", UVM_LOW)

        // Read back in the same order
        for (int i = 0; i < NUM_WORDS; i++) begin
            `uvm_create(item)
            item.trans  = READ;
            item.addr   = 16'(i * 4);
            item.cycles = 1;
            `uvm_send(item)
        end
    endtask
endclass

class test_regression extends uvm_test;
    `uvm_component_utils(test_regression)

    regression_env env;   // uses the upgraded env with scoreboard

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = regression_env::type_id::create("env", this);
    endfunction

    task run_phase(uvm_phase phase);
        regression_seq seq;
        phase.raise_objection(this);
        seq = regression_seq::type_id::create("seq");
        `uvm_info("TEST", "Starting test_regression", UVM_LOW)
        seq.start(env.agt.sqr);
        #500;   // allow last read response to propagate to monitor/scoreboard
        `uvm_info("TEST", "test_regression DONE", UVM_LOW)
        phase.drop_objection(this);
    endtask
endclass