-- Smoke test for mandelbrot_core: reset → pixels written → nav pulse restarts

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

LIBRARY vunit_lib;
	CONTEXT vunit_lib.vunit_context;

ENTITY tb_mandelbrot_core IS
	GENERIC (
		runner_cfg	: string;
		k             : natural := 16;
		i             : natural := 4;
		res_h         : natural := 4;
		res_v         : natural := 3;
		max_iter      : natural := 16;
		zoom_max      : natural := 7;
		w_data		: natural := 3;
		delta_idx     : natural := 1;
		ratio_fp      : integer := 4096
	);
END ENTITY tb_mandelbrot_core;

ARCHITECTURE sim OF tb_mandelbrot_core IS

	CONSTANT clk_period	: time                   := 10 ns;
	CONSTANT n_pix         : natural                := res_h * res_v;
	CONSTANT w_row         : natural                := bits_of(res_v - 1);
	CONSTANT w_col         : natural                := bits_of(res_h - 1);
	CONSTANT ratio_c       : signed(k - 1 DOWNTO 0) := to_signed(ratio_fp, k);

	SIGNAL clk          : std_logic := '0';
	SIGNAL rst          : std_logic;
	SIGNAL inc_x        : std_logic;
	SIGNAL dec_x        : std_logic;
	SIGNAL inc_y        : std_logic;
	SIGNAL dec_y        : std_logic;
	SIGNAL inc_zoom     : std_logic;
	SIGNAL dec_zoom     : std_logic;
	SIGNAL clk_rd       : std_logic := '0';
	SIGNAL rd_en        : std_logic := '0';
	SIGNAL rd_row       : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL rd_col       : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL rd_data      : std_logic_vector(w_data - 1 DOWNTO 0);
	SIGNAL captures     : natural   := 0;
	SIGNAL sched_done_s : std_logic;
	SIGNAL idle_s       : std_logic;

BEGIN

	clk    <= NOT clk AFTER clk_period / 2;
	clk_rd <= clk;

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
			load_view   => '0',
			view_x      => (OTHERS => '0'),
			view_y      => (OTHERS => '0'),
			view_zoom   => (OTHERS => '0'),
			zoom_out    => OPEN,
			frame_ready => OPEN,
			clk_rd      => clk_rd,
			rd_en       => rd_en,
			rd_row      => rd_row,
			rd_col      => rd_col,
			rd_data     => rd_data
		);

	-- Aliases have to sit after the instance they name. The copies are what
	-- the test reads; the counter samples the aliases on the clock edge.

	PROBE : BLOCK IS

		ALIAS sched_valid_i IS << SIGNAL ^.dut.sched_valid : std_logic >>;
		ALIAS sched_done_i  IS << SIGNAL ^.dut.sched_done : std_logic >>;
		ALIAS idle_i        IS << SIGNAL ^.dut.idle : std_logic >>;
		ALIAS en_i          IS << SIGNAL ^.dut.en : std_logic >>;
		ALIAS rst_compute_i IS << SIGNAL ^.dut.rst_compute : std_logic >>;

	BEGIN

		sched_done_s <= sched_done_i;
		idle_s       <= idle_i;

		WATCH : PROCESS (clk) IS
		BEGIN

			IF rising_edge(clk) THEN
				IF ((en_i = '1') AND (sched_valid_i = '1') AND (rst_compute_i = '0')) THEN
					captures <= captures + 1;
				END IF;
			END IF;

		END PROCESS;

	END BLOCK PROBE;

	MAIN : PROCESS IS

		CONSTANT frame_limit : natural := n_pix * (max_iter * 8 + 40) + 400;

		TYPE frame_t IS ARRAY(natural RANGE <>, natural RANGE <>) OF std_logic_vector(w_data - 1 DOWNTO 0);

		VARIABLE v    : std_logic_vector(w_data - 1 DOWNTO 0);
		VARIABLE old  : frame_t(0 TO res_v - 1, 0 TO res_h - 1);
		VARIABLE base : natural;
		VARIABLE seen : boolean;

		PROCEDURE nav_idle IS
		BEGIN

			inc_x    <= '0';
			dec_x    <= '0';
			inc_y    <= '0';
			dec_y    <= '0';
			inc_zoom <= '0';
			dec_zoom <= '0';

		END PROCEDURE nav_idle;

		PROCEDURE boot IS
		BEGIN

			nav_idle;
			rd_en  <= '1';
			rd_row <= (OTHERS => '0');
			rd_col <= (OTHERS => '0');
			rst    <= '1';
			WAIT UNTIL rising_edge(clk);
			WAIT UNTIL rising_edge(clk);
			rst    <= '0';
			WAIT FOR 1 ns;

		END PROCEDURE boot;

		PROCEDURE wait_ready (
			CONSTANT what : string
		) IS
		BEGIN

			seen := false;

			FOR i IN 1 TO frame_limit LOOP

				WAIT UNTIL rising_edge(clk);
				WAIT FOR 1 ns;

				IF ((sched_done_s = '1') AND (idle_s = '1')) THEN
					seen := true;
					EXIT;
				END IF;

			END LOOP;

			check(seen, what);

		END PROCEDURE wait_ready;

		PROCEDURE read_pix (
			CONSTANT r : natural;
			CONSTANT c : natural
		) IS
		BEGIN

			rd_row <= to_unsigned(r, w_row);
			rd_col <= to_unsigned(c, w_col);

			FOR beat IN 1 TO 4 LOOP

				WAIT UNTIL rising_edge(clk);

			END LOOP;

			WAIT FOR 1 ns;
			v := rd_data;

		END PROCEDURE read_pix;

	BEGIN

		test_runner_setup(runner, runner_cfg);

		WHILE test_suite LOOP

			IF run("fill_frame") THEN
				rst   <= '1';
				WAIT UNTIL rising_edge(clk);
				WAIT UNTIL rising_edge(clk);
				rst   <= '0';
				rd_en <= '1';

				FOR n IN 1 TO n_pix * (max_iter + 8) + 64 LOOP

					WAIT UNTIL rising_edge(clk);

				END LOOP;

				FOR a IN 0 TO n_pix - 1 LOOP

					rd_row <= to_unsigned(a / res_h, w_row);
					rd_col <= to_unsigned(a MOD res_h, w_col);

					-- calc_addr is 2 cycles, memory is 1
					FOR beat IN 1 TO 4 LOOP

						WAIT UNTIL rising_edge(clk);

					END LOOP;

					v := rd_data;
					check(v /= "XXX", "mem[" & integer'image(a) & "] uninitialized");

				END LOOP;

			ELSIF run("nav_restarts") THEN
				rst   <= '1';
				WAIT UNTIL rising_edge(clk);
				WAIT UNTIL rising_edge(clk);
				rst   <= '0';
				rd_en <= '1';

				FOR n IN 1 TO (max_iter + 8) * 3 + 32 LOOP

					WAIT UNTIL rising_edge(clk);

				END LOOP;

				inc_x <= '1';
				WAIT UNTIL rising_edge(clk);
				inc_x <= '0';

				FOR n IN 1 TO n_pix * (max_iter + 8) + 64 LOOP

					WAIT UNTIL rising_edge(clk);

				END LOOP;

				rd_row <= (OTHERS => '0');
				rd_col <= (OTHERS => '0');

				FOR beat IN 1 TO 4 LOOP

					WAIT UNTIL rising_edge(clk);

				END LOOP;

				check(rd_data /= "XXX", "mem after nav still readable");
			ELSIF run("pan_before_idle_redraws") THEN
				boot;
				seen := false;

				FOR i IN 1 TO frame_limit LOOP

					WAIT UNTIL rising_edge(clk);
					WAIT FOR 1 ns;

					IF ((captures >= 1) AND (sched_done_s = '0')) THEN
						seen := true;
						EXIT;
					END IF;

				END LOOP;

				check(seen, "scan started");
				base  := captures;
				inc_x <= '1';
				WAIT UNTIL rising_edge(clk);
				inc_x <= '0';
				WAIT FOR 1 ns;
				check_equal(sched_done_s, '0', "pan restarts before the frame is done");
				wait_ready("redraw committed");
				check_equal(captures - base, n_pix, "mid-frame pan redraws every pixel");
			ELSIF run("pan_reuses") THEN
				boot;
				base := captures;
				wait_ready("first frame committed");
				check_equal(captures - base, n_pix, "full frame issued once");

				FOR r IN 0 TO res_v - 1 LOOP

					FOR c IN 0 TO res_h - 1 LOOP

						read_pix(r, c);
						old(r, c) := v;

					END LOOP;

				END LOOP;

				base  := captures;
				inc_x <= '1';
				WAIT UNTIL rising_edge(clk);
				inc_x <= '0';
				WAIT FOR 1 ns;
				check_equal(sched_done_s, '0', "pan starts a new pass");
				wait_ready("strip committed");
				check_equal(captures - base, delta_idx * res_v, "pan redraws only the new columns");

				rd_row <= (OTHERS => '0');
				rd_col <= (OTHERS => '0');

				FOR beat IN 1 TO 8 LOOP

					WAIT UNTIL rising_edge(clk);

				END LOOP;

				FOR r IN 0 TO res_v - 1 LOOP

					FOR c IN 0 TO res_h - 1 LOOP

						read_pix(r, c);

						IF (c < res_h - delta_idx) THEN
							check_equal(v, old(r, c + delta_idx), "reused pixel r=" & integer'image(r) & " c=" & integer'image(c));
						ELSE
							check(v /= "XXX", "new column written");
						END IF;

					END LOOP;

				END LOOP;

			END IF;

		END LOOP;

		test_runner_cleanup(runner);

	END PROCESS;

END ARCHITECTURE sim;
