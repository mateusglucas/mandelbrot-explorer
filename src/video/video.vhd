-- Video readout for a RES_H x RES_V frame buffer shown as 640x480
-- (each FB pixel/line repeated 2x). Drives memory read ports and
-- emits RGB + sync aligned with palette latency.
--
-- Pipeline (pclk):
--   0: vga_sync (x,y,de,hs,vs)
--   1: rd_row/rd_col registered
--   2-3: external calc_addr (offset, then flat address)
--   4: memory returns rd_data
--   5: palette RGB; sync delayed to match

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

ENTITY video IS
	GENERIC (
		res_h  : natural := 320;
		res_v  : natural := 240;
		w_data : natural := 8;
		-- VGA timing (defaults = 640x480@60); override in TB for a tiny frame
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
		clk : IN    std_logic;
		rst : IN    std_logic;
		-- when hold=1, release the BSRAM read port (frame dump)
		hold    : IN    std_logic;
		-- framebuffer coordinates; an external calc_addr maps them to a flat address
		rd_en   : OUT   std_logic;
		rd_row  : OUT   unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
		rd_col  : OUT   unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
		rd_data : IN    std_logic_vector(w_data - 1 DOWNTO 0);
		-- display
		rgb    : OUT   std_logic_vector(23 DOWNTO 0);
		h_sync : OUT   std_logic;
		v_sync : OUT   std_logic;
		de     : OUT   std_logic
	);
END ENTITY video;

ARCHITECTURE structural OF video IS

	SIGNAL px, py : unsigned(9 DOWNTO 0);
	SIGNAL de0    : std_logic;
	SIGNAL hs0    : std_logic;
	SIGNAL vs0    : std_logic;
	-- 5 flops: row/col register + 2 of calc_addr + memory + palette
	SIGNAL de_d : std_logic_vector(4 DOWNTO 0);
	SIGNAL hs_d : std_logic_vector(4 DOWNTO 0);
	SIGNAL vs_d : std_logic_vector(4 DOWNTO 0);

	SIGNAL fb_x  : unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
	SIGNAL fb_y  : unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
	SIGNAL iter8 : std_logic_vector(7 DOWNTO 0);

BEGIN

	SYNC : ENTITY work.vga_sync
		GENERIC MAP (
			h_visible => h_visible,
			h_fporch  => h_fporch,
			h_sync_w  => h_sync_w,
			h_bporch  => h_bporch,
			v_visible => v_visible,
			v_fporch  => v_fporch,
			v_sync_w  => v_sync_w,
			v_bporch  => v_bporch
		)
		PORT MAP (
			clk         => clk,
			rst         => rst,
			v_sync      => vs0,
			h_sync      => hs0,
			active_area => de0,
			x           => px,
			y           => py
		);

	-- 2x pixel and line repeat: screen (px,py) → FB (px/2, py/2)
	fb_x <= resize(px(9 DOWNTO 1), fb_x'LENGTH);
	fb_y <= resize(py(9 DOWNTO 1), fb_y'LENGTH);

	PROCESS (clk) IS
	BEGIN

		IF RISING_EDGE(clk) THEN
			IF (rst = '1') THEN
				rd_en  <= '0';
				rd_row <= (OTHERS => '0');
				rd_col <= (OTHERS => '0');
				de_d   <= (OTHERS => '0');
				hs_d   <= (OTHERS => '1');
				vs_d   <= (OTHERS => '1');
			ELSE
				rd_en  <= NOT hold;
				rd_row <= fb_y;
				rd_col <= fb_x;
				de_d   <= de_d(3 DOWNTO 0) & de0;
				hs_d   <= hs_d(3 DOWNTO 0) & hs0;
				vs_d   <= vs_d(3 DOWNTO 0) & vs0;
			END IF;
		END IF;

	END PROCESS;

	-- zero-extend / truncate stored data to 8-bit iter for palette
	iter8 <= STD_LOGIC_VECTOR(resize(UNSIGNED(rd_data), 8));

	PAL : ENTITY work.palette
		PORT MAP (
			clk  => clk,
			iter => iter8,
			rgb  => rgb
		);

	h_sync <= hs_d(4);
	v_sync <= vs_d(4);
	de     <= de_d(4);

END ARCHITECTURE structural;
