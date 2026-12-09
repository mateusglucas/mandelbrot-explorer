-- VUnit testbench for scheduler:
--   reset leaves (0,0) valid; column-major scan, row fastest
--   one more en after the last pixel clears valid
--   a pan while idle and en=1 scans the new edge: inc opens the high indices
--   both axes: X strip (full height), then Y strip (full width)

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

	SIGNAL clk   : std_logic := '0';
	SIGNAL rst   : std_logic := '0';
	SIGNAL en    : std_logic := '0';
	SIGNAL inc_x : std_logic := '0';
	SIGNAL dec_x : std_logic := '0';
	SIGNAL inc_y : std_logic := '0';
	SIGNAL dec_y : std_logic := '0';
	SIGNAL row   : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL col   : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL valid : std_logic;

	PROCEDURE clear_nav (
		SIGNAL inc_x_s : OUT std_logic;
		SIGNAL dec_x_s : OUT std_logic;
		SIGNAL inc_y_s : OUT std_logic;
		SIGNAL dec_y_s : OUT std_logic
	) IS
	BEGIN

		inc_x_s <= '0';
		dec_x_s <= '0';
		inc_y_s <= '0';
		dec_y_s <= '0';

	END PROCEDURE clear_nav;

	PROCEDURE do_rst (
		SIGNAL rst_s   : OUT std_logic;
		SIGNAL en_s    : OUT std_logic;
		SIGNAL inc_x_s : OUT std_logic;
		SIGNAL dec_x_s : OUT std_logic;
		SIGNAL inc_y_s : OUT std_logic;
		SIGNAL dec_y_s : OUT std_logic;
		SIGNAL clk_s   : IN std_logic
	) IS
	BEGIN

		en_s  <= '0';
		clear_nav(inc_x_s, dec_x_s, inc_y_s, dec_y_s);
		rst_s <= '1';
		WAIT UNTIL rising_edge(clk_s);
		rst_s <= '0';
		WAIT FOR 1 ns;

	END PROCEDURE do_rst;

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

	-- column-major index -> (row, col)

	PROCEDURE expected_rc (
		CONSTANT idx : natural;
		VARIABLE r   : OUT natural;
		VARIABLE c   : OUT natural
	) IS
	BEGIN

		c := idx / res_v;
		r := idx MOD res_v;

	END PROCEDURE expected_rc;

	PROCEDURE check_here (
		CONSTANT exp_r : natural;
		CONSTANT exp_c : natural;
		CONSTANT tag   : string;
		SIGNAL row_s   : IN unsigned;
		SIGNAL col_s   : IN unsigned;
		SIGNAL valid_s : IN std_logic
	) IS
	BEGIN

		check_equal(valid_s, '1', tag & " valid");
		check_equal(to_integer(row_s), exp_r, tag & " row");
		check_equal(to_integer(col_s), exp_c, tag & " col");

	END PROCEDURE check_here;

	-- Leave the cursor on the last pixel of the open frame. Assumes (0,0).

	PROCEDURE present_frame (
		SIGNAL row_s   : IN unsigned;
		SIGNAL col_s   : IN unsigned;
		SIGNAL valid_s : IN std_logic;
		SIGNAL en_s    : OUT std_logic;
		SIGNAL clk_s   : IN std_logic
	) IS

		VARIABLE exp_r : natural;
		VARIABLE exp_c : natural;

	BEGIN

		FOR i IN 0 TO n_pix - 1 LOOP

			expected_rc(i, exp_r, exp_c);
			check_here(exp_r, exp_c, "frame @" & integer'image(i), row_s, col_s, valid_s);

			IF (i < n_pix - 1) THEN
				pulse_en(en_s, clk_s);
			END IF;

		END LOOP;

	END PROCEDURE present_frame;

	PROCEDURE finish_frame (
		SIGNAL row_s   : IN unsigned;
		SIGNAL col_s   : IN unsigned;
		SIGNAL valid_s : IN std_logic;
		SIGNAL en_s    : OUT std_logic;
		SIGNAL clk_s   : IN std_logic
	) IS
	BEGIN

		present_frame(row_s, col_s, valid_s, en_s, clk_s);
		pulse_en(en_s, clk_s);
		check_equal(valid_s, '0', "valid falls after frame");

	END PROCEDURE finish_frame;

	PROCEDURE arm (
		CONSTANT ix    : std_logic;
		CONSTANT dx    : std_logic;
		CONSTANT iy    : std_logic;
		CONSTANT dy    : std_logic;
		SIGNAL valid_s : IN std_logic;
		SIGNAL en_s    : OUT std_logic;
		SIGNAL inc_x_s : OUT std_logic;
		SIGNAL dec_x_s : OUT std_logic;
		SIGNAL inc_y_s : OUT std_logic;
		SIGNAL dec_y_s : OUT std_logic;
		SIGNAL clk_s   : IN std_logic
	) IS
	BEGIN

		check(delta_idx >= 1 AND delta_idx < res_h AND delta_idx < res_v, "delta_idx is a partial strip");
		check_equal(valid_s, '0', "arm from idle");
		en_s    <= '1';
		inc_x_s <= ix;
		dec_x_s <= dx;
		inc_y_s <= iy;
		dec_y_s <= dy;
		WAIT UNTIL rising_edge(clk_s);
		en_s    <= '0';
		clear_nav(inc_x_s, dec_x_s, inc_y_s, dec_y_s);
		WAIT FOR 1 ns;

	END PROCEDURE arm;

	-- Row varies fastest. Stops on the last pixel of the rectangle.

	PROCEDURE expect_rect (
		CONSTANT r0    : natural;
		CONSTANT r1    : natural;
		CONSTANT c0    : natural;
		CONSTANT c1    : natural;
		CONSTANT tag   : string;
		SIGNAL row_s   : IN unsigned;
		SIGNAL col_s   : IN unsigned;
		SIGNAL valid_s : IN std_logic;
		SIGNAL en_s    : OUT std_logic;
		SIGNAL clk_s   : IN std_logic
	) IS
	BEGIN

		FOR c IN c0 TO c1 LOOP

			FOR r IN r0 TO r1 LOOP

				check_here(r, c, tag, row_s, col_s, valid_s);

				IF ((r /= r1) OR (c /= c1)) THEN
					pulse_en(en_s, clk_s);
				END IF;

			END LOOP;

		END LOOP;

	END PROCEDURE expect_rect;

	PROCEDURE end_scan (
		SIGNAL valid_s : IN std_logic;
		SIGNAL en_s    : OUT std_logic;
		SIGNAL clk_s   : IN std_logic
	) IS
	BEGIN

		pulse_en(en_s, clk_s);
		check_equal(valid_s, '0', "scan returned to idle");

	END PROCEDURE end_scan;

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
			inc_x => inc_x,
			dec_x => dec_x,
			inc_y => inc_y,
			dec_y => dec_y,
			en    => en,
			row   => row,
			col   => col,
			valid => valid
		);

	clk <= NOT clk AFTER clk_period / 2;

	PROCESS IS

		VARIABLE exp_r  : natural;
		VARIABLE exp_c  : natural;
		VARIABLE held_r : natural;
		VARIABLE held_c : natural;

	BEGIN

		test_runner_setup(runner, runner_cfg);

		WHILE test_suite LOOP

			do_rst(rst, en, inc_x, dec_x, inc_y, dec_y, clk);

			IF run("after_rst") THEN
				check_here(0, 0, "after rst", row, col, valid);
			ELSIF run("first_step") THEN
				pulse_en(en, clk);
				expected_rc(1, exp_r, exp_c);
				check_here(exp_r, exp_c, "first step", row, col, valid);
			ELSIF run("en_hold") THEN
				check_here(0, 0, "hold at rst", row, col, valid);
				WAIT UNTIL rising_edge(clk);
				WAIT FOR 1 ns;
				check_here(0, 0, "still at rst", row, col, valid);

				pulse_en(en, clk);
				held_r := to_integer(row);
				held_c := to_integer(col);
				WAIT UNTIL rising_edge(clk);
				WAIT FOR 1 ns;
				check_equal(valid, '1', "valid sticky when en=0");
				check_equal(to_integer(row), held_r, "row holds when en=0");
				check_equal(to_integer(col), held_c, "col holds when en=0");
			ELSIF run("full_sweep") THEN
				present_frame(row, col, valid, en, clk);
			ELSIF run("returns_to_idle") THEN
				present_frame(row, col, valid, en, clk);
				check_equal(to_integer(row), res_v - 1, "last row");
				check_equal(to_integer(col), res_h - 1, "last col");

				pulse_en(en, clk);
				check_equal(valid, '0', "valid falls after frame");

				pulse_en(en, clk);
				check_equal(valid, '0', "stays invalid without a pan");
			ELSIF run("restart_after_rst") THEN
				finish_frame(row, col, valid, en, clk);
				do_rst(rst, en, inc_x, dec_x, inc_y, dec_y, clk);
				check_here(0, 0, "restart", row, col, valid);
			ELSIF run("inc_x_strip") THEN
				finish_frame(row, col, valid, en, clk);
				arm('1', '0', '0', '0', valid, en, inc_x, dec_x, inc_y, dec_y, clk);
				expect_rect(0, res_v - 1, res_h - delta_idx, res_h - 1, "inc_x", row, col, valid, en, clk);
				end_scan(valid, en, clk);
			ELSIF run("dec_x_strip") THEN
				finish_frame(row, col, valid, en, clk);
				arm('0', '1', '0', '0', valid, en, inc_x, dec_x, inc_y, dec_y, clk);
				expect_rect(0, res_v - 1, 0, delta_idx - 1, "dec_x", row, col, valid, en, clk);
				end_scan(valid, en, clk);
			ELSIF run("inc_y_strip") THEN
				finish_frame(row, col, valid, en, clk);
				arm('0', '0', '1', '0', valid, en, inc_x, dec_x, inc_y, dec_y, clk);
				expect_rect(res_v - delta_idx, res_v - 1, 0, res_h - 1, "inc_y", row, col, valid, en, clk);
				end_scan(valid, en, clk);
			ELSIF run("dec_y_strip") THEN
				finish_frame(row, col, valid, en, clk);
				arm('0', '0', '0', '1', valid, en, inc_x, dec_x, inc_y, dec_y, clk);
				expect_rect(0, delta_idx - 1, 0, res_h - 1, "dec_y", row, col, valid, en, clk);
				end_scan(valid, en, clk);
			ELSIF run("inc_x_inc_y") THEN
				finish_frame(row, col, valid, en, clk);
				arm('1', '0', '1', '0', valid, en, inc_x, dec_x, inc_y, dec_y, clk);
				expect_rect(0, res_v - 1, res_h - delta_idx, res_h - 1, "x then y", row, col, valid, en, clk);
				pulse_en(en, clk);
				expect_rect(res_v - delta_idx, res_v - 1, 0, res_h - 1, "y after x", row, col, valid, en, clk);
				end_scan(valid, en, clk);
			ELSIF run("inc_x_dec_y") THEN
				finish_frame(row, col, valid, en, clk);
				arm('1', '0', '0', '1', valid, en, inc_x, dec_x, inc_y, dec_y, clk);
				expect_rect(0, res_v - 1, res_h - delta_idx, res_h - 1, "x then dec_y", row, col, valid, en, clk);
				pulse_en(en, clk);
				expect_rect(0, delta_idx - 1, 0, res_h - 1, "dec_y after x", row, col, valid, en, clk);
				end_scan(valid, en, clk);
			ELSIF run("dec_x_inc_y") THEN
				finish_frame(row, col, valid, en, clk);
				arm('0', '1', '1', '0', valid, en, inc_x, dec_x, inc_y, dec_y, clk);
				expect_rect(0, res_v - 1, 0, delta_idx - 1, "dec_x then inc_y", row, col, valid, en, clk);
				pulse_en(en, clk);
				expect_rect(res_v - delta_idx, res_v - 1, 0, res_h - 1, "inc_y after dec_x", row, col, valid, en, clk);
				end_scan(valid, en, clk);
			ELSIF run("dec_x_dec_y") THEN
				finish_frame(row, col, valid, en, clk);
				arm('0', '1', '0', '1', valid, en, inc_x, dec_x, inc_y, dec_y, clk);
				expect_rect(0, res_v - 1, 0, delta_idx - 1, "dec_x then dec_y", row, col, valid, en, clk);
				pulse_en(en, clk);
				expect_rect(0, delta_idx - 1, 0, res_h - 1, "dec_y after dec_x", row, col, valid, en, clk);
				end_scan(valid, en, clk);
			ELSIF run("back_to_back") THEN
				finish_frame(row, col, valid, en, clk);
				arm('1', '0', '0', '0', valid, en, inc_x, dec_x, inc_y, dec_y, clk);
				expect_rect(0, res_v - 1, res_h - delta_idx, res_h - 1, "first pan", row, col, valid, en, clk);
				end_scan(valid, en, clk);
				arm('0', '0', '0', '1', valid, en, inc_x, dec_x, inc_y, dec_y, clk);
				expect_rect(0, delta_idx - 1, 0, res_h - 1, "second pan", row, col, valid, en, clk);
				end_scan(valid, en, clk);
			ELSIF run("pan_during_scan_ignored") THEN
				inc_x <= '1';
				pulse_en(en, clk);
				inc_x <= '0';

				FOR i IN 1 TO n_pix - 1 LOOP

					expected_rc(i, exp_r, exp_c);
					check_here(exp_r, exp_c, "full frame despite pan @" & integer'image(i), row, col, valid);

					IF (i < n_pix - 1) THEN
						pulse_en(en, clk);
					END IF;

				END LOOP;

				pulse_en(en, clk);
				check_equal(valid, '0', "full frame still ends once");
			ELSIF run("pan_while_en_low") THEN
				finish_frame(row, col, valid, en, clk);
				inc_x <= '1';
				WAIT UNTIL rising_edge(clk);
				inc_x <= '0';
				WAIT FOR 1 ns;
				check_here(0, res_h - delta_idx, "pan arms even when en=0", row, col, valid);

				-- holds first pixel while en=0
				WAIT UNTIL rising_edge(clk);
				WAIT FOR 1 ns;
				check_here(0, res_h - delta_idx, "holds first pixel until en=1", row, col, valid);
			ELSIF run("opposite_pulses_ignored") THEN
				finish_frame(row, col, valid, en, clk);
				arm('1', '1', '0', '0', valid, en, inc_x, dec_x, inc_y, dec_y, clk);
				check_equal(valid, '0', "inc_x and dec_x cancel");
				arm('0', '0', '1', '1', valid, en, inc_x, dec_x, inc_y, dec_y, clk);
				check_equal(valid, '0', "inc_y and dec_y cancel");
			END IF;

		END LOOP;

		test_runner_cleanup(runner);

	END PROCESS;

END ARCHITECTURE sim;
