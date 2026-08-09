
`timescale 1ns / 1ps
//==================================================================
// Testbench for arinc429_tx
//
// Strategy:
//   1. Instantiate the DUT with small timing parameters so
//      simulation runs fast (CLKS_PER_BIT = 4, gap = 4 bits).
//   2. For each test word: drive label/sdi/data/ssm, pulse
//      tx_start, then sample tx_data once per bit period
//      (mid-bit, for setup/hold margin) while tx_busy is high.
//   3. Reconstruct the 32-bit word from the captured serial
//      stream, undo the label bit-reversal, and compare every
//      field plus the parity bit against the expected values.
//   4. Also check tx_done pulses exactly one cycle after the
//      word + gap finishes, and that tx_busy behaves correctly.
//==================================================================

module arinc429_tx_tb;

    // ------------------------------------------------------------
    // DUT parameters: CLK_FREQ_HZ / ARINC_BAUD = 4 clocks per bit
    // ------------------------------------------------------------
    localparam integer CLK_FREQ_HZ    = 4_000_000;
    localparam integer ARINC_BAUD     = 1_000_000;   // -> CLKS_PER_BIT = 4
    localparam integer INTERWORD_BITS = 4;
    localparam integer CLKS_PER_BIT   = CLK_FREQ_HZ / ARINC_BAUD;

    localparam integer CLK_PERIOD = 10; // ns

    // ------------------------------------------------------------
    // DUT I/O
    // ------------------------------------------------------------
    reg         clk;
    reg         rst;
    reg         tx_start;
    reg  [7:0]  label;
    reg  [1:0]  sdi;
    reg  [18:0] data;
    reg  [1:0]  ssm;

    wire        tx_data;
    wire        tx_busy;
    wire        tx_done;

    integer errors;
    integer test_num;

    // ------------------------------------------------------------
    // DUT instance
    // ------------------------------------------------------------
    arinc429_tx #(
        .CLK_FREQ_HZ   (CLK_FREQ_HZ),
        .ARINC_BAUD    (ARINC_BAUD),
        .INTERWORD_BITS(INTERWORD_BITS)
    ) dut (
        .clk     (clk),
        .rst     (rst),
        .tx_start(tx_start),
        .label   (label),
        .sdi     (sdi),
        .data    (data),
        .ssm     (ssm),
        .tx_data (tx_data),
        .tx_busy (tx_busy),
        .tx_done (tx_done)
    );

    // ------------------------------------------------------------
    // Clock generation
    // ------------------------------------------------------------
    initial clk = 1'b0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // ------------------------------------------------------------
    // Task: apply reset
    // ------------------------------------------------------------
    task do_reset;
        begin
            rst      = 1'b1;
            tx_start = 1'b0;
            label    = 8'd0;
            sdi      = 2'd0;
            data     = 19'd0;
            ssm      = 2'd0;
            repeat (3) @(posedge clk);
            rst = 1'b0;
            @(posedge clk);
        end
    endtask

    // ------------------------------------------------------------
    // Task: send one word and check the result
    // ------------------------------------------------------------
    task send_and_check;
        input [7:0]  t_label;
        input [1:0]  t_sdi;
        input [18:0] t_data;
        input [1:0]  t_ssm;

        reg [31:0] captured;   // bit i captured into captured[i]
        reg [7:0]  rx_label;
        reg [1:0]  rx_sdi;
        reg [18:0] rx_data;
        reg [1:0]  rx_ssm;
        reg        rx_parity;
        reg        exp_parity;
        integer    i;
        integer    gap_cycles;
        begin
            test_num = test_num + 1;

            // Drive inputs and pulse tx_start for one cycle
            @(posedge clk);
            label    = t_label;
            sdi      = t_sdi;
            data     = t_data;
            ssm      = t_ssm;
            tx_start = 1'b1;
            @(posedge clk);
            tx_start = 1'b0;

            // DUT needs one LOAD cycle before tx_busy/TX begins
            @(posedge clk);

            // Sample tx_data at the middle of every bit period,
            // for 32 bits, while the word is being shifted out.
            for (i = 0; i < 32; i = i + 1) begin
                repeat (CLKS_PER_BIT/2) @(posedge clk);
                captured[i] = tx_data;
                repeat (CLKS_PER_BIT - CLKS_PER_BIT/2) @(posedge clk);
            end

            // Undo the label bit-reversal transmitted first
            rx_label[7] = captured[0];
            rx_label[6] = captured[1];
            rx_label[5] = captured[2];
            rx_label[4] = captured[3];
            rx_label[3] = captured[4];
            rx_label[2] = captured[5];
            rx_label[1] = captured[6];
            rx_label[0] = captured[7];

            rx_sdi    = captured[9:8];
            rx_data   = captured[28:10];
            rx_ssm    = captured[30:29];
            rx_parity = captured[31];

            exp_parity = ~(^{t_label, t_sdi, t_data, t_ssm});

            // ---- Checks ----
            if (rx_label !== t_label) begin
                $display("[T%0d] FAIL: label mismatch. exp=%h got=%h", test_num, t_label, rx_label);
                errors = errors + 1;
            end
            if (rx_sdi !== t_sdi) begin
                $display("[T%0d] FAIL: sdi mismatch. exp=%b got=%b", test_num, t_sdi, rx_sdi);
                errors = errors + 1;
            end
            if (rx_data !== t_data) begin
                $display("[T%0d] FAIL: data mismatch. exp=%h got=%h", test_num, t_data, rx_data);
                errors = errors + 1;
            end
            if (rx_ssm !== t_ssm) begin
                $display("[T%0d] FAIL: ssm mismatch. exp=%b got=%b", test_num, t_ssm, rx_ssm);
                errors = errors + 1;
            end
            if (rx_parity !== exp_parity) begin
                $display("[T%0d] FAIL: parity mismatch. exp=%b got=%b", test_num, exp_parity, rx_parity);
                errors = errors + 1;
            end

            // ---- Gap check: tx_data must stay low for INTERWORD_BITS bit periods ----
            for (gap_cycles = 0; gap_cycles < INTERWORD_BITS * CLKS_PER_BIT; gap_cycles = gap_cycles + 1) begin
                if (tx_data !== 1'b0) begin
                    $display("[T%0d] FAIL: tx_data not low during inter-word gap", test_num);
                    errors = errors + 1;
                end
                @(posedge clk);
            end

            // ---- tx_done should pulse now, tx_busy should drop ----
            if (tx_done !== 1'b1) begin
                $display("[T%0d] FAIL: tx_done did not pulse after gap", test_num);
                errors = errors + 1;
            end
            @(posedge clk);
            if (tx_busy !== 1'b0) begin
                $display("[T%0d] FAIL: tx_busy did not deassert after done", test_num);
                errors = errors + 1;
            end

            if (rx_label === t_label && rx_sdi === t_sdi && rx_data === t_data &&
                rx_ssm === t_ssm && rx_parity === exp_parity)
                $display("[T%0d] PASS: label=%h sdi=%b data=%h ssm=%b parity=%b",
                          test_num, t_label, t_sdi, t_data, t_ssm, exp_parity);
        end
    endtask

    // ------------------------------------------------------------
    // Test sequence
    // ------------------------------------------------------------
    initial begin
        errors   = 0;
        test_num = 0;

        do_reset;

        // Word 1: general mixed-bit pattern
        send_and_check(8'hA5, 2'b10, 19'h2A3C1, 2'b01);

        // Word 2: all zeros (parity should force odd parity -> parity=1)
        send_and_check(8'h00, 2'b00, 19'h00000, 2'b00);

        // Word 3: all ones
        send_and_check(8'hFF, 2'b11, {19{1'b1}}, 2'b11);

        // Word 4: alternating pattern
        send_and_check(8'h55, 2'b01, 19'h15555, 2'b10);

        // Back-to-back words with no gap between issuing tx_start
        // (tx_start is ignored while busy; just confirm normal operation)
        send_and_check(8'h3C, 2'b10, 19'h0F0F0, 2'b01);

        if (errors == 0)
            $display("\n=== ALL %0d TESTS PASSED ===\n", test_num);
        else
            $display("\n=== %0d ERROR(S) ACROSS %0d TESTS ===\n", errors, test_num);

        $finish;
    end

    // ------------------------------------------------------------
    // Waveform dump (optional, for GTKWave/ModelSim viewing)
    // ------------------------------------------------------------
    initial begin
        $dumpfile("arinc429_tx_tb.vcd");
        $dumpvars(0, arinc429_tx_tb);
    end

endmodule

`timescale 1ns / 1ps

module tb_arinc429_rx;

    reg clk;
    reg rst;

    reg rx_start;
    reg rx_data;

    wire [7:0]  rx_label;
    wire [1:0]  rx_sdi;
    wire [18:0] rx_data_field;
    wire [1:0]  rx_ssm;

    wire [31:0] rx_word;

    wire rx_busy;
    wire rx_valid;
    wire rx_done;
    wire parity_error;


    // ============================================================
    // RECEIVER
    //
    // 1 MHz clock
    // 100 kbps ARINC
    //
    // 10 clock cycles per bit
    // ============================================================

    arinc429_rx #(
        .CLK_FREQ_HZ(1_000_000),
        .ARINC_BAUD(100_000)
    )
    dut (

        .clk(clk),
        .rst(rst),

        .rx_start(rx_start),

        .rx_data(rx_data),

        .rx_label(rx_label),
        .rx_sdi(rx_sdi),
        .rx_data_field(rx_data_field),
        .rx_ssm(rx_ssm),

        .rx_word(rx_word),

        .rx_busy(rx_busy),
        .rx_valid(rx_valid),
        .rx_done(rx_done),
        .parity_error(parity_error)
    );


    // ============================================================
    // 1 MHz CLOCK
    // ============================================================

    initial begin

        clk = 1'b0;

        forever #500 clk = ~clk;

    end


    // ============================================================
    // TEST TASK
    //
    // Sends one complete ARINC word.
    // ============================================================

    task send_word;

        input [7:0]  test_label;
        input [1:0]  test_sdi;
        input [18:0] test_data;
        input [1:0]  test_ssm;

        reg [31:0] word;
        reg parity;

        integer i;

        begin

            // ----------------------------------------------------
            // Generate odd parity
            // ----------------------------------------------------

            parity = ~^{
                test_label,
                test_sdi,
                test_data,
                test_ssm
            };


            // ----------------------------------------------------
            // Construct ARINC word
            // ----------------------------------------------------

            word = 32'd0;

            word[7:0]   = test_label;

            word[9:8]   = test_sdi;

            word[28:10] = test_data;

            word[30:29] = test_ssm;

            word[31]    = parity;


            $display("----------------------------------------");
            $display("Sending ARINC Word");
            $display("Label = %h", test_label);
            $display("SDI   = %b", test_sdi);
            $display("Data  = %h", test_data);
            $display("SSM   = %b", test_ssm);
            $display("Word  = %h", word);
            $display("----------------------------------------");


            // ----------------------------------------------------
            // Start receiver
            // ----------------------------------------------------

            rx_start = 1'b1;

            #1000;

            rx_start = 1'b0;


            // ----------------------------------------------------
            // Send label bits
            //
            // ARINC label transmission order:
            //
            // bit 7 → bit 0
            // ----------------------------------------------------

            for (i = 7; i >= 0; i = i - 1) begin

                rx_data = word[i];

                #10000;

            end


            // ----------------------------------------------------
            // Send remaining bits
            // ----------------------------------------------------

            for (i = 8; i < 32; i = i + 1) begin

                rx_data = word[i];

                #10000;

            end


            // Return bus to idle
            rx_data = 1'b0;

            #10000;

        end

    endtask


    // ============================================================
    // MAIN TEST
    // ============================================================

    initial begin

        rst = 1'b1;

        rx_start = 1'b0;

        rx_data = 1'b0;

        #2000;

        rst = 1'b0;

        #2000;


        // ========================================================
        // TEST 1
        // ========================================================

        $display("========================================");
        $display("RX TEST 1");
        $display("========================================");

        send_word(
            8'hA5,
            2'b01,
            19'h12345,
            2'b00
        );


        wait(rx_done == 1'b1);

        #1000;

        if (rx_valid && !parity_error) begin

            $display("RX TEST 1 PASSED");

        end

        else begin

            $display("RX TEST 1 FAILED");

        end


        // ========================================================
        // TEST 2
        // ========================================================

        #5000;

        $display("========================================");
        $display("RX TEST 2");
        $display("========================================");

        send_word(
            8'h3C,
            2'b10,
            19'h54321,
            2'b01
        );


        wait(rx_done == 1'b1);

        #1000;

        if (rx_valid && !parity_error) begin

            $display("RX TEST 2 PASSED");

        end

        else begin

            $display("RX TEST 2 FAILED");

        end


        // ========================================================
        // TEST 3
        // ========================================================

        #5000;

        $display("========================================");
        $display("RX TEST 3 - ZERO DATA");
        $display("========================================");

        send_word(
            8'h00,
            2'b00,
            19'h00000,
            2'b00
        );


        wait(rx_done == 1'b1);

        #1000;

        if (rx_valid && !parity_error) begin

            $display("RX TEST 3 PASSED");

        end

        else begin

            $display("RX TEST 3 FAILED");

        end


        // ========================================================
        // FINISH
        // ========================================================

        #5000;

        $display("========================================");
        $display("ALL RECEIVER TESTS COMPLETED");
        $display("========================================");

        $finish;

    end

endmodule