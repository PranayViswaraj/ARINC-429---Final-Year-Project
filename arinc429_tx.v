`timescale 1ns / 1ps

module arinc429_tx #(
    parameter integer CLK_FREQ_HZ      = 50_000_000,
    parameter integer ARINC_BAUD       = 100_000,
    parameter integer INTERWORD_BITS   = 4
)(
    input  wire        clk,
    input  wire        rst,

    // Transmission control
    input  wire        tx_start,

    // ARINC 429 word fields
    input  wire [7:0]  label,
    input  wire [1:0]  sdi,
    input  wire [18:0] data,
    input  wire [1:0]  ssm,

    // Outputs
    output reg         tx_data,
    output reg         tx_busy,
    output reg         tx_done
);

    // ============================================================
    // CLOCK / BAUD CALCULATION
    // ============================================================

    localparam integer CLKS_PER_BIT =
                         CLK_FREQ_HZ / ARINC_BAUD;

    localparam integer BIT_COUNTER_WIDTH =
                         $clog2(CLKS_PER_BIT);

    localparam integer GAP_COUNTER_WIDTH =
                         $clog2(INTERWORD_BITS + 1);

    // ============================================================
    // FSM STATES
    // ============================================================

    localparam [2:0]
        IDLE  = 3'd0,
        LOAD  = 3'd1,
        TX    = 3'd2,
        GAP   = 3'd3,
        DONE  = 3'd4;

    reg [2:0] state;

    // ============================================================
    // ARINC 429 WORD
    //
    // ARINC word:
    //
    // Bits 1-8   : Label
    // Bits 9-10  : SDI
    // Bits 11-29 : Data
    // Bits 30-31 : SSM
    // Bit 32     : Parity
    // ============================================================

    reg [31:0] tx_word;

    // ============================================================
    // INTERNAL COUNTERS
    // ============================================================

    reg [BIT_COUNTER_WIDTH-1:0] clk_counter;

    reg [5:0] bit_counter;

    reg [GAP_COUNTER_WIDTH-1:0] gap_counter;

    // ============================================================
    // PARITY
    // ============================================================

    reg parity_bit;

    // ============================================================
    // COMBINATIONAL PARITY GENERATION
    //
    // Odd parity:
    //
    // If number of 1s in bits 1-31 is EVEN,
    // parity bit = 1
    //
    // If number of 1s in bits 1-31 is ODD,
    // parity bit = 0
    // ============================================================

    always @(*) begin
        parity_bit = ~(^{
            label,
            sdi,
            data,
            ssm
        });
    end

    // ============================================================
    // MAIN FSM
    // ============================================================

    always @(posedge clk or posedge rst) begin

        if (rst) begin

            state       <= IDLE;

            tx_word     <= 32'd0;

            tx_data     <= 1'b0;

            tx_busy     <= 1'b0;

            tx_done     <= 1'b0;

            clk_counter <= 0;

            bit_counter <= 0;

            gap_counter <= 0;

        end

        else begin

            // tx_done is normally a one-clock pulse
            tx_done <= 1'b0;

            case (state)

                // =================================================
                // IDLE
                // =================================================

                IDLE: begin

                    tx_busy     <= 1'b0;
                    tx_data     <= 1'b0;

                    clk_counter <= 0;
                    bit_counter <= 0;
                    gap_counter <= 0;

                    if (tx_start) begin
                        state <= LOAD;
                    end

                end


                // =================================================
                // LOAD
                // =================================================

                LOAD: begin

                    // Construct complete 32-bit ARINC word
                    //
                    // Verilog bit positions:
                    //
                    // [7:0]   = ARINC bits 1-8
                    // [9:8]   = ARINC bits 9-10
                    // [28:10] = ARINC bits 11-29
                    // [30:29] = ARINC bits 30-31
                    // [31]    = ARINC bit 32 parity

                    tx_word[7:0]   <= label;

                    tx_word[9:8]   <= sdi;

                    tx_word[28:10] <= data;

                    tx_word[30:29] <= ssm;

                    tx_word[31]    <= parity_bit;

                    tx_busy        <= 1'b1;

                    clk_counter    <= 0;

                    bit_counter    <= 0;

                    state          <= TX;

                end


                // =================================================
                // TRANSMIT
                // =================================================

                TX: begin

                    tx_busy <= 1'b1;

                    // -------------------------------------------------
                    // ARINC 429 SERIAL BIT ORDER
                    //
                    // Label occupies ARINC bits 1-8.
                    // Label is transmitted in reverse vector order:
                    //
                    // label[7] -> first
                    // label[6]
                    // ...
                    // label[0]
                    //
                    // Then:
                    //
                    // ARINC bit 9
                    // ARINC bit 10
                    // ...
                    // ARINC bit 32
                    // -------------------------------------------------

                    if (bit_counter < 8) begin
                        tx_data <= tx_word[7 - bit_counter];
                    end
                    else begin
                        tx_data <= tx_word[bit_counter];
                    end


                    // -------------------------------------------------
                    // BIT TIMING
                    // -------------------------------------------------

                    if (clk_counter == CLKS_PER_BIT - 1) begin

                        clk_counter <= 0;

                        if (bit_counter == 6'd31) begin

                            // All 32 bits transmitted
                            bit_counter <= 0;

                            gap_counter <= 0;

                            state <= GAP;

                        end
                        else begin

                            bit_counter <= bit_counter + 1'b1;

                        end

                    end
                    else begin

                        clk_counter <= clk_counter + 1'b1;

                    end

                end


                // =================================================
                // INTER-WORD GAP
                // =================================================

                GAP: begin

                    tx_busy <= 1'b1;

                    tx_data <= 1'b0;

                    if (gap_counter == INTERWORD_BITS - 1) begin

                        gap_counter <= 0;

                        state <= DONE;

                    end
                    else begin

                        gap_counter <= gap_counter + 1'b1;

                    end

                end


                // =================================================
                // DONE
                // =================================================

                DONE: begin

                    tx_busy <= 1'b0;

                    tx_data <= 1'b0;

                    tx_done <= 1'b1;

                    state <= IDLE;

                end


                // =================================================
                // DEFAULT
                // =================================================

                default: begin

                    state <= IDLE;

                    tx_busy <= 1'b0;

                    tx_data <= 1'b0;

                    tx_done <= 1'b0;

                end

            endcase

        end

    end

endmodules