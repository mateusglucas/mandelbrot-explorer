LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

ENTITY scheduler IS
	GENERIC (
		res_h     : natural := 320;
		res_v     : natural := 240;
		delta_idx : natural := 10
	);
	PORT (
		clk   : IN    std_logic;
		rst   : IN    std_logic;
		inc_x : IN    std_logic;
		dec_x : IN    std_logic;
		inc_y : IN    std_logic;
		dec_y : IN    std_logic;
		en    : IN    std_logic;
		row   : OUT   unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
		col   : OUT   unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
		valid : OUT   std_logic
	);
END ENTITY scheduler;

ARCHITECTURE behavioral OF scheduler IS

	TYPE state_type IS (idle, scan);

	SIGNAL state     : state_type;
	SIGNAL row_start : unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
	-- since the scan always increments row first, we don't need to store the start column,
	-- because the column never wraps around.
	SIGNAL row_end : unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
	SIGNAL col_end : unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);

	-- when both x and y are changed, we need two sequences of retangular scans
	SIGNAL next_state     : state_type;
	SIGNAL next_row_start : unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
	SIGNAL next_col_start : unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
	SIGNAL next_row_end   : unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
	SIGNAL next_col_end   : unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);

BEGIN

	valid <= '1' WHEN state = scan ELSE
	         '0';

	PROCESS (clk) IS

		VARIABLE x_changed : std_logic;
		VARIABLE y_changed : std_logic;

	BEGIN

		IF RISING_EDGE(clk) THEN
			IF (rst = '1') THEN
				row <= to_unsigned(0, bits_of(res_v - 1));
				col <= to_unsigned(0, bits_of(res_h - 1));

				row_start  <= to_unsigned(0, bits_of(res_v - 1));
				row_end    <= to_unsigned(res_v - 1, bits_of(res_v - 1));
				col_end    <= to_unsigned(res_h - 1, bits_of(res_h - 1));
				state      <= scan;
				next_state <= idle;
			ELSIF (en = '1') THEN

				CASE state IS

					WHEN idle =>

						x_changed := inc_x XOR dec_x;
						y_changed := inc_y XOR dec_y;

						IF (x_changed = '1' OR y_changed = '1') THEN
							state <= scan;
						ELSE
							state <= idle;
						END IF;

						IF (x_changed = '1') THEN
							row       <= to_unsigned(0, bits_of(res_v - 1));
							row_start <= to_unsigned(0, bits_of(res_v - 1));
							row_end   <= to_unsigned(res_v - 1, bits_of(res_v - 1));
							IF (inc_x = '1') THEN
								col     <= to_unsigned(res_h - delta_idx, bits_of(res_h - 1));
								col_end <= to_unsigned(res_h - 1, bits_of(res_h - 1));
							ELSE
								col     <= to_unsigned(0, bits_of(res_h - 1));
								col_end <= to_unsigned(delta_idx - 1, bits_of(res_h - 1));
							END IF;

							IF (y_changed = '1') THEN
								next_state <= scan;

								next_col_start <= to_unsigned(0, bits_of(res_h - 1));
								next_col_end   <= to_unsigned(res_h - 1, bits_of(res_h - 1));
								IF (inc_y = '1') THEN
									next_row_start <= to_unsigned(res_v - delta_idx, bits_of(res_v - 1));
									next_row_end   <= to_unsigned(res_v - 1, bits_of(res_v - 1));
								ELSE
									next_row_start <= to_unsigned(0, bits_of(res_v - 1));
									next_row_end   <= to_unsigned(delta_idx - 1, bits_of(res_v - 1));
								END IF;
							ELSE
								next_state <= idle;
							END IF;
						ELSIF (y_changed = '1') THEN
							col     <= to_unsigned(0, bits_of(res_h - 1));
							col_end <= to_unsigned(res_h - 1, bits_of(res_h - 1));
							IF (inc_y = '1') THEN
								row       <= to_unsigned(res_v - delta_idx, bits_of(res_v - 1));
								row_start <= to_unsigned(res_v - delta_idx, bits_of(res_v - 1));
								row_end   <= to_unsigned(res_v - 1, bits_of(res_v - 1));
							ELSE
								row       <= to_unsigned(0, bits_of(res_v - 1));
								row_start <= to_unsigned(0, bits_of(res_v - 1));
								row_end   <= to_unsigned(delta_idx - 1, bits_of(res_v - 1));
							END IF;
							next_state <= idle;
						END IF;

					WHEN scan =>

						IF (row = row_end) THEN
							IF (col = col_end) THEN
								row       <= next_row_start;
								col       <= next_col_start;
								row_start <= next_row_start;
								row_end   <= next_row_end;
								col_end   <= next_col_end;

								state      <= next_state;
								next_state <= idle;
							ELSE
								row <= row_start;
								col <= col + 1;
							END IF;
						ELSE
							row <= row + 1;
						END IF;

				END CASE;

			END IF;
		END IF;

	END PROCESS;

END ARCHITECTURE behavioral;
