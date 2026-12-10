-- memory_offset: circular pixel offsets for X and Y
-- offset_x / offset_y step by DELTA_IDX pixels and wrap at the resolution.
-- A zoom pulse clears both offsets.

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

ENTITY memory_offset IS
	GENERIC (
		res_h     : natural := 320;
		res_v     : natural := 240;
		delta_idx : natural := 8
	);
	PORT (
		clk      : IN    std_logic;
		rst      : IN    std_logic;
		inc_x    : IN    std_logic;
		dec_x    : IN    std_logic;
		inc_y    : IN    std_logic;
		dec_y    : IN    std_logic;
		inc_zoom : IN    std_logic;
		dec_zoom : IN    std_logic;
		offset_x : OUT   unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
		offset_y : OUT   unsigned(bits_of(res_v - 1) - 1 DOWNTO 0)
	);
END ENTITY memory_offset;

ARCHITECTURE structural OF memory_offset IS

BEGIN

	U_OFF_X : ENTITY work.idx_offset
		GENERIC MAP (
			res       => res_h,
			delta_idx => delta_idx
		)
		PORT MAP (
			clk      => clk,
			rst      => rst,
			zoom_inc => inc_zoom,
			zoom_dec => dec_zoom,
			idx_inc  => inc_x,
			idx_dec  => dec_x,
			offset   => offset_x
		);

	U_OFF_Y : ENTITY work.idx_offset
		GENERIC MAP (
			res       => res_v,
			delta_idx => delta_idx
		)
		PORT MAP (
			clk      => clk,
			rst      => rst,
			zoom_inc => inc_zoom,
			zoom_dec => dec_zoom,
			idx_inc  => inc_y,
			idx_dec  => dec_y,
			offset   => offset_y
		);

END ARCHITECTURE structural;
