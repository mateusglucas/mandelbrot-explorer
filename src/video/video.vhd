-- Video: FB_H x FB_V shown 1:1 as 640x480 (fb must match visible size).
-- Emits rd_col/rd_row for the current pixel and req_row for line prefetch.

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

ENTITY video IS
	GENERIC (
		fb_h      : natural := 640;
		fb_v      : natural := 480;
		w_data    : natural := 8;
		h_visible : natural := 640;
		h_fporch  : natural := 16;
		h_sync_w  : natural := 96;
		h_bporch  : natural := 48;
		v_visible : natural := 480;
		v_fporch  : natural := 10;
		v_sync_w  : natural := 2;
		v_bporch  : natural := 33
	);
	PORT (
		clk     : IN    std_logic;
		rst     : IN    std_logic;
		rd_en   : OUT   std_logic;
		rd_col  : OUT   unsigned(bits_of(fb_h - 1) - 1 DOWNTO 0);
		rd_row  : OUT   unsigned(bits_of(fb_v - 1) - 1 DOWNTO 0);
		req_row : OUT   unsigned(bits_of(fb_v - 1) - 1 DOWNTO 0);
		rd_data : IN    std_logic_vector(w_data - 1 DOWNTO 0);
		rgb     : OUT   std_logic_vector(23 DOWNTO 0);
		h_sync  : OUT   std_logic;
		v_sync  : OUT   std_logic;
		de      : OUT   std_logic
	);
END ENTITY video;

ARCHITECTURE structural OF video IS

	CONSTANT w_col : natural := bits_of(fb_h - 1);
	CONSTANT w_row : natural := bits_of(fb_v - 1);

	SIGNAL px, py : unsigned(10 DOWNTO 0);
	SIGNAL de0, hs0, vs0 : std_logic;
	SIGNAL de_d, hs_d, vs_d : std_logic_vector(3 DOWNTO 0);
	SIGNAL col_i : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL row_i : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL req_i : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL iter8 : std_logic_vector(7 DOWNTO 0);

BEGIN

	SYNC : ENTITY work.vga_sync
		GENERIC MAP (
			h_visible => h_visible, h_fporch => h_fporch, h_sync_w => h_sync_w, h_bporch => h_bporch,
			v_visible => v_visible, v_fporch => v_fporch, v_sync_w => v_sync_w, v_bporch => v_bporch
		)
		PORT MAP (
			clk => clk, rst => rst,
			v_sync => vs0, h_sync => hs0, active_area => de0, x => px, y => py
		);

	col_i <= resize(px, w_col);
	row_i <= resize(py, w_row);
	req_i <= (OTHERS => '0') WHEN (py >= fb_v - 1) ELSE resize(py + 1, w_row);

	PROCESS (clk) IS
	BEGIN
		IF RISING_EDGE(clk) THEN
			IF (rst = '1') THEN
				rd_en   <= '0';
				rd_col  <= (OTHERS => '0');
				rd_row  <= (OTHERS => '0');
				req_row <= (OTHERS => '0');
				de_d    <= (OTHERS => '0');
				hs_d    <= (OTHERS => '1');
				vs_d    <= (OTHERS => '1');
			ELSE
				rd_en   <= '1';
				rd_col  <= col_i;
				rd_row  <= row_i;
				req_row <= req_i;
				de_d    <= de_d(2 DOWNTO 0) & de0;
				hs_d    <= hs_d(2 DOWNTO 0) & hs0;
				vs_d    <= vs_d(2 DOWNTO 0) & vs0;
			END IF;
		END IF;
	END PROCESS;

	iter8 <= STD_LOGIC_VECTOR(resize(UNSIGNED(rd_data), 8));

	PAL : ENTITY work.palette
		PORT MAP (clk => clk, iter => iter8, rgb => rgb);

	h_sync <= hs_d(3);
	v_sync <= vs_d(3);
	de     <= de_d(3);

END ARCHITECTURE structural;
