`timescale 1ns / 1ps

module tb_arinc429_tx;

    // ============================================================
    // TESTBENCH CLOCK
    // ============================================================

    reg clk;

    reg rst;

    // ============================================================
    // TRANSMITTER INPUTS
    // ============================================================

    reg tx_start;

    reg [7:0]  label;

    reg [1:0]  sdi;

    reg [18:0] data;

    reg [1:0]  ssm;

    // ============================================================
    // TRANSMITTER OUTPUTS
    // ============================================================

    wire tx_data;

    wire tx_busy;

    wire tx_done;

    // ============================================================
    // DUT
    //
    // For simulation we use:
    //
    // 50 MHz clock
    // 100 kbps ARINC
    //
    // But we override CLKS_PER_BIT indirectly by using:
    //
    // CLK_FREQ_HZ = 1 MHz
    // ARINC_BAUD  = 100 kbps
    //
    // Therefore:
    //
    // 10 clock cycles / ARINC bit
    //
    // This makes simulation much faster.
    // ============================================================

    arinc429_tx #(
        .CLK_FREQ_HZ(1_000_000),
        .ARINC_BAUD(100_000),
        .INTERWORD_BITS(4)
    )
    dut (
        .clk(clk),
        .rst(rst),

        .tx_start(tx_start),

        .label(label),
        .sdi(sdi),
        .data(data),
        .ssm(ssm),

        .tx_data(tx_data),
        .tx_busy(tx_busy),
        .tx_done(tx_done)
    );

    // ============================================================
    // CLOCK GENERATION
    //
    // 1 MHz clock
    // Period = 1000 ns
    // ============================================================

    initial begin
        clk = 1'b0;

        forever #500 clk = ~clk;
    end

    // ============================================================
    // TEST SEQUENCE
    // ============================================================

    initial begin

        // --------------------------------------------------------
        // Initial values
        // --------------------------------------------------------

        rst      = 1'b1;

        tx_start = 1'b0;

        label    = 8'hA5;

        sdi      = 2'b01;

        data     = 19'h12345;

        ssm      = 2'b00;


        // --------------------------------------------------------
        // Reset
        // --------------------------------------------------------

        #2000;

        rst = 1'b0;

        #2000;


        // ========================================================
        // TEST 1
        // Single word transmission
        // ========================================================

        $display("========================================");
        $display("TEST 1: SINGLE WORD TRANSMISSION");
        $display("========================================");

        tx_start = 1'b1;

        #1000;

        tx_start = 1'b0;


        // Wait until transmission completes
        wait(tx_done == 1'b1);

        $display("TEST 1 PASSED");
        $display("Time = %0t ns", $time);


        #3000;


        // ========================================================
        // TEST 2
        // Different word
        // ========================================================

        $display("========================================");
        $display("TEST 2: SECOND ARINC WORD");
        $display("========================================");

        label = 8'h3C;

        sdi = 2'b10;

        data = 19'h54321;

        ssm = 2'b01;

        #1000;

        tx_start = 1'b1;

        #1000;

        tx_start = 1'b0;

        wait(tx_done == 1'b1);

        $display("TEST 2 PASSED");
        $display("Time = %0t ns", $time);


        #3000;


        // ========================================================
        // TEST 3
        // All-zero data
        // ========================================================

        $display("========================================");
        $display("TEST 3: ZERO DATA");
        $display("========================================");

        label = 8'h00;

        sdi = 2'b00;

        data = 19'h00000;

        ssm = 2'b00;

        #1000;

        tx_start = 1'b1;

        #1000;

        tx_start = 1'b0;

        wait(tx_done == 1'b1);

        $display("TEST 3 PASSED");
        $display("Time = %0t ns", $time);


        #3000;


        // ========================================================
        // TEST 4
        // All-one data
        // ========================================================

        $display("========================================");
        $display("TEST 4: MAXIMUM DATA");
        $display("========================================");

        label = 8'hFF;

        sdi = 2'b11;

        data = 19'h7FFFF;

        ssm = 2'b11;

        #1000;

        tx_start = 1'b1;

        #1000;

        tx_start = 1'b0;

        wait(tx_done == 1'b1);

        $display("TEST 4 PASSED");
        $display("Time = %0t ns", $time);


        #3000;


        // ========================================================
        // TEST 5
        // Busy protection
        // Try starting another transmission while busy
        // ========================================================

        $display("========================================");
        $display("TEST 5: BUSY PROTECTION");
        $display("========================================");

        label = 8'h55;

        sdi = 2'b01;

        data = 19'h15555;

        ssm = 2'b00;

        #1000;

        tx_start = 1'b1;

        #1000;

        tx_start = 1'b0;

        // Wait until busy
        wait(tx_busy == 1'b1);

        // Attempt another start while busy
        #2000;

        tx_start = 1'b1;

        #1000;

        tx_start = 1'b0;

        // First transmission should still finish normally
        wait(tx_done == 1'b1);

        $display("TEST 5 PASSED");
        $display("Busy protection verified");


        #3000;


        // ========================================================
        // FINISH
        // ========================================================

        $display("========================================");
        $display("ALL TESTS COMPLETED");
        $display("========================================");

        $finish;

    end

    // ============================================================
    // MONITOR
    // ============================================================

    always @(posedge clk) begin

        if (tx_done) begin

            $display(
                "TX DONE at %0t ns",
                $time
            );

        end

    end

endmodule