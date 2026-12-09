-- mandelbrot_core: fractal compute path with external FB write port
--   UART → navigator
--   scheduler → pixel_map → iterator → wr_* (sdram_fb / sim memory)
--
-- Control:
--   en/load gated by wr_ready and pending write
--   rst_compute = rst OR zoom (full frame); pan is a strip inside the scheduler
--   circular offset_x/offset_y stay on the write addresses from pixel_map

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
		w_data              : natural := 8;	-- store iter bits for palette
		delta_idx           : natural := 8;    -- pan step in pixels
		ratio               : signed;          -- coord units per pixel at zoom=0
		zoom_bits_per_stage : natural := 2     -- barrel slice width in idx_to_coord
	);
	PORT (
		clk : IN    std_logic;
		rst : IN    std_logic; -- global reset

		-- nav pulses (from UART / commands)
		inc_x       : IN    std_logic;
		dec_x       : IN    std_logic;
		inc_y       : IN    std_logic;
		dec_y       : IN    std_logic;
		inc_zoom    : IN    std_logic;
		dec_zoom    : IN    std_logic;

		-- high while a frame or a strip is being scanned
		sched_valid : OUT   std_logic;
		zoom_out    : OUT   unsigned(bits_of(zoom_max) - 1 DOWNTO 0);

		-- circular FB offsets (same domain as writes; video/line-fill applies them)
		offset_x : OUT   unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
		offset_y : OUT   unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);

		-- external framebuffer write port (sdram_fb)
		wr_ready : IN    std_logic;
		wr_en    : OUT   std_logic;
		wr_addr  : OUT   unsigned(bits_of(res_h * res_v - 1) - 1 DOWNTO 0);
		wr_data  : OUT   std_logic_vector(w_data - 1 DOWNTO 0)
	);
END ENTITY mandelbrot_core;

ARCHITECTURE structural OF mandelbrot_core IS

	CONSTANT w_zoom     : natural := bits_of(zoom_max);
	CONSTANT w_addr     : natural := bits_of(res_h * res_v - 1);
	CONSTANT w_iter     : natural := bits_of(max_iter);
	CONSTANT iter_shift : natural := maximum(0, integer(w_iter) - integer(w_data));
	CONSTANT w_row      : natural := bits_of(res_v - 1);
	CONSTANT w_col      : natural := bits_of(res_h - 1);

	SIGNAL rst_compute : std_logic;

	SIGNAL center_x : signed(k - 1 DOWNTO 0);
	SIGNAL center_y : signed(k - 1 DOWNTO 0);
	SIGNAL offset_x_i : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL offset_y_i : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL zoom     : unsigned(w_zoom - 1 DOWNTO 0);

	SIGNAL empty       : std_logic;
	SIGNAL en          : std_logic;
	SIGNAL sched_valid_i : std_logic;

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

	SIGNAL pending   : std_logic;
	SIGNAL pend_addr : unsigned(w_addr - 1 DOWNTO 0);
	SIGNAL pend_data : std_logic_vector(w_data - 1 DOWNTO 0);
	SIGNAL wr_en_i   : std_logic;

BEGIN

	-- zoom restarts a full frame; a pan is a strip inside the scheduler
	rst_compute <= rst OR inc_zoom OR dec_zoom;

	en   <= empty AND wr_ready AND (NOT pending);
	load <= empty AND valid_out AND wr_ready AND (NOT pending);

	offset_x    <= offset_x_i;
	offset_y    <= offset_y_i;
	sched_valid <= sched_valid_i;
	wr_en       <= wr_en_i;
	wr_addr     <= pend_addr;
	wr_data     <= pend_data;

	PROCESS (clk) IS
	BEGIN

		IF RISING_EDGE(clk) THEN
			IF (rst_compute = '1') THEN
				pending <= '0';
				wr_en_i <= '0';
			ELSE
				IF (done = '1' AND pending = '0') THEN
					pending   <= '1';
					pend_addr <= addr_out;
					pend_data <= STD_LOGIC_VECTOR(resize(shift_right(iter, iter_shift), w_data));
					wr_en_i   <= '1';
				ELSIF (pending = '1' AND wr_ready = '1') THEN
					-- accepted this cycle (FB latches on wr_en)
					pending <= '0';
					wr_en_i <= '0';
				ELSIF (pending = '1') THEN
					wr_en_i <= '1';
				ELSE
					wr_en_i <= '0';
				END IF;
			END IF;
		END IF;

	END PROCESS;

	U_NAV : ENTITY work.navigator
		GENERIC MAP (
			k           => k,
			res_h       => res_h,
			res_v       => res_v,
			zoom_max    => zoom_max,
			delta_idx   => delta_idx,
			ratio       => ratio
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
			offset_x => offset_x_i,
			offset_y => offset_y_i,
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
			valid => sched_valid_i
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
			clk           => clk,
			rst           => rst_compute,
			en            => en,
			valid_in      => sched_valid_i,
			row           => row,
			col           => col,
			center_x      => center_x,
			center_y      => center_y,
			offset_x      => offset_x_i,
			offset_y      => offset_y_i,
			zoom          => zoom,
			x             => x,
			y             => y,
			addr          => addr,
			valid_x       => OPEN,
			valid_y       => OPEN,
			valid_addr    => OPEN,
			valid_out     => valid_out
		);

	-- pending=1 means the finished pixel is not in SDRAM yet; freeze the pipe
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
			hold     => pending,
			x_c      => x,
			y_c      => y,
			addr     => addr,
			done     => done,
			iter     => iter,
			addr_out => addr_out,
			empty    => empty
		);

END ARCHITECTURE structural;
