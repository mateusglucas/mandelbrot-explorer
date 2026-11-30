-- mandelbrot_core: fractal compute path
--   UART → navigator
--   scheduler → pixel_map → iterator → memory
--   video reads memory (clk_rd domain)
--
-- Control:
--   en(scheduler, pixel_map) = empty
--   load = empty AND valid_out
--   rst_compute = rst OR any nav pulse (restarts scheduler, pixel_map, iterator)
--   full scan on reset or zoom, and on a pan whose frame is not yet in memory
--   a pan of a committed frame scans only the newly exposed strip
--   navigator / memory write side: rst_global only
--   wr_en = done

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
		inc_zoom	: IN    std_logic;
		dec_zoom	: IN    std_logic;

		-- replace the view in one cycle; the whole frame is recomputed
		load_view : IN    std_logic;
		view_x    : IN    signed(k - 1 DOWNTO 0);
		view_y    : IN    signed(k - 1 DOWNTO 0);
		view_zoom : IN    unsigned(bits_of(zoom_max) - 1 DOWNTO 0);

		zoom_out    : OUT   unsigned(bits_of(zoom_max) - 1 DOWNTO 0);
		frame_ready : OUT   std_logic; -- previous pass is fully in memory

		-- memory read port (video). Row/col are in the clk_rd domain;
		-- offsets are synchronized across and applied by calc_addr.
		clk_rd  : IN    std_logic;
		rd_en   : IN    std_logic;
		rd_row  : IN    unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
		rd_col  : IN    unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
		rd_data : OUT   std_logic_vector(w_data - 1 DOWNTO 0)
	);
END ENTITY mandelbrot_core;

ARCHITECTURE structural OF mandelbrot_core IS

	CONSTANT w_zoom   : natural := bits_of(zoom_max);
	CONSTANT w_addr   : natural := bits_of(res_h * res_v - 1);
	CONSTANT w_iter   : natural := bits_of(max_iter);
	CONSTANT mem_size : natural := res_h * res_v;
	CONSTANT w_row    : natural := bits_of(res_v - 1);
	CONSTANT w_col    : natural := bits_of(res_h - 1);
	-- pixel_map latency (idx_to_coord) plus the 4 iterator stages
	CONSTANT max_flight : natural := (w_zoom + zoom_bits_per_stage - 1) / zoom_bits_per_stage + 7;

	SIGNAL nav_pulse   : std_logic;
	SIGNAL zoom_pulse  : std_logic;
	SIGNAL rst_compute : std_logic;
	SIGNAL full_scan   : std_logic;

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
	SIGNAL rd_addr    : unsigned(w_addr - 1 DOWNTO 0);
	SIGNAL rst_rd     : std_logic_vector(1 DOWNTO 0);

	SIGNAL empty : std_logic;
	SIGNAL en    : std_logic;

	SIGNAL row         : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL col         : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL sched_valid : std_logic;
	SIGNAL sched_done  : std_logic;

	-- pixels captured by pixel_map and not yet written
	SIGNAL outstanding : unsigned(bits_of(max_flight) - 1 DOWNTO 0);
	SIGNAL capture     : std_logic;
	SIGNAL idle        : std_logic;

	SIGNAL x         : signed(k - 1 DOWNTO 0);
	SIGNAL y         : signed(k - 1 DOWNTO 0);
	SIGNAL addr      : unsigned(w_addr - 1 DOWNTO 0);
	SIGNAL valid_out : std_logic;

	SIGNAL load     : std_logic;
	SIGNAL done     : std_logic;
	SIGNAL iter     : unsigned(w_iter - 1 DOWNTO 0);
	SIGNAL addr_out : unsigned(w_addr - 1 DOWNTO 0);

	SIGNAL wr_data : std_logic_vector(w_data - 1 DOWNTO 0);

BEGIN

	-- any navigation change restarts the compute pipeline
	zoom_pulse  <= inc_zoom OR dec_zoom;
	nav_pulse   <= inc_x OR dec_x OR inc_y OR dec_y OR zoom_pulse OR load_view;
	rst_compute <= rst OR nav_pulse;
	-- zoom, reset, and a loaded view invalidate every pixel; a pan reuses the
	-- frame only when the scheduler reports it and nothing is left in the pipes
	full_scan <= rst OR zoom_pulse OR load_view;

	en          <= empty;
	load        <= empty AND valid_out;
	capture     <= en AND sched_valid;
	idle        <= '1' WHEN (sched_done = '1') AND (outstanding = 0) ELSE
	               '0';
	frame_ready <= idle;

	-- store low W_DATA bits of iter (palette expects raw count)
	wr_data <= std_logic_vector(resize(iter, w_data));

	U_NAV : ENTITY work.navigator
		GENERIC MAP (
			k           => k,
			res_h       => res_h,
			res_v       => res_v,
			zoom_max	=> zoom_max,
			delta_idx   => delta_idx,
			ratio       => ratio
		)
		PORT MAP (
			clk         => clk,
			rst         => rst,
			inc_x       => inc_x,
			dec_x       => dec_x,
			inc_y       => inc_y,
			dec_y       => dec_y,
			inc_zoom    => inc_zoom,
			dec_zoom    => dec_zoom,
			load        => load_view,
			center_x_in => view_x,
			center_y_in => view_y,
			zoom_in     => view_zoom,
			center_x    => center_x,
			center_y    => center_y,
			offset_x    => offset_x,
			offset_y    => offset_y,
			zoom        => zoom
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
			full  => full_scan,
			idle  => idle,
			inc_x => inc_x,
			dec_x => dec_x,
			inc_y => inc_y,
			dec_y => dec_y,
			en    => en,
			row   => row,
			col   => col,
			valid => sched_valid,
			done  => sched_done
		);

	-- One count per pixel from the moment pixel_map samples it until the
	-- iterator writes it. A transfer between the two does not change the total.
	PROCESS (clk) IS
	BEGIN

		IF RISING_EDGE(clk) THEN
			IF (rst_compute = '1') THEN
				outstanding <= (OTHERS => '0');
			ELSIF ((capture = '1') AND (done = '0')) THEN
				outstanding <= outstanding + 1;
			ELSIF ((done = '1') AND (capture = '0') AND (outstanding /= 0)) THEN
				outstanding <= outstanding - 1;
			END IF;
		END IF;

	END PROCESS;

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
			en			=> en,
			valid_in      => sched_valid,
			row           => row,
			col           => col,
			center_x      => center_x,
			center_y      => center_y,
			offset_x      => offset_x,
			offset_y      => offset_y,
			zoom          => zoom,
			x             => x,
			y             => y,
			addr          => addr,
			valid_x       => OPEN,
			valid_y       => OPEN,
			valid_addr	=> OPEN,
			valid_out     => valid_out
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
			en         => rd_en,
			valid_in   => rd_en,
			row        => rd_row,
			col        => rd_col,
			offset_row => off_y_rd,
			offset_col => off_x_rd,
			addr       => rd_addr,
			valid_out  => OPEN
		);

	U_MEM : ENTITY work.memory
		GENERIC MAP (
			w_data   => w_data,
			mem_size => MEM_SIZE
		)
		PORT MAP (
			clk_wr  => clk,
			wr_en   => done,
			wr_addr => addr_out,
			wr_data => wr_data,
			clk_rd  => clk_rd,
			rd_en   => rd_en,
			rd_addr => rd_addr,
			rd_data => rd_data
		);

END ARCHITECTURE structural;
