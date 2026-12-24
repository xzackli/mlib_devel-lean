(* KEEP_HIERARCHY = "yes" *)
module wb_register_ppc2simulink #(
    parameter INIT_VAL = 32'h00000000
  ) (
    input         wb_clk_i,
    input         wb_rst_i,
    output [31:0] wb_dat_o,
    output        wb_err_o,
    output        wb_ack_o,
    input  [31:0] wb_adr_i,
    input  [3:0]  wb_sel_i,
    input  [31:0] wb_dat_i,
    input         wb_we_i,
    input         wb_cyc_i,
    input         wb_stb_i,
    input         user_clk,
    output [31:0] user_data_out
  );

  /* Wishbone domain shadow register (CPU readback and latest committed word) */
  reg [31:0] reg_buffer = INIT_VAL;
  /* Frozen CDC payload register: strictly immutable while req_toggle != ack_sync2 */
  reg [31:0] cdc_data = INIT_VAL;
  /* Application clock domain output register */
  reg [31:0] user_data_out_reg = INIT_VAL;

  /* 4-deep pending shift queue: losslessly preserves multi-write software
   * control sequences (e.g. 0 -> 1 -> 0 casperfpga snapshot arm pulses, up to
   * 5 back-to-back writes with 0 user_clk ticks between them), while coalescing
   * into tail slot q3 if >5 writes arrive while user_clk is stopped at 0 Hz. */
  reg [31:0] q0 = INIT_VAL;
  reg [31:0] q1 = INIT_VAL;
  reg [31:0] q2 = INIT_VAL;
  reg [31:0] q3 = INIT_VAL;
  reg [2:0]  q_count = 3'd0;

  /* Non-blocking 2-phase toggle CDC handshake */
  reg req_toggle  = 1'b0;
  reg seen_toggle = 1'b0;
  reg wb_ack_reg  = 1'b0;

  (* ASYNC_REG = "TRUE" *) reg req_sync1 = 1'b0;
  (* ASYNC_REG = "TRUE" *) reg req_sync2 = 1'b0;
  (* ASYNC_REG = "TRUE" *) reg ack_sync1 = 1'b0;
  (* ASYNC_REG = "TRUE" *) reg ack_sync2 = 1'b0;

  /* Suppress unused port warnings while keeping exact Wishbone slave signature */
  wire _unused_ok = &{1'b0, wb_adr_i};

  wire wb_req   = wb_cyc_i && wb_stb_i && !wb_ack_reg;
  /* Zero byte-enable (wb_sel_i == 4'b0000, e.g. AXI4-Lite zero WSTRB through
   * axi_wb_bridge) still ACKs in 1 cycle without mutating reg_buffer. */
  wire wb_write = !wb_rst_i && wb_req && wb_we_i && (|wb_sel_i);
  wire cdc_idle = (req_toggle == ack_sync2);

  wire [31:0] byte_mask = {
    {8{wb_sel_i[3]}}, {8{wb_sel_i[2]}},
    {8{wb_sel_i[1]}}, {8{wb_sel_i[0]}}
  };
  wire [31:0] next_reg = (reg_buffer & ~byte_mask) | (wb_dat_i & byte_mask);

  assign wb_err_o      = 1'b0;
  assign wb_ack_o      = wb_ack_reg;
  assign wb_dat_o      = wb_ack_reg ? reg_buffer : 32'b0;
  assign user_data_out = user_data_out_reg;

  always @(posedge wb_clk_i) begin
    ack_sync1  <= seen_toggle;
    ack_sync2  <= ack_sync1;
    /* Always ACK reads and writes in 1 cycle so a stopped/uninitialized
     * ADC user_clk at boot can never time out wbs_arbiter or emit a late ACK. */
    wb_ack_reg <= !wb_rst_i && wb_req;

    if (wb_rst_i) begin
      reg_buffer <= INIT_VAL;
      if (cdc_idle) begin
        q_count <= 3'd0;
        if (cdc_data != INIT_VAL) begin
          cdc_data   <= INIT_VAL;
          req_toggle <= ~req_toggle;
        end
      end else begin
        if (cdc_data != INIT_VAL) begin
          q0      <= INIT_VAL;
          q_count <= 3'd1;
        end else begin
          q_count <= 3'd0;
        end
      end
    end else begin
      if (wb_write) begin
        reg_buffer <= next_reg;
      end

      if (cdc_idle) begin
        if (q_count != 3'd0) begin
          cdc_data   <= q0;
          req_toggle <= ~req_toggle;
          if (wb_write) begin
            q0      <= (q_count == 3'd1) ? next_reg : q1;
            q1      <= (q_count == 3'd2) ? next_reg : q2;
            q2      <= (q_count == 3'd3) ? next_reg : q3;
            q3      <= next_reg;
            q_count <= q_count;
          end else begin
            q0      <= q1;
            q1      <= q2;
            q2      <= q3;
            q_count <= q_count - 3'd1;
          end
        end else if (wb_write) begin
          cdc_data   <= next_reg;
          req_toggle <= ~req_toggle;
        end
      end else if (wb_write) begin
        if (q_count == 3'd0) begin
          q0      <= next_reg;
          q_count <= 3'd1;
        end else if (q_count == 3'd1) begin
          q1      <= next_reg;
          q_count <= 3'd2;
        end else if (q_count == 3'd2) begin
          q2      <= next_reg;
          q_count <= 3'd3;
        end else if (q_count == 3'd3) begin
          q3      <= next_reg;
          q_count <= 3'd4;
        end else begin
          q3      <= next_reg;
        end
      end
    end
  end

  always @(posedge user_clk) begin
    req_sync1 <= req_toggle;
    req_sync2 <= req_sync1;

    if (req_sync2 != seen_toggle) begin
      user_data_out_reg <= cdc_data;
      seen_toggle       <= req_sync2;
    end
  end
endmodule
