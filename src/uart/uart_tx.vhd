-- UART TX 8N1
-- Pulse start with data when busy=0; busy stays high for the full frame

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;

ENTITY uart_tx IS
	GENERIC (
		clk_hz : natural := 135_000_000;
		baud   : natural := 115_200
	);
	PORT (
		clk   : IN    std_logic;
		rst   : IN    std_logic;
		start : IN    std_logic;
		data  : IN    std_logic_vector(7 DOWNTO 0);
		busy  : OUT   std_logic;
		tx    : OUT   std_logic
	);
END ENTITY uart_tx;

ARCHITECTURE behavioral OF uart_tx IS

	CONSTANT cycles_bit : natural := clk_hz / baud;

	TYPE state_t IS (idle, send_bits);

	SIGNAL state   : state_t;
	SIGNAL cnt     : natural RANGE 0 TO cycles_bit - 1;
	SIGNAL bit_idx : natural RANGE 0 TO 9; -- start + 8 data + stop
	SIGNAL shift   : std_logic_vector(9 DOWNTO 0);
	SIGNAL busy_i  : std_logic;

BEGIN

	busy <= busy_i;
	tx   <= shift(0) WHEN busy_i = '1' ELSE
	        '1';

	PROCESS (clk) IS
	BEGIN

		IF RISING_EDGE(clk) THEN
			IF (rst = '1') THEN
				state   <= idle;
				busy_i  <= '0';
				cnt     <= 0;
				bit_idx <= 0;
				shift   <= (OTHERS => '1');
			ELSE

				CASE state IS

					WHEN idle =>

						IF (start = '1') THEN
							-- start(0), data(7:0), stop(1)
							shift   <= '1' & data & '0';
							bit_idx <= 0;
							cnt     <= 0;
							busy_i  <= '1';
							state   <= send_bits;
						END IF;

					WHEN send_bits =>

						IF (cnt < cycles_bit - 1) THEN
							cnt <= cnt + 1;
						ELSE
							cnt   <= 0;
							shift <= '1' & shift(9 DOWNTO 1);

							IF (bit_idx < 9) THEN
								bit_idx <= bit_idx + 1;
							ELSE
								busy_i <= '0';
								state  <= idle;
							END IF;
						END IF;

				END CASE;

			END IF;
		END IF;

	END PROCESS;

END ARCHITECTURE behavioral;
