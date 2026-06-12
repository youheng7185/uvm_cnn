////////////////////////////////////////////////////////////////////////////////
// axi4lite_tests.sv — UVM test classes for axi_cnn CNN inference
////////////////////////////////////////////////////////////////////////////////

class cnn_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(cnn_scoreboard)

    uvm_analysis_imp #(uvm_axi4lite_txn, cnn_scoreboard) analysis_export;

    bit [31:0] last_data_out;
    bit        data_out_captured;
    int        txn_count;
    int        write_count;
    int        read_count;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        analysis_export = new("analysis_export", this);
        txn_count = 0;
        write_count = 0;
        read_count = 0;
        data_out_captured = 0;
    endfunction

    function void write(uvm_axi4lite_txn txn);
        txn_count++;
        if (txn.trans == WRITE) begin
            write_count++;
            `uvm_info("SCB", $sformatf("WR addr=%04h data=%08h (wr #%0d)",
                txn.addr, txn.data, write_count), UVM_HIGH)
        end else begin
            read_count++;
            `uvm_info("SCB", $sformatf("RD addr=%04h data=%08h (rd #%0d)",
                txn.addr, txn.data, read_count), UVM_LOW)
            if ((txn.addr & 16'h0FFC) == 16'h07D8) begin
                last_data_out = txn.data;
                data_out_captured = 1;
                `uvm_info("SCB", $sformatf("DATA_OUT captured: %08h", txn.data), UVM_LOW)
            end
        end
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("SCB", $sformatf(
            "Scoreboard: %0d WR, %0d RD, %0d total transactions",
            write_count, read_count, txn_count), UVM_LOW)
    endfunction
endclass

class cnn_inference_env extends uvm_env;
    `uvm_component_utils(cnn_inference_env)

    uvm_axi4lite_agt agt;
    cnn_scoreboard scb;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        agt = uvm_axi4lite_agt::type_id::create("agt", this);
        scb = cnn_scoreboard::type_id::create("scb", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        agt.mon.item_collected_port.connect(scb.analysis_export);
    endfunction
endclass

class cnn_write_data_seq extends uvm_axi4lite_base_seq;
    `uvm_object_utils(cnn_write_data_seq)

    shortint signed input_data[1960];

    function new(string name = "cnn_write_data_seq");
        super.new(name);
    endfunction

    task body();
        uvm_axi4lite_txn item;
        bit [31:0] word;

        `uvm_info("SEQ", "Writing 490 input words to CNN DATA_IN", UVM_LOW)

        // Reset CNN controller
        `uvm_create(item)
        item.trans  = WRITE;
        item.addr   = 16'h0000;
        item.data   = 32'h00000000;
        item.cycles = 0;
        `uvm_send(item)

        #50;

        for (int w = 0; w < 490; w++) begin
            word = 0;
            for (int b = 0; b < 4; b++) begin
                int idx = w * 4 + b;
                word |= (input_data[idx] & 32'hFF) << (8 * b);
            end
            `uvm_create(item)
            item.trans  = WRITE;
            item.addr   = 16'h0008 + 16'(w * 4);
            item.data   = word;
            item.cycles = 0;
            `uvm_send(item)
        end

        `uvm_info("SEQ", "Writing CONFIG register (start inference)", UVM_LOW)
        `uvm_create(item)
        item.trans  = WRITE;
        item.addr   = 16'h0004;
        item.data   = 32'h00000001;
        item.cycles = 0;
        `uvm_send(item)

        `uvm_info("SEQ", "All 490 data words + CONFIG written", UVM_LOW)
    endtask
endclass

class single_read_seq extends uvm_axi4lite_base_seq;
    `uvm_object_utils(single_read_seq)

    bit [15:0] rd_addr;

    function new(string name = "single_read_seq");
        super.new(name);
    endfunction

    task body();
        uvm_axi4lite_txn item;
        `uvm_create(item)
        item.trans  = READ;
        item.addr   = rd_addr;
        item.cycles = 0;
        `uvm_send(item)
    endtask
endclass

class single_write_seq extends uvm_axi4lite_base_seq;
    `uvm_object_utils(single_write_seq)

    bit [15:0] wr_addr;
    bit [31:0] wr_data;

    function new(string name = "single_write_seq");
        super.new(name);
    endfunction

    task body();
        uvm_axi4lite_txn item;
        `uvm_create(item)
        item.trans  = WRITE;
        item.addr   = wr_addr;
        item.data   = wr_data;
        item.cycles = 0;
        `uvm_send(item)
    endtask
endclass

class test_cnn_no extends uvm_test;
    `uvm_component_utils(test_cnn_no)

    cnn_inference_env env;
    protected virtual uvm_axi4lite_if vif;
    localparam byte expected[4] = '{-128, -114, -128, 110};
    
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = cnn_inference_env::type_id::create("env", this);
        if (!uvm_config_db#(virtual uvm_axi4lite_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "Virtual interface not found in test_cnn_no")
    endfunction

    task run_phase(uvm_phase phase);
        cnn_write_data_seq wr_seq;
        single_read_seq rd_seq;

        phase.raise_objection(this);
        `uvm_info("TEST", "Starting test_cnn_no (input=conv2d_input_no)", UVM_LOW)

        wr_seq = cnn_write_data_seq::type_id::create("wr_seq");
        for (int i = 0; i < 1960; i++)
            wr_seq.input_data[i] = input_data_pkg::conv2d_input_no[i];
        wr_seq.start(env.agt.sqr);

        `uvm_info("TEST", "Waiting for inference to complete (IRQ)...", UVM_LOW)
        @(posedge vif.IRQ);   // now wait for this inference to actually finish
        `uvm_info("TEST", "IRQ asserted — inference complete", UVM_LOW)

        #200;

        rd_seq = single_read_seq::type_id::create("rd_seq");
        rd_seq.rd_addr = 16'h07D8;
        rd_seq.start(env.agt.sqr);

        #500;

        check_result(expected, "test_cnn_no");
        vif.do_reset();
        #100;
        phase.drop_objection(this);
    endtask

    task check_result(byte exp[4], string label);
        bit [31:0] result;
        bit pass;

        if (!env.scb.data_out_captured) begin
            `uvm_error("TEST", "DATA_OUT was never read — scoreboard has no result")
            return;
        end

        result = env.scb.last_data_out;
        `uvm_info("TEST", $sformatf("DATA_OUT = %08h", result), UVM_LOW)

        pass = 1;
        for (int i = 0; i < 4; i++) begin
            byte actual_byte;
            actual_byte = byte'(result[8*i +: 8]);
            `uvm_info("RESULT", $sformatf(
                "Byte %0d: expected=%0d  actual=%0d  %s",
                i, exp[i], actual_byte,
                (actual_byte == exp[i]) ? "PASS" : "FAIL"), UVM_LOW)
            if (actual_byte != exp[i]) pass = 0;
        end

        if (pass)
            `uvm_info("TEST", $sformatf("*** %s PASSED ***", label), UVM_LOW)
        else
            `uvm_error("TEST", $sformatf("*** %s FAILED ***", label))
    endtask
endclass

class test_cnn_yes extends uvm_test;
    `uvm_component_utils(test_cnn_yes)

    cnn_inference_env env;
    protected virtual uvm_axi4lite_if vif;
    localparam byte expected[4] = '{-128, -128, 121, -128};

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = cnn_inference_env::type_id::create("env", this);
        if (!uvm_config_db#(virtual uvm_axi4lite_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "Virtual interface not found in test_cnn_yes")
    endfunction

    task run_phase(uvm_phase phase);
        cnn_write_data_seq wr_seq;
        single_read_seq rd_seq;

        phase.raise_objection(this);
        `uvm_info("TEST", "Starting test_cnn_yes (input=conv2d_input_yes)", UVM_LOW)

        wr_seq = cnn_write_data_seq::type_id::create("wr_seq");
        for (int i = 0; i < 1960; i++)
            wr_seq.input_data[i] = input_data_pkg::conv2d_input_yes[i];
        wr_seq.start(env.agt.sqr);

        `uvm_info("TEST", "Waiting for inference to complete (IRQ)...", UVM_LOW)
        @(posedge vif.IRQ);
        `uvm_info("TEST", "IRQ asserted — inference complete", UVM_LOW)

        #200;

        rd_seq = single_read_seq::type_id::create("rd_seq");
        rd_seq.rd_addr = 16'h07D8;
        rd_seq.start(env.agt.sqr);

        #500;

        check_result(expected, "test_cnn_yes");
        vif.do_reset();
        #100;
        phase.drop_objection(this);
    endtask

    task check_result(byte exp[4], string label);
        bit [31:0] result;
        bit pass;

        if (!env.scb.data_out_captured) begin
            `uvm_error("TEST", "DATA_OUT was never read — scoreboard has no result")
            return;
        end

        result = env.scb.last_data_out;
        `uvm_info("TEST", $sformatf("DATA_OUT = %08h", result), UVM_LOW)

        pass = 1;
        for (int i = 0; i < 4; i++) begin
            byte actual_byte;
            actual_byte = byte'(result[8*i +: 8]);
            `uvm_info("RESULT", $sformatf(
                "Byte %0d: expected=%0d  actual=%0d  %s",
                i, exp[i], actual_byte,
                (actual_byte == exp[i]) ? "PASS" : "FAIL"), UVM_LOW)
            if (actual_byte != exp[i]) pass = 0;
        end

        if (pass)
            `uvm_info("TEST", $sformatf("*** %s PASSED ***", label), UVM_LOW)
        else
            `uvm_error("TEST", $sformatf("*** %s FAILED ***", label))
    endtask
endclass

class test_cnn_silence extends uvm_test;
    `uvm_component_utils(test_cnn_silence)

    cnn_inference_env env;
    protected virtual uvm_axi4lite_if vif;
    localparam byte expected[4] = '{-39, -67, -67, -77};

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = cnn_inference_env::type_id::create("env", this);
        if (!uvm_config_db#(virtual uvm_axi4lite_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "Virtual interface not found in test_cnn_silence")
    endfunction

    task run_phase(uvm_phase phase);
        cnn_write_data_seq wr_seq;
        single_read_seq rd_seq;

        phase.raise_objection(this);
        `uvm_info("TEST", "Starting test_cnn_silence (input=conv2d_input_silence)", UVM_LOW)

        wr_seq = cnn_write_data_seq::type_id::create("wr_seq");
        for (int i = 0; i < 1960; i++)
            wr_seq.input_data[i] = input_data_pkg::conv2d_input_silence[i];
        wr_seq.start(env.agt.sqr);

        `uvm_info("TEST", "Waiting for inference to complete (IRQ)...", UVM_LOW)
        @(posedge vif.IRQ);
        `uvm_info("TEST", "IRQ asserted — inference complete", UVM_LOW)

        #200;

        rd_seq = single_read_seq::type_id::create("rd_seq");
        rd_seq.rd_addr = 16'h07D8;
        rd_seq.start(env.agt.sqr);

        #500;

        check_result(expected, "test_cnn_silence");

        vif.do_reset();
        #100;
        phase.drop_objection(this);
    endtask

    task check_result(byte exp[4], string label);
        bit [31:0] result;
        bit pass;

        if (!env.scb.data_out_captured) begin
            `uvm_error("TEST", "DATA_OUT was never read — scoreboard has no result")
            return;
        end

        result = env.scb.last_data_out;
        `uvm_info("TEST", $sformatf("DATA_OUT = %08h", result), UVM_LOW)

        pass = 1;
        for (int i = 0; i < 4; i++) begin
            byte actual_byte;
            actual_byte = byte'(result[8*i +: 8]);
            `uvm_info("RESULT", $sformatf(
                "Byte %0d: expected=%0d  actual=%0d  %s",
                i, exp[i], actual_byte,
                (actual_byte == exp[i]) ? "PASS" : "FAIL"), UVM_LOW)
            if (actual_byte != exp[i]) pass = 0;
        end

        if (pass)
            `uvm_info("TEST", $sformatf("*** %s PASSED ***", label), UVM_LOW)
        else
            `uvm_error("TEST", $sformatf("*** %s FAILED ***", label))
    endtask
endclass

class test_cnn_noise extends uvm_test;
    `uvm_component_utils(test_cnn_noise)

    cnn_inference_env env;
    protected virtual uvm_axi4lite_if vif;
    localparam byte expected[4] = '{115, -125, -126, -125};


    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = cnn_inference_env::type_id::create("env", this);
        if (!uvm_config_db#(virtual uvm_axi4lite_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "Virtual interface not found in test_cnn_noise")
    endfunction

    task run_phase(uvm_phase phase);
        cnn_write_data_seq wr_seq;
        single_read_seq rd_seq;

        phase.raise_objection(this);
        `uvm_info("TEST", "Starting test_cnn_noise (input=conv2d_input_noise)", UVM_LOW)

        wr_seq = cnn_write_data_seq::type_id::create("wr_seq");
        for (int i = 0; i < 1960; i++)
            wr_seq.input_data[i] = input_data_pkg::conv2d_input_noise[i];
        wr_seq.start(env.agt.sqr);

        `uvm_info("TEST", "Waiting for inference to complete (IRQ)...", UVM_LOW)
        @(posedge vif.IRQ);
        `uvm_info("TEST", "IRQ asserted — inference complete", UVM_LOW)

        #200;

        rd_seq = single_read_seq::type_id::create("rd_seq");
        rd_seq.rd_addr = 16'h07D8;
        rd_seq.start(env.agt.sqr);

        #500;

        check_result(expected, "test_cnn_noise");

        vif.do_reset();
        #100;
        phase.drop_objection(this);
    endtask

    task check_result(byte exp[4], string label);
        bit [31:0] result;
        bit pass;

        if (!env.scb.data_out_captured) begin
            `uvm_error("TEST", "DATA_OUT was never read — scoreboard has no result")
            return;
        end

        result = env.scb.last_data_out;
        `uvm_info("TEST", $sformatf("DATA_OUT = %08h", result), UVM_LOW)

        pass = 1;
        for (int i = 0; i < 4; i++) begin
            byte actual_byte;
            actual_byte = byte'(result[8*i +: 8]);
            `uvm_info("RESULT", $sformatf(
                "Byte %0d: expected=%0d  actual=%0d  %s",
                i, exp[i], actual_byte,
                (actual_byte == exp[i]) ? "PASS" : "FAIL"), UVM_LOW)
            if (actual_byte != exp[i]) pass = 0;
        end

        if (pass)
            `uvm_info("TEST", $sformatf("*** %s PASSED ***", label), UVM_LOW)
        else
            `uvm_error("TEST", $sformatf("*** %s FAILED ***", label))
    endtask
endclass