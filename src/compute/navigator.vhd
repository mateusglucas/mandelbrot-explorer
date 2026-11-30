-- navigator: pan X/Y + zoom counter + circular pixel offsets
-- Pan coordinate step is RATIO * DELTA_IDX, shared by both axes.
-- offset_x / offset_y step by DELTA_IDX pixels and wrap at the resolution.
-- A zoom pulse clears both offsets.
-- Exact pan reuse up to ZOOM_MAX requires RATIO * DELTA_IDX divisible by 2**ZOOM_MAX.

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

ENTITY navigator IS
	GENERIC (
		k           : natural := 36;
		res_h       : natural := 320;
		res_v       : natural := 240;
		zoom_max	: natural := 31;
		delta_idx   : natural := 8; -- pan step in pixels
		ratio       : signed        -- coord units per pixel at zoom=0
	);
	PORT (
		clk         : IN    std_logic;
		rst         : IN    std_logic;
		inc_x       : IN    std_logic;
		dec_x       : IN    std_logic;
		inc_y       : IN    std_logic;
		dec_y       : IN    std_logic;
		inc_zoom    : IN    std_logic;
		dec_zoom    : IN    std_logic;
		load        : IN    std_logic;
		center_x_in : IN    signed(k - 1 DOWNTO 0);
		center_y_in : IN    signed(k - 1 DOWNTO 0);
		zoom_in     : IN    unsigned(bits_of(zoom_max) - 1 DOWNTO 0);
		center_x    : OUT   signed(k - 1 DOWNTO 0);
		center_y    : OUT   signed(k - 1 DOWNTO 0);
		offset_x    : OUT   unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
		offset_y    : OUT   unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
		zoom        : OUT   unsigned(bits_of(zoom_max) - 1 DOWNTO 0)
	);
END ENTITY navigator;

ARCHITECTURE structural OF navigator IS

	CONSTANT w_zoom    : natural                         := bits_of(zoom_max);
	CONSTANT delta_c   : signed(k - 1 DOWNTO 0)          := resize(resize(ratio, k) * delta_idx, k);
	CONSTANT zoom_mask : unsigned(zoom_max - 1 DOWNTO 0) := (OTHERS => '1'); -- 2**zoom_max - 1

	SIGNAL zoom_i  : unsigned(w_zoom - 1 DOWNTO 0);
	SIGNAL rst_off : std_logic;

BEGIN

	-- a direct load is a new view, so the circular offsets go back to zero
	rst_off <= rst OR load;

	ASSERT (unsigned(delta_c) AND resize(zoom_mask, k)) = 0
		REPORT "ratio * delta_idx must be divisible by 2**zoom_max so a pan lands on existing pixels"
		SEVERITY failure;

	zoom <= zoom_i;

	U_ZOOM : ENTITY work.counter
		GENERIC MAP (
			max => zoom_max
		)
		PORT MAP (
			clk     => clk,
			rst     => rst,
			inc     => inc_zoom,
			dec     => dec_zoom,
			load	=> load,
			data	=> zoom_in,
			cnt     => zoom_i
		);

	U_PAN_X : ENTITY work.pan
		GENERIC MAP (
			k         => k,
			w_zoom	=> W_ZOOM,
			delta     => DELTA_C
		)
		PORT MAP (
			clk       => clk,
			rst       => rst,
			zoom      => zoom_i,
			inc       => inc_x,
			dec       => dec_x,
			load      => load,
			center_in => center_x_in,
			center    => center_x
		);

	U_PAN_Y : ENTITY work.pan
		GENERIC MAP (
			k         => k,
			w_zoom	=> W_ZOOM,
			delta     => DELTA_C
		)
		PORT MAP (
			clk       => clk,
			rst       => rst,
			zoom      => zoom_i,
			inc       => inc_y,
			dec       => dec_y,
			load      => load,
			center_in => center_y_in,
			center    => center_y
		);

	U_OFF_X : ENTITY work.idx_offset
		GENERIC MAP (
			res       => res_h,
			delta_idx => delta_idx
		)
		PORT MAP (
			clk      => clk,
			rst      => rst_off,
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
			rst      => rst_off,
			zoom_inc => inc_zoom,
			zoom_dec => dec_zoom,
			idx_inc  => inc_y,
			idx_dec  => dec_y,
			offset   => offset_y
		);

END ARCHITECTURE structural;
