-- frame_dump + calc_addr + memory + uart_tx: screen-order bytes with offset

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

LIBRARY vunit_lib;
	CONTEXT vunit_lib.vunit_context;

ENTITY tb_frame_dump IS
	GENERIC (
		runner_cfg : string;
		res_h      : natural := 4;
		res_v      : natural := 3;
		w_data     : natural := 8;
		clk_hz     : natural := 1_000_000;
		baud       : natural := 100_000;
		off_row    : natural := 1;
		off_col    : natural := 2
	);
END ENTITY tb_frame_dump;

ARCHITECTURE sim OF tb_frame_dump IS

	CONSTANT clk_period : time    := 1 us;
	CONSTANT bit_cycles : natural := clk_hz / baud;
	CONSTANT mem_size   : natural := res_h * res_v;
	CONSTANT w_addr     : natural := bits_of(mem_size - 1);
	CONSTANT w_row      : natural := bits_of(res_v - 1);
	CONSTANT w_col      : natural := bits_of(res_h - 1);

	SIGNAL clk        : std_logic := '0';
	SIGNAL rst        : std_logic := '1';
	SIGNAL dump_start : std_logic := '0';
	SIGNAL active     : std_logic;

	SIGNAL rd_en   : std_logic;
	SIGNAL rd_row  : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL rd_col  : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL rd_addr : unsigned(w_addr - 1 DOWNTO 0);
	SIGNAL rd_data : std_logic_vector(w_data - 1 DOWNTO 0);

	SIGNAL tx_start : std_logic;
	SIGNAL tx_data  : std_logic_vector(7 DOWNTO 0);
	SIGNAL tx_busy  : std_logic;
	SIGNAL tx       : std_logic;

	SIGNAL wr_en   : std_logic := '0';
	SIGNAL wr_addr : unsigned(w_addr - 1 DOWNTO 0) := (OTHERS => '0');
	SIGNAL wr_data : std_logic_vector(w_data - 1 DOWNTO 0) := (OTHERS => '0');

BEGIN

	clk <= NOT clk AFTER clk_period / 2;

	U_ADDR : ENTITY work.calc_addr
		GENERIC MAP (
			res_h => res_h, res_v => res_v
		)
		PORT MAP (
			clk        => clk,
			rst        => rst,
			en         => rd_en,
			valid_in   => rd_en,
			row        => rd_row,
			col        => rd_col,
			offset_row => to_unsigned(off_row, w_row),
			offset_col => to_unsigned(off_col, w_col),
			addr       => rd_addr,
			valid_out  => OPEN
		);

	U_MEM : ENTITY work.memory
		GENERIC MAP (
			w_data => w_data, mem_size => mem_size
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

	DUT : ENTITY work.frame_dump
		GENERIC MAP (
			res_h => res_h, res_v => res_v, w_data => w_data,
			rd_latency => 3, gap_cycles => 0
		)
		PORT MAP (
			clk      => clk,
			rst      => rst,
			start    => dump_start,
			active   => active,
			rd_en    => rd_en,
			rd_row   => rd_row,
			rd_col   => rd_col,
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
		VARIABLE exp : integer;
		VARIABLE rr  : integer;
		VARIABLE cc  : integer;

		PROCEDURE recv_byte (
			VARIABLE b : OUT std_logic_vector(7 DOWNTO 0)
		) IS
		BEGIN

			WAIT UNTIL tx = '0' FOR 200 us;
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

		PROCEDURE poke (
			CONSTANT a : integer;
			CONSTANT v : integer
		) IS
		BEGIN

			wr_addr <= to_unsigned(a, w_addr);
			wr_data <= STD_LOGIC_VECTOR(to_unsigned(v, w_data));
			wr_en   <= '1';
			WAIT UNTIL RISING_EDGE(clk);
			wr_en <= '0';
			WAIT UNTIL RISING_EDGE(clk);

		END PROCEDURE poke;

	BEGIN

		test_runner_setup(runner, runner_cfg);

		WHILE test_suite LOOP

			rst <= '1';
			WAIT UNTIL RISING_EDGE(clk);
			WAIT UNTIL RISING_EDGE(clk);
			rst <= '0';
			WAIT UNTIL RISING_EDGE(clk);

			-- physical mem[res_h*((r+off_row) mod res_v) + ((c+off_col) mod res_h)] = 16*r+c+1
			FOR r IN 0 TO res_v - 1 LOOP

				FOR c IN 0 TO res_h - 1 LOOP

					rr := (r + off_row) MOD res_v;
					cc := (c + off_col) MOD res_h;
					poke(rr * res_h + cc, 16 * r + c + 1);

				END LOOP;

			END LOOP;

			IF run("stream_screen_order") THEN
				WAIT UNTIL FALLING_EDGE(clk);
				dump_start <= '1';
				WAIT UNTIL RISING_EDGE(clk);
				WAIT FOR 1 ns;
				check_equal(active, '1', "active after start");
				dump_start <= '0';

				FOR r IN 0 TO res_v - 1 LOOP

					FOR c IN 0 TO res_h - 1 LOOP

						recv_byte(got);
						exp := 16 * r + c + 1;
						check_equal(got, STD_LOGIC_VECTOR(to_unsigned(exp, 8)),
				      "pixel (" & integer'image(r) & "," & integer'image(c) & ")");

					END LOOP;

				END LOOP;

				WAIT UNTIL active = '0' FOR 1 ms;
				check_equal(active, '0', "idle after dump");
			END IF;

		END LOOP;

		test_runner_cleanup(runner);

	END PROCESS;

END ARCHITECTURE sim;
