-- Navigator elaborated with the project configuration in work.config.
-- The navigator assert fails this test when the pan step is not exact.

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.config.ALL;
	USE work.utils.ALL;

LIBRARY vunit_lib;
	CONTEXT vunit_lib.vunit_context;

ENTITY tb_board IS
	GENERIC (
		runner_cfg : string
	);
END ENTITY tb_board;

ARCHITECTURE sim OF tb_board IS

	CONSTANT w_zoom : natural := bits_of(zoom_max);

	SIGNAL clk      : std_logic := '0';
	SIGNAL rst      : std_logic := '1';
	SIGNAL center_x : signed(k - 1 DOWNTO 0);
	SIGNAL center_y : signed(k - 1 DOWNTO 0);
	SIGNAL zoom     : unsigned(w_zoom - 1 DOWNTO 0);

BEGIN

	clk <= NOT clk AFTER 5 ns;

	DUT : ENTITY work.navigator
		GENERIC MAP (
			k         => k,
			zoom_max  => zoom_max,
			delta_idx => delta_idx_c,
			ratio     => ratio_c
		)
		PORT MAP (
			clk         => clk,
			rst         => rst,
			inc_x       => '0',
			dec_x       => '0',
			inc_y       => '0',
			dec_y       => '0',
			inc_zoom    => '0',
			dec_zoom    => '0',
			load        => '0',
			center_x_in => (OTHERS => '0'),
			center_y_in => (OTHERS => '0'),
			zoom_in     => (OTHERS => '0'),
			center_x    => center_x,
			center_y    => center_y,
			offset_x    => OPEN,
			offset_y    => OPEN,
			zoom        => zoom
		);

	PROCESS IS
	BEGIN

		test_runner_setup(runner, runner_cfg);

		IF run("pan_step") THEN
			WAIT UNTIL rising_edge(clk);
			rst <= '0';
			WAIT UNTIL rising_edge(clk);
		END IF;

		test_runner_cleanup(runner);

	END PROCESS;

END ARCHITECTURE sim;
