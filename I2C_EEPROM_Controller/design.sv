`timescale 1ns/1ps
// FSM-based I2C master for a 24Cxx-style EEPROM with an 8-bit word address.
// Supports byte write and random read. Each SCL period is 4*CLK_DIV clocks.
module i2c_eeprom_ctrl #(
  parameter int       CLK_DIV  = 4,
  parameter bit [6:0] DEV_ADDR = 7'h50
)(
  input  logic       clk,
  input  logic       rst_n,
  input  logic       start,
  input  logic       rw,          // 0 = write, 1 = read
  input  logic [7:0] mem_addr,
  input  logic [7:0] wdata,
  output logic [7:0] rdata,
  output logic       busy,
  output logic       done,
  output logic       ack_error,
  output logic       scl,
  inout  wire        sda          // open drain, needs pull-up
);
  typedef enum logic [2:0] {IDLE, START, SEND, GET_ACK, RECV, SEND_NACK, STOP} state_t;
  typedef enum logic [1:0] {DEV_W, WORD_ADDR, DATA, DEV_R} stage_t;

  state_t      state;
  stage_t      stage;
  logic [15:0] div;
  logic [1:0]  phase;
  logic [2:0]  bitn;
  logic [7:0]  shift, addr_q, wdata_q;
  logic        rw_q, nack, sda_low;

  wire tick = (div == CLK_DIV - 1);

  assign sda  = sda_low ? 1'b0 : 1'bz;
  assign busy = (state != IDLE);

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state <= IDLE; stage <= DEV_W; div <= 0; phase <= 0; bitn <= 0;
      shift <= 0; addr_q <= 0; wdata_q <= 0; rw_q <= 0; nack <= 0;
      sda_low <= 0; scl <= 1; rdata <= 0; done <= 0; ack_error <= 0;
    end else begin
      done <= 0;
      if (state == IDLE) begin
        div <= 0; phase <= 0;
        if (start) begin
          rw_q <= rw; addr_q <= mem_addr; wdata_q <= wdata;
          ack_error <= 0; stage <= DEV_W; state <= START;
        end
      end else if (!tick) begin
        div <= div + 1;
      end else begin
        div   <= 0;
        phase <= phase + 1;
        case (state)
          START: case (phase)                 // also used for repeated START
            0: sda_low <= 0;
            1: scl <= 1;
            2: sda_low <= 1;                  // SDA falls while SCL is high
            3: begin
              scl   <= 0;
              shift <= {DEV_ADDR, stage == DEV_R};
              bitn  <= 7;
              state <= SEND;
            end
          endcase

          SEND: case (phase)
            0: sda_low <= ~shift[bitn];
            1: scl <= 1;
            3: begin
              scl <= 0;
              if (bitn == 0) state <= GET_ACK;
              else           bitn  <= bitn - 1;
            end
            default: ;
          endcase

          GET_ACK: case (phase)
            0: sda_low <= 0;                  // release SDA for the slave
            1: scl <= 1;
            2: nack <= (sda !== 1'b0);
            3: begin
              scl  <= 0;
              bitn <= 7;
              if (nack) begin
                ack_error <= 1;
                state     <= STOP;
              end else case (stage)
                DEV_W: begin stage <= WORD_ADDR; shift <= addr_q; state <= SEND; end
                WORD_ADDR:
                  if (rw_q) begin stage <= DEV_R; state <= START; end
                  else      begin stage <= DATA; shift <= wdata_q; state <= SEND; end
                DATA:  state <= STOP;
                DEV_R: state <= RECV;
              endcase
            end
          endcase

          RECV: case (phase)
            0: sda_low <= 0;
            1: scl <= 1;
            2: shift <= {shift[6:0], sda};
            3: begin
              scl <= 0;
              if (bitn == 0) begin rdata <= shift; state <= SEND_NACK; end
              else bitn <= bitn - 1;
            end
          endcase

          SEND_NACK: case (phase)             // single-byte read ends with NACK
            0: sda_low <= 0;
            1: scl <= 1;
            3: begin scl <= 0; state <= STOP; end
            default: ;
          endcase

          STOP: case (phase)
            0: sda_low <= 1;
            1: scl <= 1;
            2: sda_low <= 0;                  // SDA rises while SCL is high
            3: begin done <= 1; state <= IDLE; end
          endcase

          default: state <= IDLE;
        endcase
      end
    end
  end
endmodule
