/*
 * Copyright (c) 2026 Avronil
 * SPDX-License-Identifier: Apache-2.0
 *
 * 16 x 8-bit asynchronous (dual-clock) FIFO.
 *
 *  - 5-bit binary pointers (4 address bits + 1 wrap bit) in each domain.
 *  - Pointers cross domains as registered Gray code through 2-flop
 *    synchronizers, so at most one bit changes per crossing.
 *  - FULL  is computed in the write domain, EMPTY in the read domain, both
 *    registered and pessimistic (they deassert a few cycles late, never early).
 *  - rst_n is asynchronous; each domain has its own reset synchronizer
 *    (async assert, sync deassert). Both clocks must toggle for reset to
 *    release in their domain.
 */

`default_nettype none

module async_fifo (
    input  wire       clk_wr,
    input  wire       clk_rd,
    input  wire       rst_n,
    input  wire       wr_en,
    input  wire       rd_en,
    input  wire [7:0] d_in,
    output reg  [7:0] d_out,
    output reg        empty,
    output reg        full
);

    reg [7:0] mem [0:15];

    reg [4:0] wr_ptr, gray_wr;          // write domain
    reg [4:0] rd_ptr, gray_rd;          // read domain
    reg [4:0] syncff1_rd, syncff2_rd;   // gray_rd synchronized into write domain
    reg [4:0] syncff1_wr, syncff2_wr;   // gray_wr synchronized into read domain

    // ------------------------------------------------------------------
    // Reset synchronizers (async assert, sync deassert), one per domain
    // ------------------------------------------------------------------
    // Two rising-edge stages resolve metastability; a third, falling-edge
    // stage releases the domain's reset half a clock period away from the
    // rising edge, so the reset-removal check on every flop has ~T/2 of
    // margin instead of racing the same edge (which failed hold/removal at
    // the tt/ff corners).
    reg rstff1_wr, rstff2_wr, rstff3_wr, rstff1_rd, rstff2_rd, rstff3_rd;
    wire rst_wr_n = rstff3_wr;
    wire rst_rd_n = rstff3_rd;

    always @(posedge clk_wr or negedge rst_n) begin
        if (!rst_n) {rstff2_wr, rstff1_wr} <= 2'b00;
        else        {rstff2_wr, rstff1_wr} <= {rstff1_wr, 1'b1};
    end

    always @(negedge clk_wr or negedge rst_n) begin
        if (!rst_n) rstff3_wr <= 1'b0;
        else        rstff3_wr <= rstff2_wr;
    end

    always @(posedge clk_rd or negedge rst_n) begin
        if (!rst_n) {rstff2_rd, rstff1_rd} <= 2'b00;
        else        {rstff2_rd, rstff1_rd} <= {rstff1_rd, 1'b1};
    end

    always @(negedge clk_rd or negedge rst_n) begin
        if (!rst_n) rstff3_rd <= 1'b0;
        else        rstff3_rd <= rstff2_rd;
    end

    // ------------------------------------------------------------------
    // Next-state values
    // ------------------------------------------------------------------
    wire       wr_fire      = wr_en && !full;
    wire       rd_fire      = rd_en && !empty;
    wire [4:0] wr_ptr_next  = wr_ptr + {4'd0, wr_fire};
    wire [4:0] rd_ptr_next  = rd_ptr + {4'd0, rd_fire};
    wire [4:0] gray_wr_next = (wr_ptr_next >> 1) ^ wr_ptr_next;
    wire [4:0] gray_rd_next = (rd_ptr_next >> 1) ^ rd_ptr_next;

    // ------------------------------------------------------------------
    // Storage (no reset: plain flops, written in the write domain)
    // ------------------------------------------------------------------
    always @(posedge clk_wr) begin
        if (wr_fire)
            mem[wr_ptr[3:0]] <= d_in;
    end

    // ------------------------------------------------------------------
    // Write domain: pointer, Gray pointer, FULL
    // ------------------------------------------------------------------
    always @(posedge clk_wr or negedge rst_wr_n) begin
        if (!rst_wr_n) begin
            wr_ptr  <= 5'd0;
            gray_wr <= 5'd0;
            full    <= 1'b0;
        end else begin
            wr_ptr  <= wr_ptr_next;
            gray_wr <= gray_wr_next;
            // FULL: next Gray write pointer equals synchronized Gray read
            // pointer with its two MSBs inverted.
            full    <= (gray_wr_next == {~syncff2_rd[4:3], syncff2_rd[2:0]});
        end
    end

    // Read pointer -> write domain
    always @(posedge clk_wr or negedge rst_wr_n) begin
        if (!rst_wr_n) begin
            syncff1_rd <= 5'd0;
            syncff2_rd <= 5'd0;
        end else begin
            syncff1_rd <= gray_rd;
            syncff2_rd <= syncff1_rd;
        end
    end

    // ------------------------------------------------------------------
    // Read domain: pointer, Gray pointer, registered data out, EMPTY
    // ------------------------------------------------------------------
    always @(posedge clk_rd or negedge rst_rd_n) begin
        if (!rst_rd_n) begin
            d_out   <= 8'd0;
            rd_ptr  <= 5'd0;
            gray_rd <= 5'd0;
            empty   <= 1'b1;
        end else begin
            if (rd_fire)
                d_out <= mem[rd_ptr[3:0]];
            rd_ptr  <= rd_ptr_next;
            gray_rd <= gray_rd_next;
            // EMPTY: next Gray read pointer equals synchronized Gray write pointer
            empty   <= (gray_rd_next == syncff2_wr);
        end
    end

    // Write pointer -> read domain
    always @(posedge clk_rd or negedge rst_rd_n) begin
        if (!rst_rd_n) begin
            syncff1_wr <= 5'd0;
            syncff2_wr <= 5'd0;
        end else begin
            syncff1_wr <= gray_wr;
            syncff2_wr <= syncff1_wr;
        end
    end

endmodule

`default_nettype wire
