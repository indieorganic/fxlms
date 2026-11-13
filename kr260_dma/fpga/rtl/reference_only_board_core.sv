`timescale 1ns/1ps
// REF1 board adapter. Header upload at1003 contains {0,ramp_q16[16:0],frac[5:0]}.
// Header and following256 words are accepted only as an explicit load session.
// Coefficients are read from the actual controller memory, never a shadow bank.
module reference_only_board_core(
 input logic clk,rst_n,audio_enable,selected,
 input logic [2:0] mode,
 input logic load_word,
 input logic [9:0] address,read_address,
 input logic signed [23:0] data,reference_in,
 input logic sample_tick,transport_fault,
 output logic idle,loaded,result_valid,
 output logic signed [23:0] result,read_data,
 output logic [4:0] faults
);
 logic loading,adapter_fault;
 logic [5:0] fraction;
 logic [16:0] ramp_step;
 wire header=load_word && address==1003;
 wire valid_header=header && mode==3 && !audio_enable && !data[23];
 wire coef_we=load_word && loading && address<256;
 wire ready,busy,limited;
 wire [4:0] core_faults;
 wire signed [23:0] coef_read_data;
 always_ff @(posedge clk)begin
  if(!rst_n)begin loading<=0;adapter_fault<=0;fraction<=0;ramp_step<=0;end
  else begin
   if(header)begin
    if(!valid_header)adapter_fault<=1;
    loading<=valid_header;fraction<=data[5:0];ramp_step<=data[22:6];
   end
   if(load_word && loading)begin
    if(address>=256)adapter_fault<=1;
    if(address==255)loading<=0;
   end
   if(selected && sample_tick && !ready)adapter_fault<=1;
  end
 end
 reference_only_fir_core #(.TAPS(256)) core(
  .clk,.rst_n,.load_begin(valid_header),.coef_we,.coef_addr(address[7:0]),.coef_data(data),
  .coef_read_addr(read_address[7:0]),.coef_read_data,
  .cfg_fraction(data[5:0]),.cfg_ramp_step(data[22:6]),.cfg_limit(24'd65536),.cfg_guard(24'd58982),
  .sample_valid(sample_tick && selected),.sample_ready(ready),.reference_in,
  .transport_fault(transport_fault && selected),.stop(adapter_fault),
  .command_out(result),.command_valid(result_valid),.limited,.loaded,.busy,.faults(core_faults)
 );
 assign faults=core_faults | {1'b0,adapter_fault,3'b0};
 assign idle=!busy;
 always_comb begin
  case(read_address)
   840:read_data={19'b0,faults};
   841:read_data={20'b0,loading,busy,ready,loaded};
   842:read_data={18'b0,fraction};
   843:read_data={7'b0,ramp_step};
   default:read_data=read_address<256?coef_read_data:24'd0;
  endcase
 end
endmodule
