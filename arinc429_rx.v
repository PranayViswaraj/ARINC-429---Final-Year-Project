`timescale 1ns / 1ps
//==================================================================
// ARINC 429 Transmitter
//
// Builds a 32-bit ARINC 429 word (Label, SDI, Data, SSM, Parity)
// and serially transmits it LSB-first using a shift register,
// followed by an inter-word gap.
//
// Key simplification vs. a naive implementation:
// The ARINC "Label" field (bits 1-8) is transmitted bit-reversed
// (MSB of the label goes out first), while every other field is
// transmitted normal LSB-first. Instead of branching on bit_counter
// every clock to decide which direction to read from, we simply
// store the label PRE-REVERSED when we build tx_word. After that,
// the whole 32-bit word can be shifted out with one uniform
// shift-register loop - no per-bit branching needed in TX.
//==================================================================

module arinc429_tx #(
    parameter integer CLK_FREQ_HZ    = 50_000_000,
    parameter integer ARINC_BAUD     = 100_000,
    parameter integer INTERWORD_BITS = 4
)(
    input  wire        clk,
    input  wire        rst,

    input  wire        tx_start,

    input  wire [7:0]  label,
    input  wire [1:0]  sdi,
    input  wire [18:0] data,
    input  wire [1:0]  ssm,

    output reg         tx_data,
    output reg         tx_busy,
    output reg         tx_done
);

    // ============================================================
    // TIMING CONSTANTS
    // ============================================================
    localparam integer CLKS_PER_BIT     = CLK_FREQ_HZ / ARINC_BAUD;
    localparam integer BIT_TIMER_WIDTH  = $clog2(CLKS_PER_BIT);
    localparam integer GAP_TIMER_WIDTH  = $clog2(INTERWORD_BITS + 1);

    // ============================================================
    // FSM STATES
    // ============================================================
    localparam [2:0]
        IDLE = 3'd0,
        LOAD = 3'd1,
        TX   = 3'd2,
        GAP  = 3'd3,
        DONE = 3'd4;

    reg [2:0] state;

    // ============================================================
    // WORD / SHIFT REGISTER
    // ============================================================
    reg [31:0] shift_reg;     // holds the word; shifts right each bit
    reg [4:0]  bit_counter;   // 0..31, 5 bits is enough (was 6 before)

    // ============================================================
    // TIMERS
    // ============================================================
    reg [BIT_TIMER_WIDTH-1:0] bit_timer;
    reg [GAP_TIMER_WIDTH-1:0] gap_timer;

    // ============================================================
    // PARITY (odd parity across Label+SDI+Data+SSM)
    // ============================================================
    wire parity_bit = ~(^{label, sdi, data, ssm});

    // ============================================================
    // BIT-REVERSED LABEL
    // Simple reversal so the shift register can transmit the whole
    // word uniformly LSB-first (see header comment).
    // ============================================================
    wire [7:0] label_rev = {label[0], label[1], label[2], label[3],
                             label[4], label[5], label[6], label[7]};

    // ============================================================
    // MAIN FSM
    // ============================================================
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state       <= IDLE;
            shift_reg   <= 32'd0;
            tx_data     <= 1'b0;
            tx_busy     <= 1'b0;
            tx_done     <= 1'b0;
            bit_timer   <= 0;
            bit_counter <= 0;
            gap_timer   <= 0;
        end
        else begin
            tx_done <= 1'b0;   // one-clock pulse by default

            case (state)

                // --------------------------------------------
                IDLE: begin
                    tx_busy     <= 1'b0;
                    tx_data     <= 1'b0;
                    bit_timer   <= 0;
                    bit_counter <= 0;
                    gap_timer   <= 0;

                    if (tx_start)
                        state <= LOAD;
                end

                // --------------------------------------------
                // Build the word once, with the label already
                // bit-reversed so TX can just shift it out.
                LOAD: begin
                    shift_reg <= {parity_bit, ssm, data, sdi, label_rev};
                    tx_busy     <= 1'b1;
                    bit_timer   <= 0;
                    bit_counter <= 0;
                    state       <= TX;
                end

                // --------------------------------------------
                // Uniform shift-out: always send the current LSB,
                // then shift right. No per-bit branching needed.
                TX: begin
                    tx_busy <= 1'b1;
                    tx_data <= shift_reg[0];

                    if (bit_timer == CLKS_PER_BIT - 1) begin
                        bit_timer <= 0;
                        shift_reg <= shift_reg >> 1;

                        if (bit_counter == 5'd31) begin
                            bit_counter <= 0;
                            gap_timer   <= 0;
                            state       <= GAP;
                        end
                        else begin
                            bit_counter <= bit_counter + 1'b1;
                        end
                    end
                    else begin
                        bit_timer <= bit_timer + 1'b1;
                    end
                end

                // --------------------------------------------
                GAP: begin
                    tx_busy <= 1'b1;
                    tx_data <= 1'b0;

                    if (gap_timer == INTERWORD_BITS - 1) begin
                        gap_timer <= 0;
                        state     <= DONE;
                    end
                    else begin
                        gap_timer <= gap_timer + 1'b1;
                    end
                end

                // --------------------------------------------
                DONE: begin
                    tx_busy <= 1'b0;
                    tx_data <= 1'b0;
                    tx_done <= 1'b1;
                    state   <= IDLE;
                end

                // --------------------------------------------
                default: begin
                    state   <= IDLE;
                    tx_busy <= 1'b0;
                    tx_data <= 1'b0;
                    tx_done <= 1'b0;
                end

            endcase
        end
    end

endmodule