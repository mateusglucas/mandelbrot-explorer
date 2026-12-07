-- frame_dump + uart_tx: after start, mem_size bytes appear on TX in address order

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

LIBRARY vunit_lib;
	CONTEXT vunit_lib.vunit_context;

ENTITY tb_frame_dump IS
	GENERIC (
		runner_cfg : string;
		mem_size   : natural := 8;
		w_data     : natural := 8;
		clk_hz     : natural := 1_000_000;
		baud       : natural := 100_000
	);
END ENTITY tb_frame_dump;

ARCHITECTURE sim OF tb_frame_dump IS

	CONSTANT clk_period : time    := 1 us;
	CONSTANT bit_cycles : natural := clk_hz / baud;
	CONSTANT w_addr     : natural := bits_of(mem_size - 1);

	SIGNAL clk        : std_logic := '0';
	SIGNAL rst        : std_logic := '1';
	SIGNAL dump_start : std_logic := '0';
	SIGNAL active     : std_logic;

	SIGNAL rd_en   : std_logic;
	SIGNAL rd_addr : unsigned(w_addr - 1 DOWNTO 0);
	SIGNAL rd_data : std_logic_vector(w_data - 1 DOWNTO 0) := (OTHERS => '0');

	SIGNAL tx_start : std_logic;
	SIGNAL tx_data  : std_logic_vector(7 DOWNTO 0);
	SIGNAL tx_busy  : std_logic;
	SIGNAL tx       : std_logic;

	TYPE mem_t IS ARRAY(0 TO mem_size - 1) OF std_logic_vector(w_data - 1 DOWNTO 0);

	SIGNAL mem : mem_t;

BEGIN

	clk <= NOT clk AFTER clk_period / 2;

	PROCESS (clk) IS
	BEGIN

		IF RISING_EDGE(clk) THEN
			IF (rd_en = '1') THEN
				rd_data <= mem(TO_INTEGER(rd_addr));
			END IF;
		END IF;

	END PROCESS;

	DUT : ENTITY work.frame_dump
		GENERIC MAP (
			mem_size => mem_size, w_data => w_data, gap_cycles => 0
		)
		PORT MAP (
			clk      => clk,
			rst      => rst,
			start    => dump_start,
			active   => active,
			rd_en    => rd_en,
			rd_addr  => rd_addr,
			rd_data  => rd_data,
			tx_start => tx_start,
			tx_data  => tx_data,
			tx_busy  => tx_busy
		);

	U_TX : ENTITY work.uart_tx
		GENERIC MAP (
			clk_hz => clk_hz, baud => baud
		)
		PORT MAP (
			clk   => clk,
			rst   => rst,
			start => tx_start,
			data  => tx_data,
			busy  => tx_busy,
			tx    => tx
		);

	MAIN : PROCESS IS

		VARIABLE got : std_logic_vector(7 DOWNTO 0);

		PROCEDURE recv_byte (
			VARIABLE b : OUT std_logic_vector(7 DOWNTO 0)
		) IS
		BEGIN

			WAIT UNTIL tx = '0' FOR 50 us;
			check_equal(tx, '0', "saw start");

			FOR k IN 1 TO bit_cycles LOOP

				WAIT UNTIL RISING_EDGE(clk);

			END LOOP;

			FOR i IN 0 TO 7 LOOP

				FOR k IN 1 TO bit_cycles LOOP

					WAIT UNTIL RISING_EDGE(clk);

				END LOOP;

				b(i) := tx;

			END LOOP;

			FOR k IN 1 TO bit_cycles LOOP

				WAIT UNTIL RISING_EDGE(clk);

			END LOOP;

		END PROCEDURE recv_byte;

	BEGIN

		test_runner_setup(runner, runner_cfg);

		WHILE test_suite LOOP

			FOR i IN 0 TO mem_size - 1 LOOP

				mem(i) <= STD_LOGIC_VECTOR(to_unsigned(i * 17 + 3, w_data));

			END LOOP;

			rst <= '1';
			WAIT UNTIL RISING_EDGE(clk);
			WAIT UNTIL RISING_EDGE(clk);
			rst <= '0';
			WAIT UNTIL RISING_EDGE(clk);

			IF run("stream_all") THEN
				WAIT UNTIL FALLING_EDGE(clk);
				dump_start <= '1';
				WAIT UNTIL RISING_EDGE(clk);
				WAIT FOR 1 ns;
				check_equal(active, '1', "active after start");
				dump_start <= '0';

				FOR i IN 0 TO mem_size - 1 LOOP

					recv_byte(got);
					check_equal(got, STD_LOGIC_VECTOR(to_unsigned(i * 17 + 3, 8)),
	            "byte " & integer'image(i));

				END LOOP;

				WAIT UNTIL active = '0' FOR 200 us;
				check_equal(active, '0', "idle after dump");
			END IF;

		END LOOP;

		test_runner_cleanup(runner);

	END PROCESS;

END ARCHITECTURE sim;
