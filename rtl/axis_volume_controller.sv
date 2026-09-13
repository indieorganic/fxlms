`timescale 1ns / 1ps
// Ported from Digilent's Pmod-I2S2 Arty-A7-100 reference design
// (Pmod-I2S2/arty-a7-100/proj/proj/.../hdl/axis_volume_controller.v, by
// Arthur Brown). The original drives the multiplier from board switches
// (`sw`); here it is driven from an AXI-Lite register instead
// (axi_control_regs.sv's LOOPBACK_VOLUME field, via fpga_top.sv) -- same
// width (VOL_WIDTH, tested only at 4 per the original's own warning) and
// the same 3-flop synchronizer into the `clk` (axis_clk) domain, since
// the register value is asynchronous to axis_clk just as board switches
// would be. Whenever a 2-word packet is received on the slave interface,
// it is multiplied by volume/2^VOL_WIDTH, then sent over the master
// interface. Reception on the slave interface is halted while processing
// and transfer take place.
module axis_volume_controller #(
    parameter VOL_WIDTH = 4, // WARNING: not tested with other values, per the original
    parameter DATA_WIDTH = 24
) (
    input wire clk,
    input wire [VOL_WIDTH-1:0] volume,

    //AXIS SLAVE INTERFACE
    input  wire [DATA_WIDTH-1:0] s_axis_data,
    input  wire s_axis_valid,
    output reg  s_axis_ready = 1'b1,
    input  wire s_axis_last,

    // AXIS MASTER INTERFACE
    output reg [DATA_WIDTH-1:0] m_axis_data = 1'b0,
    output reg m_axis_valid = 1'b0,
    input  wire m_axis_ready,
    output reg m_axis_last = 1'b0
);
    localparam MULTIPLIER_WIDTH = 24;
    reg [MULTIPLIER_WIDTH+DATA_WIDTH-1:0] data [1:0];

    reg [VOL_WIDTH-1:0] vol_sync_r [2:0];
    wire [VOL_WIDTH-1:0] vol_sync = vol_sync_r[2];
    reg [MULTIPLIER_WIDTH:0] multiplier = 'b0; // range of 0x00:0x10 for width=4

    wire m_select = m_axis_last;
    wire m_new_word = (m_axis_valid == 1'b1 && m_axis_ready == 1'b1) ? 1'b1 : 1'b0;
    wire m_new_packet = (m_new_word == 1'b1 && m_axis_last == 1'b1) ? 1'b1 : 1'b0;

    wire s_select = s_axis_last;
    wire s_new_word = (s_axis_valid == 1'b1 && s_axis_ready == 1'b1) ? 1'b1 : 1'b0;
    wire s_new_packet = (s_new_word == 1'b1 && s_axis_last == 1'b1) ? 1'b1 : 1'b0;
    reg s_new_packet_r = 1'b0;

    always@(posedge clk) begin
        vol_sync_r[2] <= vol_sync_r[1];
        vol_sync_r[1] <= vol_sync_r[0];
        vol_sync_r[0] <= volume;

        multiplier <= {vol_sync,{MULTIPLIER_WIDTH{1'b0}}} / {VOL_WIDTH{1'b1}};

        s_new_packet_r <= s_new_packet;
    end

    always@(posedge clk)
        if (s_new_word == 1'b1) // sign extend and register AXIS slave data
            data[s_select] <= {{MULTIPLIER_WIDTH{s_axis_data[DATA_WIDTH-1]}}, s_axis_data};
        else if (s_new_packet_r == 1'b1) begin
            data[0] <= $signed(data[0]) * multiplier; // core volume control algorithm, infers a DSP48 slice
            data[1] <= $signed(data[1]) * multiplier;
        end

    always@(posedge clk)
        if (s_new_packet_r == 1'b1)
            m_axis_valid <= 1'b1;
        else if (m_new_packet == 1'b1)
            m_axis_valid <= 1'b0;

    always@(posedge clk)
        if (m_new_packet == 1'b1)
            m_axis_last <= 1'b0;
        else if (m_new_word == 1'b1)
            m_axis_last <= 1'b1;

    always@(m_axis_valid, data[0], data[1], m_select)
        if (m_axis_valid == 1'b1)
            m_axis_data = data[m_select][MULTIPLIER_WIDTH+DATA_WIDTH-1:MULTIPLIER_WIDTH];
        else
            m_axis_data = 'b0;

    always@(posedge clk)
        if (s_new_packet == 1'b1)
            s_axis_ready <= 1'b0;
        else if (m_new_packet == 1'b1)
            s_axis_ready <= 1'b1;
endmodule
