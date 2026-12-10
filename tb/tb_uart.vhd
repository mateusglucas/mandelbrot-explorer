-- VUnit testbench for uart wrapper (uart_rx + commands + en gating)

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;

LIBRARY vunit_lib;
	CONTEXT vunit_lib.vunit_context;

ENTITY tb_uart IS
	GENERIC (
		runner_cfg : string;
		clk_hz     : natural := 1_000_000;
		baud       : natural := 100_000
	);
END ENTITY tb_uart;

ARCHITECTURE sim OF tb_uart IS

	CONSTANT clk_period : time    := 1 us;
	CONSTANT bit_cycles : natural := clk_hz / baud;

	SIGNAL clk      : std_logic := '0';
	SIGNAL rst      : std_logic := '1';
	SIGNAL en       : std_logic := '1';
	SIGNAL rx       : std_logic := '1';
	SIGNAL inc_x    : std_logic;
	SIGNAL dec_x    : std_logic;
	SIGNAL inc_y    : std_logic;
	SIGNAL dec_y    : std_logic;
	SIGNAL inc_zoom : std_logic;
	SIGNAL dec_zoom : std_logic;
	SIGNAL reset_o  : std_logic;

	SIGNAL capture_en   : std_logic := '0';
	SIGNAL seen_inc_x   : std_logic := '0';
	SIGNAL seen_inc_z   : std_logic := '0';
	SIGNAL seen_any_cmd : std_logic := '0';

	PROCEDURE send_byte (
		SIGNAL c    : IN  std_logic;
		SIGNAL line : OUT std_logic;
		CONSTANT b  : IN  std_logic_vector(7 DOWNTO 0)
	) IS
	BEGIN

		WAIT UNTIL RISING_EDGE(c);
		line <= '0';

		FOR k IN 1 TO BIT_CYCLES LOOP

			WAIT UNTIL RISING_EDGE(c);

		END LOOP;

		FOR i IN 0 TO 7 LOOP

			line <= b(i);

			FOR k IN 1 TO BIT_CYCLES LOOP

				WAIT UNTIL RISING_EDGE(c);

			END LOOP;

		END LOOP;

		line <= '1';

		FOR k IN 1 TO BIT_CYCLES LOOP

			WAIT UNTIL RISING_EDGE(c);

		END LOOP;

	END PROCEDURE send_byte;

BEGIN

	clk <= NOT clk AFTER clk_period / 2;

	DUT : ENTITY work.uart
		GENERIC MAP (
			clk_hz => clk_hz,
			baud   => baud
		)
		PORT MAP (
			clk      => clk,
			rst      => rst,
			en       => en,
			rx       => rx,
			inc_x    => inc_x,
			dec_x    => dec_x,
			inc_y    => inc_y,
			dec_y    => dec_y,
			inc_zoom => inc_zoom,
			dec_zoom => dec_zoom,
			reset    => reset_o
		);

	PROCESS (clk) IS
	BEGIN

		IF RISING_EDGE(clk) THEN
			IF (capture_en = '0') THEN
				seen_inc_x   <= '0';
				seen_inc_z   <= '0';
				seen_any_cmd <= '0';
			ELSE
				IF (inc_x = '1') THEN
					seen_inc_x <= '1';
				END IF;
				IF (inc_zoom = '1') THEN
					seen_inc_z <= '1';
				END IF;
				IF ((inc_x OR dec_x OR inc_y OR dec_y OR inc_zoom OR dec_zoom OR reset_o) = '1') THEN
					seen_any_cmd <= '1';
				END IF;
			END IF;
		END IF;

	END PROCESS;

	MAIN : PROCESS IS
	BEGIN

		test_runner_setup(runner, runner_cfg);

		WHILE test_suite LOOP

			rx         <= '1';
			en         <= '1';
			capture_en <= '0';
			rst        <= '1';
			WAIT FOR 4 * clk_period;
			rst        <= '0';
			WAIT FOR 4 * clk_period;

			IF run("enabled_decodes_key") THEN
				capture_en <= '1';
				send_byte(clk, rx, STD_LOGIC_VECTOR(TO_UNSIGNED(CHARACTER'POS('d'), 8)));
				WAIT FOR 4 * clk_period;
				check_equal(seen_inc_x, '1', "'d' should pulse inc_x");
				capture_en <= '0';
				WAIT FOR clk_period;
			ELSIF run("disabled_blocks_key") THEN
				en         <= '0';
				capture_en <= '1';
				send_byte(clk, rx, STD_LOGIC_VECTOR(TO_UNSIGNED(CHARACTER'POS('d'), 8)));
				WAIT FOR 4 * clk_period;
				check_equal(seen_any_cmd, '0', "en=0 must suppress nav pulses");
				capture_en <= '0';
				WAIT FOR clk_period;
			ELSIF run("reenable_works") THEN
				en         <= '0';
				capture_en <= '1';
				send_byte(clk, rx, STD_LOGIC_VECTOR(TO_UNSIGNED(CHARACTER'POS('e'), 8)));
				WAIT FOR 4 * clk_period;
				check_equal(seen_any_cmd, '0', "suppressed while en=0");

				en         <= '1';
				WAIT FOR 2 * clk_period;
				send_byte(clk, rx, STD_LOGIC_VECTOR(TO_UNSIGNED(CHARACTER'POS('e'), 8)));
				WAIT FOR 4 * clk_period;
				check_equal(seen_inc_z, '1', "'e' should pulse inc_zoom after re-enable");
				capture_en <= '0';
				WAIT FOR clk_period;
			END IF;

		END LOOP;

		test_runner_cleanup(runner);

	END PROCESS;

END ARCHITECTURE sim;
