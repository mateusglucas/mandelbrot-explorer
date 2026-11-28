// Verilog top so Gowin P&R sees magic O_sdram_* / IO_sdram_dq for embedded SDRAM.
module top (
	input  wire        clk_27,
	input  wire        uart_rx,
	output wire [5:0]  led,
	output wire        tmds_clk_p,
	output wire        tmds_clk_n,
	output wire [2:0]  tmds_d_p,
	output wire [2:0]  tmds_d_n,
	output wire        O_sdram_clk,
	output wire        O_sdram_cke,
	output wire        O_sdram_cs_n,
	output wire        O_sdram_cas_n,
	output wire        O_sdram_ras_n,
	output wire        O_sdram_wen_n,
	output wire [3:0]  O_sdram_dqm,
	output wire [10:0] O_sdram_addr,
	output wire [1:0]  O_sdram_ba,
	inout  wire [31:0] IO_sdram_dq
);

	main u_main (
		.clk_27(clk_27),
		.uart_rx(uart_rx),
		.led(led),
		.tmds_clk_p(tmds_clk_p),
		.tmds_clk_n(tmds_clk_n),
		.tmds_d_p(tmds_d_p),
		.tmds_d_n(tmds_d_n),
		.o_sdram_clk(O_sdram_clk),
		.o_sdram_cke(O_sdram_cke),
		.o_sdram_cs_n(O_sdram_cs_n),
		.o_sdram_cas_n(O_sdram_cas_n),
		.o_sdram_ras_n(O_sdram_ras_n),
		.o_sdram_wen_n(O_sdram_wen_n),
		.o_sdram_dqm(O_sdram_dqm),
		.o_sdram_addr(O_sdram_addr),
		.o_sdram_ba(O_sdram_ba),
		.io_sdram_dq(IO_sdram_dq)
	);

endmodule
