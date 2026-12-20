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

  /* Wishbone clock domain data value */
  reg [31:0] reg_buffer = INIT_VAL;
  /* Handshake signal from Wishbone to application indicating data is ready to be latched */
  reg register_ready = 1'b0;
  /* Handshake signal from application to Wishbone indicating data has been latched */
  reg register_done = 1'b0;

  assign wb_err_o = 1'b0;

  reg wb_ack_reg = 1'b0;
  assign wb_ack_o = wb_ack_reg;

  (* ASYNC_REG = "true" *) reg register_doneR = 1'b0;
  (* ASYNC_REG = "true" *) reg register_doneRR = 1'b0;

  (* ASYNC_REG = "true" *) reg register_readyR = 1'b0;
  (* ASYNC_REG = "true" *) reg register_readyRR = 1'b0;
  reg [31:0] user_data_out_reg = INIT_VAL;

  assign user_data_out = user_data_out_reg;

  // wbs_arbiter pulses CYC/STB for ONE clock and waits for ACK (Jasper
  // TIMEOUT=1024). Remember that request even if the master drops STB.
  // One outstanding bus transaction, and one independent CDC mailbox.
  reg pending = 1'b0;
  reg [31:0] pending_data;
  reg reset_pending = 1'b0;
  wire request = wb_stb_i && wb_cyc_i && !wb_ack_reg;
  wire cdc_busy = register_ready || register_doneRR;
  wire launch = !wb_rst_i && !wb_ack_reg && !cdc_busy && !reset_pending &&
                (pending || (request && wb_we_i));
  wire read = request && !wb_we_i && !pending;

  assign wb_dat_o = wb_ack_reg ? (reset_pending ? INIT_VAL : reg_buffer) : 32'b0;

  always @(posedge wb_clk_i) begin
    register_doneR  <= register_done;
    register_doneRR <= register_doneR;
    wb_ack_reg <= !wb_rst_i && (read || launch);
    if (register_doneRR)
      register_ready <= 1'b0;

    // A bus reset cancels unacknowledged requests. Let a prior ACKed word
    // drain, then restore INIT_VAL through the same handshake. There is no
    // independent user reset pin. Never reset the bundled data mid-transfer.
    if (wb_rst_i) begin
      pending <= 1'b0;
      reset_pending <= (reg_buffer != INIT_VAL);
    end else begin
      if (reset_pending && !cdc_busy) begin
        reset_pending <= 1'b0;
        reg_buffer <= INIT_VAL;
        register_ready <= 1'b1;
      end
      if (launch) begin
        pending <= 1'b0;
        reg_buffer <= pending ? pending_data : wb_dat_i;
        register_ready <= 1'b1;
      end else if (request && wb_we_i && !pending) begin
        pending <= 1'b1;
        pending_data <= wb_dat_i;
      end
    end
  end

  always @(posedge user_clk) begin
    /* Clock domain crossing registering */
    register_readyR  <= register_ready;
    register_readyRR <= register_readyR;

    if (!register_readyRR) begin
      register_done <= 1'b0;
    end else begin
      register_done <= 1'b1;
      if (!register_done) begin
        user_data_out_reg <= reg_buffer;
      end
    end
  end
endmodule
