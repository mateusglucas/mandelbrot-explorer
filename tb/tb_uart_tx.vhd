-- uart_tx smoke: start a byte and sample the serial line

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;

LIBRARY vunit_lib;
	CONTEXT vunit_lib.vunit_context;

ENTITY tb_uart_tx IS
	GENERIC (
		runner_cfg : string;
		clk_hz     : natural := 1_000_000;
		baud       : natural := 100_000
	);
END ENTITY tb_uart_tx;

ARCHITECTURE sim OF tb_uart_tx IS

	CONSTANT clk_period : time    := 1 us;
	CONSTANT bit_cycles : natural := clk_hz / baud;

	SIGNAL clk   : std_logic                    := '0';
	SIGNAL rst   : std_logic                    := '1';
	SIGNAL start : std_logic                    := '0';
	SIGNAL data  : std_logic_vector(7 DOWNTO 0) := (OTHERS => '0');
	SIGNAL busy  : std_logic;
	SIGNAL tx    : std_logic;

BEGIN

	clk <= NOT clk AFTER clk_period / 2;

	DUT : ENTITY work.uart_tx
		GENERIC MAP (
			clk_hz => clk_hz, baud => baud
		)
		PORT MAP (
			clk   => clk,
			rst   => rst,
			start => start,
			data  => data,
			busy  => busy,
			tx    => tx
		);

	MAIN : PROCESS IS

		VARIABLE got : std_logic_vector(7 DOWNTO 0);

	BEGIN

		test_runner_setup(runner, runner_cfg);

		WHILE test_suite LOOP

			rst <= '1';
			WAIT UNTIL RISING_EDGE(clk);
			WAIT UNTIL RISING_EDGE(clk);
			rst <= '0';
			WAIT UNTIL RISING_EDGE(clk);

			IF run("send_0xA5") THEN
				data  <= x"A5";
				WAIT UNTIL FALLING_EDGE(clk);
				start <= '1';
				WAIT UNTIL RISING_EDGE(clk);
				WAIT FOR 1 ns;
				check_equal(busy, '1', "busy after start");
				start <= '0';

				-- sample mid start bit (already partway through first bit)
				FOR k IN 1 TO bit_cycles / 2 LOOP

					WAIT UNTIL RISING_EDGE(clk);

				END LOOP;

				WAIT FOR 1 ns;
				check_equal(tx, '0', "start bit");

				FOR i IN 0 TO 7 LOOP

					FOR k IN 1 TO bit_cycles LOOP

						WAIT UNTIL RISING_EDGE(clk);

					END LOOP;

					WAIT FOR 1 ns;
					got(i) := tx;

				END LOOP;

				check_equal(got, std_logic_vector'(x"A5"), "data bits");

				FOR k IN 1 TO bit_cycles LOOP

					WAIT UNTIL RISING_EDGE(clk);

				END LOOP;

				WAIT FOR 1 ns;
				check_equal(tx, '1', "stop bit");

				WAIT UNTIL busy = '0' FOR 20 us;
				check_equal(busy, '0', "idle after frame");
			END IF;

		END LOOP;

		test_runner_cleanup(runner);

	END PROCESS;

END ARCHITECTURE sim;
