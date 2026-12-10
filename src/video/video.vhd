-- Video wrapper: vga readout + hdmi_tx

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

ENTITY video IS
	GENERIC (
		res_h  : natural := 320;
		res_v  : natural := 240;
		w_data : natural := 8
	);
	PORT (
		pclk       : IN    std_logic;
		sclk       : IN    std_logic;
		rst        : IN    std_logic;
		rd_en      : OUT   std_logic;
		rd_row     : OUT   unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
		rd_col     : OUT   unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
		rd_data    : IN    std_logic_vector(w_data - 1 DOWNTO 0);
		tmds_clk_p : OUT   std_logic;
		tmds_clk_n : OUT   std_logic;
		tmds_d_p   : OUT   std_logic_vector(2 DOWNTO 0);
		tmds_d_n   : OUT   std_logic_vector(2 DOWNTO 0)
	);
END ENTITY video;

ARCHITECTURE structural OF video IS

	SIGNAL rgb    : std_logic_vector(23 DOWNTO 0);
	SIGNAL h_sync : std_logic;
	SIGNAL v_sync : std_logic;
	SIGNAL de     : std_logic;

BEGIN

	U_VGA : ENTITY work.vga
		GENERIC MAP (
			res_h  => res_h,
			res_v  => res_v,
			w_data => w_data
		)
		PORT MAP (
			clk     => pclk,
			rst     => rst,
			rd_en   => rd_en,
			rd_row  => rd_row,
			rd_col  => rd_col,
			rd_data => rd_data,
			rgb     => rgb,
			h_sync  => h_sync,
			v_sync  => v_sync,
			de      => de
		);

	U_HDMI : ENTITY work.hdmi_tx
		PORT MAP (
			pclk       => pclk,
			sclk       => sclk,
			rst        => rst,
			rgb        => rgb,
			de         => de,
			h_sync     => h_sync,
			v_sync     => v_sync,
			tmds_clk_p => tmds_clk_p,
			tmds_clk_n => tmds_clk_n,
			tmds_d_p   => tmds_d_p,
			tmds_d_n   => tmds_d_n
		);

END ARCHITECTURE structural;
