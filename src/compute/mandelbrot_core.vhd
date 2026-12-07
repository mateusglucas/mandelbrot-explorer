-- mandelbrot_core: fractal compute path
--   UART → navigator
--   scheduler → pixel_map → iterator → memory
--   video/dump share the memory read port (clk_rd); dump_active stalls compute
--
-- Control:
--   en(scheduler, pixel_map) = empty AND NOT dump_active
--   load = empty AND valid_out AND NOT dump_active
--   rst_compute = rst OR inc_zoom OR dec_zoom (full frame)
--   pan pulses go to the scheduler, which recomputes one strip
--   navigator / memory write side: rst only
--   wr_en = done AND NOT dump_active

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

ENTITY mandelbrot_core IS
	GENERIC (
		k                   : natural := 36;
		i                   : natural := 4;
		res_h               : natural := 320;
		res_v               : natural := 240;
		max_iter            : natural := 255;
		zoom_max            : natural := 31;
		w_data              : natural := 8; -- store iter bits for palette
		delta_idx           : natural := 8; -- pan step in pixels
		ratio               : signed;       -- coord units per pixel at zoom=0
		zoom_bits_per_stage : natural := 2  -- barrel slice width in idx_to_coord
	);
	PORT (
		clk : IN    std_logic;
		rst : IN    std_logic; -- global reset

		-- nav pulses (from UART / commands)
		inc_x    : IN    std_logic;
		dec_x    : IN    std_logic;
		inc_y    : IN    std_logic;
		dec_y    : IN    std_logic;
		inc_zoom : IN    std_logic;
		dec_zoom : IN    std_logic;

		-- high while a frame or a strip is being scanned
		sched_valid : OUT   std_logic;
		zoom_out    : OUT   unsigned(bits_of(zoom_max) - 1 DOWNTO 0);

		-- stall compute while UART dumps the framebuffer (clk domain)
		dump_active : IN    std_logic;

		-- memory read port (video). Row/col are in the clk_rd domain;
		-- offsets are synchronized across and applied by calc_addr.
		-- rd_raw selects the flat dump address instead, one-cycle BRAM.
		clk_rd      : IN    std_logic;
		rd_en       : IN    std_logic;
		rd_raw      : IN    std_logic;
		rd_addr_raw : IN    unsigned(bits_of(res_h * res_v - 1) - 1 DOWNTO 0);
		rd_row      : IN    unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
		rd_col      : IN    unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
		rd_data     : OUT   std_logic_vector(w_data - 1 DOWNTO 0)
	);
END ENTITY mandelbrot_core;

ARCHITECTURE structural OF mandelbrot_core IS

	CONSTANT w_zoom   : natural := bits_of(zoom_max);
	CONSTANT w_addr   : natural := bits_of(res_h * res_v - 1);
	CONSTANT w_iter   : natural := bits_of(max_iter);
	CONSTANT mem_size : natural := res_h * res_v;
	CONSTANT w_row    : natural := bits_of(res_v - 1);
	CONSTANT w_col    : natural := bits_of(res_h - 1);

	SIGNAL rst_compute : std_logic;

	SIGNAL center_x : signed(k - 1 DOWNTO 0);
	SIGNAL center_y : signed(k - 1 DOWNTO 0);
	SIGNAL offset_x : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL offset_y : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL zoom     : unsigned(w_zoom - 1 DOWNTO 0);

	CONSTANT w_off : natural := w_col + w_row;

	SIGNAL off_src    : unsigned(w_off - 1 DOWNTO 0);
	SIGNAL cdc1       : unsigned(w_off - 1 DOWNTO 0);
	SIGNAL cdc2       : unsigned(w_off - 1 DOWNTO 0);
	SIGNAL cdc3       : unsigned(w_off - 1 DOWNTO 0);
	SIGNAL off_stable : unsigned(w_off - 1 DOWNTO 0);
	SIGNAL off_x_rd   : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL off_y_rd   : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL rd_addr     : unsigned(w_addr - 1 DOWNTO 0);
	SIGNAL mem_rd_addr : unsigned(w_addr - 1 DOWNTO 0);
	SIGNAL rst_rd     : std_logic_vector(1 DOWNTO 0);

	SIGNAL empty : std_logic;
	SIGNAL en    : std_logic;

	SIGNAL row : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL col : unsigned(w_col - 1 DOWNTO 0);

	SIGNAL x         : signed(k - 1 DOWNTO 0);
	SIGNAL y         : signed(k - 1 DOWNTO 0);
	SIGNAL addr      : unsigned(w_addr - 1 DOWNTO 0);
	SIGNAL valid_out : std_logic;

	SIGNAL load     : std_logic;
	SIGNAL done     : std_logic;
	SIGNAL iter     : unsigned(w_iter - 1 DOWNTO 0);
	SIGNAL addr_out : unsigned(w_addr - 1 DOWNTO 0);

	SIGNAL wr_data : std_logic_vector(w_data - 1 DOWNTO 0);
	SIGNAL wr_en   : std_logic;

BEGIN

	-- zoom restarts a full frame; a pan is a strip inside the scheduler
	rst_compute <= rst OR inc_zoom OR dec_zoom;

	en    <= empty AND (NOT dump_active);
	load  <= empty AND valid_out AND (NOT dump_active);
	wr_en <= done AND (NOT dump_active);

	-- store low W_DATA bits of iter (palette expects raw count)
	wr_data <= std_logic_vector(resize(iter, w_data));

	U_NAV : ENTITY work.navigator
		GENERIC MAP (
			k         => k,
			res_h     => res_h,
			res_v     => res_v,
			zoom_max  => zoom_max,
			delta_idx => delta_idx,
			ratio     => ratio
		)
		PORT MAP (
			clk      => clk,
			rst      => rst,
			inc_x    => inc_x,
			dec_x    => dec_x,
			inc_y    => inc_y,
			dec_y    => dec_y,
			inc_zoom => inc_zoom,
			dec_zoom => dec_zoom,
			center_x => center_x,
			center_y => center_y,
			offset_x => offset_x,
			offset_y => offset_y,
			zoom     => zoom
		);

	zoom_out <= zoom;

	U_SCHED : ENTITY work.scheduler
		GENERIC MAP (
			res_h     => res_h,
			res_v     => res_v,
			delta_idx => delta_idx
		)
		PORT MAP (
			clk   => clk,
			rst   => rst_compute,
			inc_x => inc_x,
			dec_x => dec_x,
			inc_y => inc_y,
			dec_y => dec_y,
			en    => en,
			row   => row,
			col   => col,
			valid => sched_valid
		);

	U_MAP : ENTITY work.pixel_map
		GENERIC MAP (
			k                   => k,
			res_h               => res_h,
			res_v               => res_v,
			w_zoom              => W_ZOOM,
			zoom_bits_per_stage => zoom_bits_per_stage,
			ratio               => ratio
		)
		PORT MAP (
			clk        => clk,
			rst        => rst_compute,
			en         => en,
			valid_in   => sched_valid,
			row        => row,
			col        => col,
			center_x   => center_x,
			center_y   => center_y,
			offset_x   => offset_x,
			offset_y   => offset_y,
			zoom       => zoom,
			x          => x,
			y          => y,
			addr       => addr,
			valid_x    => OPEN,
			valid_y    => OPEN,
			valid_addr => OPEN,
			valid_out  => valid_out
		);

	U_ITER : ENTITY work.iterator
		GENERIC MAP (
			k        => k,
			i        => i,
			max_iter => max_iter,
			w_addr   => W_ADDR
		)
		PORT MAP (
			clk      => clk,
			rst      => rst_compute,
			load     => load,
			x_c      => x,
			y_c      => y,
			addr     => addr,
			done     => done,
			iter     => iter,
			addr_out => addr_out,
			empty    => empty
		);

	-- offsets move on clk; the read address is consumed on clk_rd.
	-- Keep a sample only when two consecutive copies agree, and apply it
	-- when the scan returns to (0,0), so one frame never mixes two offsets.
	off_src <= offset_y & offset_x;

	PROCESS (clk_rd, rst) IS
	BEGIN

		IF (rst = '1') THEN
			rst_rd <= "11";
		ELSIF RISING_EDGE(clk_rd) THEN
			rst_rd <= rst_rd(0) & '0';
		END IF;

	END PROCESS;

	PROCESS (clk_rd) IS
	BEGIN

		IF RISING_EDGE(clk_rd) THEN
			IF (rst_rd(1) = '1') THEN
				cdc1       <= (OTHERS => '0');
				cdc2       <= (OTHERS => '0');
				cdc3       <= (OTHERS => '0');
				off_stable <= (OTHERS => '0');
				off_x_rd   <= (OTHERS => '0');
				off_y_rd   <= (OTHERS => '0');
			ELSE
				cdc1 <= off_src;
				cdc2 <= cdc1;
				cdc3 <= cdc2;

				IF (cdc2 = cdc3) THEN
					off_stable <= cdc2;
				END IF;

				IF ((rd_row = 0) AND (rd_col = 0)) THEN
					off_x_rd <= off_stable(w_col - 1 DOWNTO 0);
					off_y_rd <= off_stable(w_off - 1 DOWNTO w_col);
				END IF;
			END IF;
		END IF;

	END PROCESS;

	U_RD_ADDR : ENTITY work.calc_addr
		GENERIC MAP (
			res_h => res_h,
			res_v => res_v
		)
		PORT MAP (
			clk        => clk_rd,
			rst        => rst_rd(1),
			en         => rd_en AND (NOT rd_raw),
			valid_in   => rd_en AND (NOT rd_raw),
			row        => rd_row,
			col        => rd_col,
			offset_row => off_y_rd,
			offset_col => off_x_rd,
			addr       => rd_addr,
			valid_out  => OPEN
		);

	mem_rd_addr <= rd_addr WHEN rd_raw = '0' ELSE rd_addr_raw;

	U_MEM : ENTITY work.memory
		GENERIC MAP (
			w_data   => w_data,
			mem_size => MEM_SIZE
		)
		PORT MAP (
			clk_wr  => clk,
			wr_en   => wr_en,
			wr_addr => addr_out,
			wr_data => wr_data,
			clk_rd  => clk_rd,
			rd_en   => rd_en,
			rd_addr => mem_rd_addr,
			rd_data => rd_data
		);

END ARCHITECTURE structural;
