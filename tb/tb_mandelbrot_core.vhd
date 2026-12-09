-- Smoke test for mandelbrot_core: reset → pixels written → pan strip restarts
-- Uses local BSRAM stand-in for the write port (same role as sdram_fb on HW).

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

LIBRARY vunit_lib;
	CONTEXT vunit_lib.vunit_context;

ENTITY tb_mandelbrot_core IS
	GENERIC (
		runner_cfg : string;
		k          : natural := 16;
		i          : natural := 4;
		res_h      : natural := 4;
		res_v      : natural := 3;
		max_iter   : natural := 16;
		zoom_max   : natural := 7;
		w_data     : natural := 3;
		delta_idx  : natural := 1;
		ratio_fp   : integer := 4096
	);
END ENTITY tb_mandelbrot_core;

ARCHITECTURE sim OF tb_mandelbrot_core IS

	CONSTANT clk_period : time                   := 10 ns;
	CONSTANT n_pix   : natural                := res_h * res_v;
	CONSTANT w_addr  : natural                := bits_of(n_pix - 1);
	CONSTANT ratio_c : signed(k - 1 DOWNTO 0) := to_signed(ratio_fp, k);

	SIGNAL clk      : std_logic := '0';
	SIGNAL rst      : std_logic;
	SIGNAL inc_x    : std_logic;
	SIGNAL dec_x    : std_logic;
	SIGNAL inc_y    : std_logic;
	SIGNAL dec_y    : std_logic;
	SIGNAL inc_zoom : std_logic;
	SIGNAL dec_zoom : std_logic;

	SIGNAL wr_ready : std_logic;
	SIGNAL wr_en    : std_logic;
	SIGNAL wr_addr  : unsigned(w_addr - 1 DOWNTO 0);
	SIGNAL wr_data  : std_logic_vector(w_data - 1 DOWNTO 0);

	SIGNAL rd_en   : std_logic                     := '0';
	SIGNAL rd_addr : unsigned(w_addr - 1 DOWNTO 0) := (OTHERS => '0');
	SIGNAL rd_data : std_logic_vector(w_data - 1 DOWNTO 0);

BEGIN

	clk      <= NOT clk AFTER clk_period / 2;
	wr_ready <= '1';

	DUT : ENTITY work.mandelbrot_core
		GENERIC MAP (
			k         => k,
			i         => i,
			res_h     => res_h,
			res_v     => res_v,
			max_iter  => max_iter,
			zoom_max  => zoom_max,
			w_data    => w_data,
			delta_idx => delta_idx,
			ratio     => RATIO_C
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
			sched_valid => OPEN,
			zoom_out    => OPEN,
			offset_x    => OPEN,
			offset_y    => OPEN,
			wr_ready    => wr_ready,
			wr_en       => wr_en,
			wr_addr     => wr_addr,
			wr_data     => wr_data
		);

	MEM : ENTITY work.memory
		GENERIC MAP (
			w_data => w_data, mem_size => n_pix
		)
		PORT MAP (
			clk_wr  => clk,
			wr_en   => wr_en,
			wr_addr => wr_addr,
			wr_data => wr_data,
			clk_rd  => clk,
			rd_en   => rd_en,
			rd_addr => rd_addr,
			rd_data => rd_data
		);

	MAIN : PROCESS IS

		VARIABLE wrote : boolean;

	BEGIN

		test_runner_setup(runner, runner_cfg);

		WHILE test_suite LOOP

			IF run("writes_after_reset") THEN
				inc_x    <= '0';
				dec_x    <= '0';
				inc_y    <= '0';
				dec_y    <= '0';
				inc_zoom <= '0';
				dec_zoom <= '0';
				rst      <= '1';
				WAIT UNTIL RISING_EDGE(clk);
				WAIT UNTIL RISING_EDGE(clk);
				rst      <= '0';

				wrote := FALSE;

				FOR i IN 0 TO n_pix * max_iter * 8 LOOP

					WAIT UNTIL RISING_EDGE(clk);
					IF (wr_en = '1') THEN
						wrote := TRUE;
						EXIT;
					END IF;

				END LOOP;

				check_true(wrote, "expected at least one pixel write");
			ELSIF run("nav_restarts") THEN
				inc_x    <= '0';
				dec_x    <= '0';
				inc_y    <= '0';
				dec_y    <= '0';
				inc_zoom <= '0';
				dec_zoom <= '0';
				rst      <= '1';
				WAIT UNTIL RISING_EDGE(clk);
				WAIT UNTIL RISING_EDGE(clk);
				rst      <= '0';

				FOR i IN 0 TO 200 LOOP

					WAIT UNTIL RISING_EDGE(clk);

				END LOOP;

				inc_x <= '1';
				WAIT UNTIL RISING_EDGE(clk);
				inc_x <= '0';

				wrote := FALSE;

				FOR i IN 0 TO n_pix * max_iter * 8 LOOP

					WAIT UNTIL RISING_EDGE(clk);
					IF (wr_en = '1') THEN
						wrote := TRUE;
						EXIT;
					END IF;

				END LOOP;

				check_true(wrote, "expected writes after pan strip");
			END IF;

		END LOOP;

		test_runner_cleanup(runner);

	END PROCESS;

END ARCHITECTURE sim;
