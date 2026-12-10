-- VUnit testbench for memory_offset (circular X/Y pixel offsets)

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

LIBRARY vunit_lib;
	CONTEXT vunit_lib.vunit_context;

ENTITY tb_memory_offset IS
	GENERIC (
		runner_cfg : string;
		res_h      : natural := 10;
		res_v      : natural := 8;
		delta_idx  : natural := 3
	);
END ENTITY tb_memory_offset;

ARCHITECTURE sim OF tb_memory_offset IS

	CONSTANT clk_period : time := 10 ns;

	SIGNAL clk      : std_logic := '0';
	SIGNAL rst      : std_logic := '1';
	SIGNAL inc_x    : std_logic := '0';
	SIGNAL dec_x    : std_logic := '0';
	SIGNAL inc_y    : std_logic := '0';
	SIGNAL dec_y    : std_logic := '0';
	SIGNAL inc_zoom : std_logic := '0';
	SIGNAL dec_zoom : std_logic := '0';
	SIGNAL offset_x : unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
	SIGNAL offset_y : unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);

	PROCEDURE tick (
		SIGNAL clk_s : IN std_logic
	) IS
	BEGIN

		WAIT UNTIL RISING_EDGE(clk_s);

	END PROCEDURE tick;

	PROCEDURE do_rst (
		SIGNAL rst_s   : OUT std_logic;
		SIGNAL inc_x_s : OUT std_logic;
		SIGNAL dec_x_s : OUT std_logic;
		SIGNAL inc_y_s : OUT std_logic;
		SIGNAL dec_y_s : OUT std_logic;
		SIGNAL inc_z_s : OUT std_logic;
		SIGNAL dec_z_s : OUT std_logic;
		SIGNAL clk_s   : IN  std_logic
	) IS
	BEGIN

		inc_x_s <= '0';
		dec_x_s <= '0';
		inc_y_s <= '0';
		dec_y_s <= '0';
		inc_z_s <= '0';
		dec_z_s <= '0';
		rst_s   <= '1';
		tick(clk_s);
		rst_s   <= '0';
		WAIT FOR 1 ns;

	END PROCEDURE do_rst;

BEGIN

	clk <= NOT clk AFTER clk_period / 2;

	DUT : ENTITY work.memory_offset
		GENERIC MAP (
			res_h     => res_h,
			res_v     => res_v,
			delta_idx => delta_idx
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
			offset_x => offset_x,
			offset_y => offset_y
		);

	MAIN : PROCESS IS

		VARIABLE exp_x : natural;
		VARIABLE exp_y : natural;

	BEGIN

		test_runner_setup(runner, runner_cfg);

		WHILE test_suite LOOP

			do_rst(rst, inc_x, dec_x, inc_y, dec_y, inc_zoom, dec_zoom, clk);

			IF run("after_rst") THEN
				check_equal(TO_INTEGER(offset_x), 0, "offset_x after rst");
				check_equal(TO_INTEGER(offset_y), 0, "offset_y after rst");
			ELSIF run("wrap_inc") THEN
				exp_x := 0;
				exp_y := 0;

				FOR n IN 1 TO res_h + 2 LOOP

					inc_x <= '1';
					inc_y <= '1';
					tick(clk);
					inc_x <= '0';
					inc_y <= '0';
					WAIT FOR 1 ns;

					exp_x := (exp_x + delta_idx) MOD res_h;
					exp_y := (exp_y + delta_idx) MOD res_v;
					check_equal(TO_INTEGER(offset_x), exp_x, "offset_x inc wrap");
					check_equal(TO_INTEGER(offset_y), exp_y, "offset_y inc wrap");

				END LOOP;

			ELSIF run("wrap_dec") THEN
				exp_x := 0;
				exp_y := 0;

				FOR n IN 1 TO res_h + 2 LOOP

					dec_x <= '1';
					dec_y <= '1';
					tick(clk);
					dec_x <= '0';
					dec_y <= '0';
					WAIT FOR 1 ns;

					exp_x := (exp_x + res_h - delta_idx) MOD res_h;
					exp_y := (exp_y + res_v - delta_idx) MOD res_v;
					check_equal(TO_INTEGER(offset_x), exp_x, "offset_x dec wrap");
					check_equal(TO_INTEGER(offset_y), exp_y, "offset_y dec wrap");

				END LOOP;

			ELSIF run("zoom_clears") THEN
				inc_x <= '1';
				inc_y <= '1';
				tick(clk);
				inc_x <= '0';
				inc_y <= '0';
				WAIT FOR 1 ns;
				check_equal(TO_INTEGER(offset_x), delta_idx MOD res_h, "offset_x non-zero");
				check_equal(TO_INTEGER(offset_y), delta_idx MOD res_v, "offset_y non-zero");

				inc_zoom <= '1';
				tick(clk);
				inc_zoom <= '0';
				WAIT FOR 1 ns;
				check_equal(TO_INTEGER(offset_x), 0, "inc_zoom clears offset_x");
				check_equal(TO_INTEGER(offset_y), 0, "inc_zoom clears offset_y");

				dec_x <= '1';
				dec_y <= '1';
				tick(clk);
				dec_x <= '0';
				dec_y <= '0';
				WAIT FOR 1 ns;

				dec_zoom <= '1';
				tick(clk);
				dec_zoom <= '0';
				WAIT FOR 1 ns;
				check_equal(TO_INTEGER(offset_x), 0, "dec_zoom clears offset_x");
				check_equal(TO_INTEGER(offset_y), 0, "dec_zoom clears offset_y");
			ELSIF run("simultaneous_cancel") THEN
				inc_x <= '1';
				tick(clk);
				inc_x <= '0';
				WAIT FOR 1 ns;
				exp_x := TO_INTEGER(offset_x);

				inc_x <= '1';
				dec_x <= '1';
				tick(clk);
				inc_x <= '0';
				dec_x <= '0';
				WAIT FOR 1 ns;
				check_equal(TO_INTEGER(offset_x), exp_x, "inc+dec cancels");
			END IF;

		END LOOP;

		test_runner_cleanup(runner);

	END PROCESS;

END ARCHITECTURE sim;
