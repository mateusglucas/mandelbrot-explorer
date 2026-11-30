-- VUnit testbench for navigator (2x pan + zoom counter)

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

LIBRARY vunit_lib;
	CONTEXT vunit_lib.vunit_context;

ENTITY tb_navigator IS
	GENERIC (
		runner_cfg	: string;
		k             : natural := 16;
		zoom_max      : natural := 5;
		ratio_fp      : integer := 256;
		delta_idx     : natural := 1
	);
END ENTITY tb_navigator;

ARCHITECTURE sim OF tb_navigator IS

	CONSTANT w_zoom		: natural                := bits_of(zoom_max);
	CONSTANT clk_period	: time                   := 10 ns;
	CONSTANT ratio_c       : signed(k - 1 DOWNTO 0) := to_signed(ratio_fp, k);
	CONSTANT delta_c       : signed(k - 1 DOWNTO 0) := resize(resize(ratio_c, k) * delta_idx, k);

	SIGNAL clk         : std_logic := '0';
	SIGNAL rst         : std_logic;
	SIGNAL inc_x       : std_logic;
	SIGNAL dec_x       : std_logic;
	SIGNAL inc_y       : std_logic;
	SIGNAL dec_y       : std_logic;
	SIGNAL inc_zoom    : std_logic;
	SIGNAL dec_zoom    : std_logic;
	SIGNAL load        : std_logic;
	SIGNAL center_x_in : signed(k - 1 DOWNTO 0);
	SIGNAL center_y_in : signed(k - 1 DOWNTO 0);
	SIGNAL zoom_in     : unsigned(w_zoom - 1 DOWNTO 0);
	SIGNAL center_x    : signed(k - 1 DOWNTO 0);
	SIGNAL center_y    : signed(k - 1 DOWNTO 0);
	SIGNAL zoom        : unsigned(w_zoom - 1 DOWNTO 0);

	FUNCTION step_of (
		CONSTANT z : natural
	) RETURN signed IS
	BEGIN

		RETURN shift_right(resize(DELTA_C, K), z);

	END FUNCTION step_of;

	PROCEDURE tick (
		SIGNAL clk_s : IN std_logic
	) IS
	BEGIN

		WAIT UNTIL rising_edge(clk_s);

	END PROCEDURE tick;

	PROCEDURE do_rst (
		SIGNAL rst_s   : OUT std_logic;
		SIGNAL inc_x_s : OUT std_logic;
		SIGNAL dec_x_s : OUT std_logic;
		SIGNAL inc_y_s : OUT std_logic;
		SIGNAL dec_y_s : OUT std_logic;
		SIGNAL inc_z_s : OUT std_logic;
		SIGNAL dec_z_s : OUT std_logic;
		SIGNAL load_s  : OUT std_logic;
		SIGNAL clk_s   : IN std_logic
	) IS
	BEGIN

		inc_x_s	<= '0';
		dec_x_s	<= '0';
		inc_y_s	<= '0';
		dec_y_s	<= '0';
		inc_z_s	<= '0';
		dec_z_s	<= '0';
		load_s     <= '0';
		rst_s      <= '1';
		tick(clk_s);
		rst_s      <= '0';
		WAIT FOR 1 ns;

	END PROCEDURE do_rst;

	PROCEDURE clear_cmds (
		SIGNAL inc_x_s : OUT std_logic;
		SIGNAL dec_x_s : OUT std_logic;
		SIGNAL inc_y_s : OUT std_logic;
		SIGNAL dec_y_s : OUT std_logic;
		SIGNAL inc_z_s : OUT std_logic;
		SIGNAL dec_z_s : OUT std_logic
	) IS
	BEGIN

		inc_x_s	<= '0';
		dec_x_s	<= '0';
		inc_y_s	<= '0';
		dec_y_s	<= '0';
		inc_z_s	<= '0';
		dec_z_s	<= '0';

	END PROCEDURE clear_cmds;

BEGIN

	DUT : ENTITY work.navigator
		GENERIC MAP (
			k           => k,
			zoom_max	=> zoom_max,
			delta_idx   => delta_idx,
			ratio       => RATIO_C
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
			load        => load,
			center_x_in => center_x_in,
			center_y_in => center_y_in,
			zoom_in     => zoom_in,
			center_x    => center_x,
			center_y    => center_y,
			offset_x    => OPEN,
			offset_y    => OPEN,
			zoom        => zoom
		);

	clk <= NOT clk AFTER clk_period / 2;

	PROCESS IS

		VARIABLE z : natural;

	BEGIN

		test_runner_setup(runner, runner_cfg);

		WHILE test_suite LOOP

			do_rst(rst, inc_x, dec_x, inc_y, dec_y, inc_zoom, dec_zoom, load, clk);

			IF run("after_rst") THEN
				check_equal(center_x, 0, "center_x after rst");
				check_equal(center_y, 0, "center_y after rst");
				check_equal(to_integer(zoom), 0, "zoom after rst");
			ELSIF run("pan_axes") THEN
				-- X and Y independent at zoom=0
				inc_x <= '1';
				tick(clk);
				clear_cmds(inc_x, dec_x, inc_y, dec_y, inc_zoom, dec_zoom);
				WAIT FOR 1 ns;
				check_equal(center_x, step_of(0), "inc_x");
				check_equal(center_y, 0, "y untouched");

				inc_y <= '1';
				tick(clk);
				clear_cmds(inc_x, dec_x, inc_y, dec_y, inc_zoom, dec_zoom);
				WAIT FOR 1 ns;
				check_equal(center_x, step_of(0), "x holds");
				check_equal(center_y, step_of(0), "inc_y");

				dec_x <= '1';
				tick(clk);
				clear_cmds(inc_x, dec_x, inc_y, dec_y, inc_zoom, dec_zoom);
				WAIT FOR 1 ns;
				check_equal(center_x, 0, "dec_x");
				check_equal(center_y, step_of(0), "y holds");
			ELSIF run("zoom_sat") THEN

				FOR i IN 1 TO zoom_max + 3 LOOP

					inc_zoom <= '1';
					tick(clk);

				END LOOP;

				clear_cmds(inc_x, dec_x, inc_y, dec_y, inc_zoom, dec_zoom);
				WAIT FOR 1 ns;
				check_equal(to_integer(zoom), zoom_max, "zoom sat high");

				FOR i IN 1 TO zoom_max + 3 LOOP

					dec_zoom <= '1';
					tick(clk);

				END LOOP;

				clear_cmds(inc_x, dec_x, inc_y, dec_y, inc_zoom, dec_zoom);
				WAIT FOR 1 ns;
				check_equal(to_integer(zoom), 0, "zoom sat low");
			ELSIF run("zoom_scales_pan") THEN
				-- zoom in once, then pan X: step must use new zoom
				inc_zoom <= '1';
				tick(clk);
				clear_cmds(inc_x, dec_x, inc_y, dec_y, inc_zoom, dec_zoom);
				WAIT FOR 1 ns;
				z        := to_integer(zoom);
				check_equal(z, 1, "zoom=1");

				inc_x <= '1';
				tick(clk);
				clear_cmds(inc_x, dec_x, inc_y, dec_y, inc_zoom, dec_zoom);
				WAIT FOR 1 ns;
				check_equal(center_x, step_of(z), "pan uses zoom");
				check_equal(center_y, 0, "y still 0");
			ELSIF run("simultaneous") THEN
				-- pan both axes and zoom same cycle
				inc_x       <= '1';
				inc_y       <= '1';
				inc_zoom	<= '1';
				tick(clk);
				clear_cmds(inc_x, dec_x, inc_y, dec_y, inc_zoom, dec_zoom);
				WAIT FOR 1 ns;
				-- zoom updates same cycle; pan reads zoom_i registered value
				-- pan uses zoom BEFORE this cycle's counter update (old zoom=0)
				check_equal(to_integer(zoom), 1, "zoom advanced");
				check_equal(center_x, step_of(0), "pan X used zoom=0");
				check_equal(center_y, step_of(0), "pan Y used zoom=0");
			ELSIF run("load_view") THEN
				center_x_in <= to_signed(1000, k);
				center_y_in <= to_signed(-200, k);
				zoom_in     <= to_unsigned(3, w_zoom);
				load        <= '1';
				tick(clk);
				load        <= '0';
				WAIT FOR 1 ns;
				check_equal(center_x, to_signed(1000, k), "loaded x");
				check_equal(center_y, to_signed(-200, k), "loaded y");
				check_equal(to_integer(zoom), 3, "loaded zoom");

				inc_x <= '1';
				tick(clk);
				clear_cmds(inc_x, dec_x, inc_y, dec_y, inc_zoom, dec_zoom);
				WAIT FOR 1 ns;
				check_equal(center_x, to_signed(1000, k) + step_of(3), "pan steps from the loaded center");
				check_equal(to_integer(zoom), 3, "zoom holds after pan");
			END IF;

		END LOOP;

		test_runner_cleanup(runner);

	END PROCESS;

END ARCHITECTURE sim;
