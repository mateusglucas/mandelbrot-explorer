-- VUnit testbench for scheduler:
--   column-major scan: row varies fastest, then col
--   full=1 walks the whole frame
--   a committed pan (done and idle) walks only the newly exposed strip
--   the en after the last pixel clears valid and raises done

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

LIBRARY vunit_lib;
	CONTEXT vunit_lib.vunit_context;

ENTITY tb_scheduler IS
	GENERIC (
		runner_cfg : string;
		res_h      : natural := 3;
		res_v      : natural := 2;
		delta_idx  : natural := 1
	);
END ENTITY tb_scheduler;

ARCHITECTURE sim OF tb_scheduler IS

	CONSTANT w_row      : natural := bits_of(res_v - 1);
	CONSTANT w_col      : natural := bits_of(res_h - 1);
	CONSTANT n_pix      : natural := res_h * res_v;
	CONSTANT clk_period : time    := 10 ns;

	TYPE nat_vec IS ARRAY(natural RANGE <>) OF natural;

	SIGNAL clk   : std_logic := '0';
	SIGNAL rst   : std_logic;
	SIGNAL full  : std_logic;
	SIGNAL idle  : std_logic;
	SIGNAL inc_x : std_logic;
	SIGNAL dec_x : std_logic;
	SIGNAL inc_y : std_logic;
	SIGNAL dec_y : std_logic;
	SIGNAL en    : std_logic;
	SIGNAL row   : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL col   : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL valid : std_logic;
	SIGNAL done  : std_logic;

	PROCEDURE pulse_en (
		SIGNAL en_s  : OUT std_logic;
		SIGNAL clk_s : IN std_logic
	) IS
	BEGIN

		en_s <= '1';
		WAIT UNTIL rising_edge(clk_s);
		en_s <= '0';
		WAIT FOR 1 ns;

	END PROCEDURE pulse_en;

	PROCEDURE check_seq (
		CONSTANT exp_r : nat_vec;
		CONSTANT exp_c : nat_vec;
		SIGNAL en_s    : OUT std_logic;
		SIGNAL clk_s   : IN std_logic;
		SIGNAL row_s   : IN unsigned(w_row - 1 DOWNTO 0);
		SIGNAL col_s   : IN unsigned(w_col - 1 DOWNTO 0);
		SIGNAL valid_s : IN std_logic;
		SIGNAL done_s  : IN std_logic
	) IS
	BEGIN

		FOR i IN exp_r'RANGE LOOP

			pulse_en(en_s, clk_s);
			check_equal(valid_s, '1', "valid @" & integer'image(i));
			check_equal(done_s, '0', "done low @" & integer'image(i));
			check_equal(to_integer(row_s), exp_r(i), "row @" & integer'image(i));
			check_equal(to_integer(col_s), exp_c(i), "col @" & integer'image(i));

		END LOOP;

	END PROCEDURE check_seq;

	PROCEDURE retire (
		CONSTANT last_r : natural;
		CONSTANT last_c : natural;
		SIGNAL en_s     : OUT std_logic;
		SIGNAL clk_s    : IN std_logic;
		SIGNAL row_s    : IN unsigned(w_row - 1 DOWNTO 0);
		SIGNAL col_s    : IN unsigned(w_col - 1 DOWNTO 0);
		SIGNAL valid_s  : IN std_logic;
		SIGNAL done_s   : IN std_logic
	) IS
	BEGIN

		pulse_en(en_s, clk_s);
		check_equal(valid_s, '0', "valid falls after region");
		check_equal(done_s, '1', "done rises after region");
		check_equal(to_integer(row_s), last_r, "row frozen");
		check_equal(to_integer(col_s), last_c, "col frozen");

		pulse_en(en_s, clk_s);
		check_equal(valid_s, '0', "stays invalid");
		check_equal(done_s, '1', "done sticks");
		check_equal(to_integer(row_s), last_r, "row still frozen");
		check_equal(to_integer(col_s), last_c, "col still frozen");

	END PROCEDURE retire;

BEGIN

	DUT : ENTITY work.scheduler
		GENERIC MAP (
			res_h     => res_h,
			res_v     => res_v,
			delta_idx => delta_idx
		)
		PORT MAP (
			clk   => clk,
			rst   => rst,
			full  => full,
			idle  => idle,
			inc_x => inc_x,
			dec_x => dec_x,
			inc_y => inc_y,
			dec_y => dec_y,
			en    => en,
			row   => row,
			col   => col,
			valid => valid,
			done  => done
		);

	clk <= NOT clk AFTER clk_period / 2;

	PROCESS IS

		VARIABLE er     : nat_vec(0 TO n_pix - 1);
		VARIABLE ec     : nat_vec(0 TO n_pix - 1);
		VARIABLE n      : natural;
		VARIABLE held_r : natural;
		VARIABLE held_c : natural;

		PROCEDURE add_win (
			CONSTANT r0 : natural;
			CONSTANT r1 : natural;
			CONSTANT c0 : natural;
			CONSTANT c1 : natural
		) IS
		BEGIN

			FOR c IN c0 TO c1 LOOP

				FOR r IN r0 TO r1 LOOP

					er(n) := r;
					ec(n) := c;
					n     := n + 1;

				END LOOP;

			END LOOP;

		END PROCEDURE add_win;

		PROCEDURE fill_full IS
		BEGIN

			n := 0;
			add_win(0, res_v - 1, 0, res_h - 1);

		END PROCEDURE fill_full;

		-- x_dir / y_dir: +1 inc, -1 dec, 0 none. Column strip first, then the
		-- row strip on the columns the column strip did not already cover.

		PROCEDURE fill_pan (
			CONSTANT x_dir : integer;
			CONSTANT y_dir : integer
		) IS
		BEGIN

			n := 0;

			IF (x_dir /= 0) THEN
				IF (x_dir > 0) THEN
					add_win(0, res_v - 1, res_h - delta_idx, res_h - 1);
				ELSE
					add_win(0, res_v - 1, 0, delta_idx - 1);
				END IF;

				IF ((y_dir /= 0) AND (delta_idx < res_h)) THEN
					IF (x_dir > 0) THEN
						IF (y_dir > 0) THEN
							add_win(res_v - delta_idx, res_v - 1, 0, res_h - delta_idx - 1);
						ELSE
							add_win(0, delta_idx - 1, 0, res_h - delta_idx - 1);
						END IF;
					ELSIF (y_dir > 0) THEN
						add_win(res_v - delta_idx, res_v - 1, delta_idx, res_h - 1);
					ELSE
						add_win(0, delta_idx - 1, delta_idx, res_h - 1);
					END IF;
				END IF;
			ELSIF (y_dir > 0) THEN
				add_win(res_v - delta_idx, res_v - 1, 0, res_h - 1);
			ELSE
				add_win(0, delta_idx - 1, 0, res_h - 1);
			END IF;

		END PROCEDURE fill_pan;

		PROCEDURE do_rst IS
		BEGIN

			en    <= '0';
			full  <= '1';
			idle  <= '1';
			inc_x <= '0';
			dec_x <= '0';
			inc_y <= '0';
			dec_y <= '0';
			rst   <= '1';
			WAIT UNTIL rising_edge(clk);
			rst   <= '0';
			WAIT FOR 1 ns;

		END PROCEDURE do_rst;

		PROCEDURE arm (
			CONSTANT is_full : std_logic;
			CONSTANT is_idle : std_logic;
			CONSTANT i_x     : std_logic;
			CONSTANT d_x     : std_logic;
			CONSTANT i_y     : std_logic;
			CONSTANT d_y     : std_logic
		) IS
		BEGIN

			en    <= '0';
			full  <= is_full;
			idle  <= is_idle;
			inc_x <= i_x;
			dec_x <= d_x;
			inc_y <= i_y;
			dec_y <= d_y;
			rst   <= '1';
			WAIT UNTIL rising_edge(clk);
			rst   <= '0';
			inc_x <= '0';
			dec_x <= '0';
			inc_y <= '0';
			dec_y <= '0';
			WAIT FOR 1 ns;

		END PROCEDURE arm;

		PROCEDURE expect_and_finish IS
		BEGIN

			check(n > 0, "region is not empty");
			check_seq(er(0 TO n - 1), ec(0 TO n - 1), en, clk, row, col, valid, done);
			retire(er(n - 1), ec(n - 1), en, clk, row, col, valid, done);

		END PROCEDURE expect_and_finish;

		PROCEDURE complete_full IS
		BEGIN

			fill_full;
			expect_and_finish;

		END PROCEDURE complete_full;

	BEGIN

		test_runner_setup(runner, runner_cfg);

		WHILE test_suite LOOP

			do_rst;

			IF run("after_rst") THEN
				check_equal(valid, '0', "valid after rst");
				check_equal(done, '0', "done after rst");
			ELSIF run("start") THEN
				pulse_en(en, clk);
				check_equal(valid, '1', "valid after first en");
				check_equal(done, '0', "done low on first pixel");
				check_equal(to_integer(row), 0, "row starts at 0");
				check_equal(to_integer(col), 0, "col starts at 0");
			ELSIF run("en_hold") THEN
				pulse_en(en, clk);
				pulse_en(en, clk);
				held_r := to_integer(row);
				held_c := to_integer(col);

				WAIT UNTIL rising_edge(clk);
				WAIT FOR 1 ns;
				check_equal(to_integer(row), held_r, "row holds when en=0");
				check_equal(to_integer(col), held_c, "col holds when en=0");
				check_equal(valid, '1', "valid sticky when en=0");
				check_equal(done, '0', "done low while held");
			ELSIF run("full_sweep") THEN
				complete_full;
			ELSIF run("done_freezes") THEN
				complete_full;
			ELSIF run("restart_after_rst") THEN
				complete_full;
				do_rst;
				check_equal(valid, '0', "valid cleared for restart");
				check_equal(done, '0', "done cleared for restart");
				pulse_en(en, clk);
				check_equal(valid, '1', "valid after restart");
				check_equal(to_integer(row), 0, "row restarts at 0");
				check_equal(to_integer(col), 0, "col restarts at 0");
			ELSIF run("pan_right") THEN
				complete_full;
				arm('0', '1', '1', '0', '0', '0');
				check_equal(valid, '0', "valid low until en");
				check_equal(done, '0', "strip not done yet");
				fill_pan(1, 0);
				expect_and_finish;
			ELSIF run("pan_left") THEN
				complete_full;
				arm('0', '1', '0', '1', '0', '0');
				fill_pan(-1, 0);
				expect_and_finish;
			ELSIF run("pan_down") THEN
				complete_full;
				arm('0', '1', '0', '0', '1', '0');
				fill_pan(0, 1);
				expect_and_finish;
			ELSIF run("pan_up") THEN
				complete_full;
				arm('0', '1', '0', '0', '0', '1');
				fill_pan(0, -1);
				expect_and_finish;
			ELSIF run("pan_corner") THEN
				complete_full;
				arm('0', '1', '1', '0', '1', '0');
				fill_pan(1, 1);
				expect_and_finish;
			ELSIF run("pan_corner_opposite") THEN
				complete_full;
				arm('0', '1', '0', '1', '0', '1');
				fill_pan(-1, -1);
				expect_and_finish;
			ELSIF run("pan_twice") THEN
				complete_full;
				arm('0', '1', '1', '0', '0', '0');
				fill_pan(1, 0);
				expect_and_finish;
				arm('0', '1', '0', '0', '0', '1');
				fill_pan(0, -1);
				expect_and_finish;
			ELSIF run("full_beats_pan") THEN
				complete_full;
				arm('1', '1', '1', '0', '0', '0');
				fill_full;
				expect_and_finish;
			ELSIF run("pan_while_busy") THEN
				complete_full;
				arm('0', '0', '1', '0', '0', '0');
				fill_full;
				expect_and_finish;
			ELSIF run("pan_while_running") THEN
				pulse_en(en, clk);
				pulse_en(en, clk);
				arm('0', '1', '1', '0', '0', '0');
				fill_full;
				expect_and_finish;
			ELSIF run("cancelled_pan") THEN
				complete_full;
				arm('0', '1', '1', '1', '0', '0');
				check_equal(valid, '0', "cancelled pan draws nothing");
				check_equal(done, '1', "done stays set");
				pulse_en(en, clk);
				check_equal(valid, '0', "still idle");
				check_equal(done, '1', "done still set");
			END IF;

		END LOOP;

		test_runner_cleanup(runner);

	END PROCESS;

END ARCHITECTURE sim;
