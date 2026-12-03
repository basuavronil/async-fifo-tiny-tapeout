/*
 * Copyright (c) 2026 Avronil
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

// Asynchronous FIFO for Tiny Tapeout.
//   Write clock : clk        (Tiny Tapeout system clock)
//   Read clock  : uio_in[2]  (external clock on a bidirectional pin)
module tt_um_basuavronil_async_fifo (
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // always 1 when the design is powered, so you can ignore it
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n - low to reset
);

    wire empty;
    wire full;

    async_fifo fifo_inst (
        .clk_wr (clk),
        .clk_rd (uio_in[2]),
        .rst_n  (rst_n),
        .wr_en  (uio_in[0]),
        .rd_en  (uio_in[1]),
        .d_in   (ui_in),
        .d_out  (uo_out),
        .empty  (empty),
        .full   (full)
    );

    // uio[0] WR_EN (in), uio[1] RD_EN (in), uio[2] RD_CLK (in),
    // uio[3] EMPTY (out), uio[4] FULL (out), uio[7:5] unused (in)
    assign uio_out = {3'b000, full, empty, 3'b000};
    assign uio_oe  = 8'b0001_1000;

    // List all unused inputs to prevent warnings
    wire _unused = &{ena, uio_in[7:3], 1'b0};

endmodule

`default_nettype wire
