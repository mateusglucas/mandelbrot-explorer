-- Address of a pixel in the framebuffer, with a circular scroll offset:
--   row_mem = (row + offset_row) mod RES_V
--   col_mem = (col + offset_col) mod RES_H
--   addr    = RES_H * row_mem + col_mem
-- The mod is a single conditional subtract, which is exact because both
-- addends are smaller than the resolution, so the sum never wraps twice.

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

ENTITY calc_addr IS
	GENERIC (
		res_h	: natural := 320;
		res_v	: natural := 240
	);
	PORT (
		clk        : IN    std_logic;
		rst        : IN    std_logic;
		en         : IN    std_logic;
		valid_in   : IN    std_logic;
		row        : IN    unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
		col        : IN    unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
		offset_row : IN    unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
		offset_col : IN    unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
		addr       : OUT   unsigned(bits_of(res_h * res_v - 1) - 1 DOWNTO 0);
		valid_out  : OUT   std_logic
	);
END ENTITY calc_addr;

ARCHITECTURE structural OF calc_addr IS

	SIGNAL valid_r : std_logic_vector(1 DOWNTO 0);

	CONSTANT w_addr : natural := bits_of(res_h * res_v - 1);

	SIGNAL row_mem : unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
	SIGNAL col_mem : unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);

BEGIN

	valid_out <= valid_r(1);

	PROCESS (clk) IS

		VARIABLE row_sum : unsigned(bits_of(2 * (res_v - 1)) - 1 DOWNTO 0);
		VARIABLE col_sum : unsigned(bits_of(2 * (res_h - 1)) - 1 DOWNTO 0);

	BEGIN

		IF RISING_EDGE(clk) THEN
			IF (rst = '1') THEN
				valid_r <= (OTHERS => '0');
			ELSIF (en = '1') THEN
				-- first stage: add offset
				row_sum := resize(row, bits_of(2 * (res_v - 1))) + resize(offset_row, bits_of(2 * (res_v - 1)));
				col_sum := resize(col, bits_of(2 * (res_h - 1))) + resize(offset_col, bits_of(2 * (res_h - 1)));

				IF (row_sum >= res_v) THEN
					row_sum := row_sum - to_unsigned(res_v, bits_of(2 * (res_v - 1)));
				END IF;

				IF (col_sum >= res_h) THEN
					col_sum := col_sum - to_unsigned(res_h, bits_of(2 * (res_h - 1)));
				END IF;

				row_mem    <= resize(row_sum, bits_of(res_v - 1));
				col_mem    <= resize(col_sum, bits_of(res_h - 1));
				valid_r(0) <= valid_in;

				-- second stage: calculate address
				addr       <= resize(to_unsigned(res_h, bits_of(res_h)) * row_mem, w_addr) + resize(col_mem, w_addr);
				valid_r(1) <= valid_r(0);
			END IF;
		END IF;

	END PROCESS;

END ARCHITECTURE structural;
