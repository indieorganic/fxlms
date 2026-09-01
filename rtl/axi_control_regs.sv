`timescale 1ns/1ps

// Standalone AXI4-Lite control register bank.
//
// Base address is decoded by the PS/PL SmartConnect. Register offsets are:
//   0x00 SCRATCH   read/write, reset value 0
//   0x04 VERSION   read-only, 0x46584c31 ("FXL1")
//   0x08 DMA_RESET read/write bit 0, active high
//   0x0c REPLAY_ENABLE read/write bit 0
//   0x10 REPLAY_STATUS read-only: bit 0 busy, bit 1 sample accepted
//   0x14 COEF_ADDR write: set the shat load-address counter, read: current value
//   0x18 COEF_DATA write: commit shat[COEF_ADDR] = data[23:0], then COEF_ADDR++
//   0x1c DPLANT_COEF_ADDR write: set the digital-plant (secondary-path
//        model) s_test load-address counter, read: current value
//   0x20 DPLANT_COEF_DATA write: commit s_test[DPLANT_COEF_ADDR] =
//        data[23:0], then DPLANT_COEF_ADDR++
//   0x24 MODE read/write bit 0: 0 = Phase 3 replay path, 1 = Phase 4
//        digital closed-loop path (selects which wrapper's stream is
//        connected to the shared DMA in fpga_top)
module axi_control_regs #(
  parameter int unsigned AXI_ADDR_WIDTH = 40,
  parameter int unsigned COEF_ADDR_WIDTH = 10,
  parameter logic [31:0] VERSION_VALUE = 32'h4658_4c31
) (
  input  logic                      s_axi_aclk,
  input  logic                      s_axi_aresetn,
  input  logic [AXI_ADDR_WIDTH-1:0] s_axi_awaddr,
  input  logic [2:0]                s_axi_awprot,
  input  logic                      s_axi_awvalid,
  output logic                      s_axi_awready,
  input  logic [31:0]               s_axi_wdata,
  input  logic [3:0]                s_axi_wstrb,
  input  logic                      s_axi_wvalid,
  output logic                      s_axi_wready,
  output logic [1:0]                s_axi_bresp,
  output logic                      s_axi_bvalid,
  input  logic                      s_axi_bready,
  input  logic [AXI_ADDR_WIDTH-1:0] s_axi_araddr,
  input  logic [2:0]                s_axi_arprot,
  input  logic                      s_axi_arvalid,
  output logic                      s_axi_arready,
  output logic [31:0]               s_axi_rdata,
  output logic [1:0]                s_axi_rresp,
  output logic                      s_axi_rvalid,
  input  logic                      s_axi_rready,
  output logic [31:0]               scratch,
  output logic                      dma_sw_reset,
  output logic                      replay_enable,
  input logic                       replay_busy,
  input logic                       replay_sample_valid,
  output logic                      coef_load,
  output logic [COEF_ADDR_WIDTH-1:0] coef_load_addr,
  output logic signed [23:0]        coef_load_data,
  output logic                      dplant_coef_load,
  output logic [COEF_ADDR_WIDTH-1:0] dplant_coef_load_addr,
  output logic signed [23:0]        dplant_coef_load_data,
  output logic                      mode
);

  logic [COEF_ADDR_WIDTH-1:0] coef_addr_q;
  logic [COEF_ADDR_WIDTH-1:0] dplant_coef_addr_q;

  logic [AXI_ADDR_WIDTH-1:0] awaddr_q;
  logic [31:0]               wdata_q;
  logic [3:0]                wstrb_q;
  logic                      aw_pending;
  logic                      w_pending;

  wire aw_take = s_axi_awvalid && s_axi_awready;
  wire w_take  = s_axi_wvalid  && s_axi_wready;
  wire write_complete = !s_axi_bvalid &&
                        (aw_pending || aw_take) &&
                        (w_pending  || w_take);
  wire [AXI_ADDR_WIDTH-1:0] write_addr = aw_pending ? awaddr_q : s_axi_awaddr;
  wire [31:0] write_data = w_pending ? wdata_q : s_axi_wdata;
  wire [3:0]  write_strb = w_pending ? wstrb_q : s_axi_wstrb;

  assign s_axi_awready = !aw_pending && !s_axi_bvalid;
  assign s_axi_wready  = !w_pending  && !s_axi_bvalid;
  assign s_axi_bresp   = 2'b00;
  assign s_axi_arready = !s_axi_rvalid;
  assign s_axi_rresp   = 2'b00;

  // AWPROT and ARPROT are intentionally unused: all registers are accessible
  // through the memory permissions selected by the PS MMU mapping.
  wire unused_prot = ^{s_axi_awprot, s_axi_arprot};

  always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
    if (!s_axi_aresetn) begin
      awaddr_q     <= '0;
      wdata_q      <= '0;
      wstrb_q      <= '0;
      aw_pending   <= 1'b0;
      w_pending    <= 1'b0;
      s_axi_bvalid <= 1'b0;
      scratch      <= '0;
      dma_sw_reset <= 1'b0;
      replay_enable <= 1'b0;
      coef_addr_q    <= '0;
      coef_load      <= 1'b0;
      coef_load_addr <= '0;
      coef_load_data <= '0;
      dplant_coef_addr_q    <= '0;
      dplant_coef_load      <= 1'b0;
      dplant_coef_load_addr <= '0;
      dplant_coef_load_data <= '0;
      mode <= 1'b0;
    end else begin
      coef_load <= 1'b0;
      dplant_coef_load <= 1'b0;

      if (aw_take) begin
        awaddr_q   <= s_axi_awaddr;
        aw_pending <= 1'b1;
      end
      if (w_take) begin
        wdata_q   <= s_axi_wdata;
        wstrb_q   <= s_axi_wstrb;
        w_pending <= 1'b1;
      end

      if (write_complete) begin
        aw_pending   <= 1'b0;
        w_pending    <= 1'b0;
        s_axi_bvalid <= 1'b1;
        case (write_addr[5:2])
          4'h0: begin
            for (int byte_index = 0; byte_index < 4; byte_index++)
              if (write_strb[byte_index])
                scratch[byte_index*8 +: 8] <= write_data[byte_index*8 +: 8];
          end
          4'h2: if (write_strb[0]) dma_sw_reset <= write_data[0];
          4'h3: if (write_strb[0]) replay_enable <= write_data[0];
          4'h5: coef_addr_q <= write_data[COEF_ADDR_WIDTH-1:0];
          4'h6: begin
            coef_load_addr <= coef_addr_q;
            coef_load_data <= write_data[23:0];
            coef_load      <= 1'b1;
            coef_addr_q    <= coef_addr_q + 1'b1;
          end
          4'h7: dplant_coef_addr_q <= write_data[COEF_ADDR_WIDTH-1:0];
          4'h8: begin
            dplant_coef_load_addr <= dplant_coef_addr_q;
            dplant_coef_load_data <= write_data[23:0];
            dplant_coef_load      <= 1'b1;
            dplant_coef_addr_q    <= dplant_coef_addr_q + 1'b1;
          end
          4'h9: if (write_strb[0]) mode <= write_data[0];
          default: ;
        endcase
      end else if (s_axi_bvalid && s_axi_bready) begin
        s_axi_bvalid <= 1'b0;
      end
    end
  end

  always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
    if (!s_axi_aresetn) begin
      s_axi_rdata  <= '0;
      s_axi_rvalid <= 1'b0;
    end else begin
      if (s_axi_arvalid && s_axi_arready) begin
        case (s_axi_araddr[5:2])
          4'h0: s_axi_rdata <= scratch;
          4'h1: s_axi_rdata <= VERSION_VALUE;
          4'h2: s_axi_rdata <= {31'b0, dma_sw_reset};
          4'h3: s_axi_rdata <= {31'b0, replay_enable};
          4'h4: s_axi_rdata <= {30'b0, replay_sample_valid, replay_busy};
          4'h5: s_axi_rdata <= {{(32-COEF_ADDR_WIDTH){1'b0}}, coef_addr_q};
          4'h7: s_axi_rdata <= {{(32-COEF_ADDR_WIDTH){1'b0}}, dplant_coef_addr_q};
          4'h9: s_axi_rdata <= {31'b0, mode};
          default: s_axi_rdata <= 32'b0;
        endcase
        s_axi_rvalid <= 1'b1;
      end else if (s_axi_rvalid && s_axi_rready) begin
        s_axi_rvalid <= 1'b0;
      end
    end
  end

endmodule
