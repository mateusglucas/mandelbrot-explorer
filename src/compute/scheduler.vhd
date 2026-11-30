-- Column-major scan (row fastest), one pixel per en.
-- full=1 (reset or zoom) walks every pixel.
-- A pan walks only the newly exposed strip, and only when the previous
-- pass was issued (done) and the pipeline has committed it (idle=1).
-- Any other restart walks the whole frame again, so a pan that lands
-- while pixels are still in flight cannot leave holes.
-- The en after the last pixel clears valid and raises done.

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

ENTITY scheduler IS
	GENERIC (
		res_h     : natural := 320;
		res_v     : natural := 240;
		delta_idx : natural := 8 -- pan step in pixels; must be <= both resolutions
	);
	PORT (
		clk   : IN    std_logic;
		rst   : IN    std_logic; -- restart; sample full/idle/pan with this pulse
		full  : IN    std_logic; -- 1: whole frame (global reset or zoom)
		idle  : IN    std_logic; -- 1: every issued pixel is already in memory
		inc_x : IN    std_logic;
		dec_x : IN    std_logic;
		inc_y : IN    std_logic;
		dec_y : IN    std_logic;
		en    : IN    std_logic;
		row   : OUT   unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
		col   : OUT   unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
		valid : OUT   std_logic;
		done  : OUT   std_logic
	);
END ENTITY scheduler;

ARCHITECTURE behavioral OF scheduler IS

	CONSTANT w_row : natural := bits_of(res_v - 1);
	CONSTANT w_col : natural := bits_of(res_h - 1);

	SIGNAL row_i   : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL col_i   : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL row_lo  : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL row_hi  : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL col_lo  : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL col_hi  : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL row_lo2 : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL row_hi2 : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL col_lo2 : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL col_hi2 : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL phase2  : std_logic;
	SIGNAL done_i  : std_logic;

BEGIN

	ASSERT (delta_idx >= 1) AND (delta_idx <= res_h) AND (delta_idx <= res_v)
		REPORT "scheduler delta_idx must lie in 1 .. min(res_h, res_v)"
		SEVERITY failure;

	row  <= row_i;
	col  <= col_i;
	done <= done_i;

	PROCESS (clk) IS

		VARIABLE pan_x_inc : boolean;
		VARIABLE pan_x_dec : boolean;
		VARIABLE pan_y_inc : boolean;
		VARIABLE pan_y_dec : boolean;
		VARIABLE arm       : boolean;
		VARIABLE has_b     : boolean;
		VARIABLE r0        : natural;
		VARIABLE r1        : natural;
		VARIABLE c0        : natural;
		VARIABLE c1        : natural;
		VARIABLE r0b       : natural;
		VARIABLE r1b       : natural;
		VARIABLE c0b       : natural;
		VARIABLE c1b       : natural;

	BEGIN

		IF RISING_EDGE(clk) THEN
			IF (rst = '1') THEN
				valid     <= '0';
				pan_x_inc := (inc_x = '1') AND (dec_x = '0');
				pan_x_dec := (dec_x = '1') AND (inc_x = '0');
				pan_y_inc := (inc_y = '1') AND (dec_y = '0');
				pan_y_dec := (dec_y = '1') AND (inc_y = '0');

				-- A partial strip is safe only on a committed frame. Zoom, reset,
				-- a pan that arrives mid-scan, and a pipeline that still holds
				-- pixels all fall back to the whole frame. Cancelling inc against
				-- dec on a committed frame moves nothing, so there is nothing to draw.
				arm := (full = '1') OR (done_i /= '1') OR (idle /= '1');

				IF (arm) THEN
					r0    := 0;
					r1    := res_v - 1;
					c0    := 0;
					c1    := res_h - 1;
					has_b := false;
				ELSIF (pan_x_inc OR pan_x_dec OR pan_y_inc OR pan_y_dec) THEN
					has_b := false;

					IF (pan_x_inc OR pan_x_dec) THEN
						r0 := 0;
						r1 := res_v - 1;

						IF (pan_x_inc) THEN
							c0 := res_h - delta_idx;
							c1 := res_h - 1;
						ELSE
							c0 := 0;
							c1 := delta_idx - 1;
						END IF;

						-- Second leg of an L: the new rows, skipping columns the
						-- first leg already covers. Empty when the column strip
						-- is already the full width.
						IF ((pan_y_inc OR pan_y_dec) AND (delta_idx < res_h)) THEN
							has_b := true;

							IF (pan_x_inc) THEN
								c0b := 0;
								c1b := res_h - delta_idx - 1;
							ELSE
								c0b := delta_idx;
								c1b := res_h - 1;
							END IF;

							IF (pan_y_inc) THEN
								r0b := res_v - delta_idx;
								r1b := res_v - 1;
							ELSE
								r0b := 0;
								r1b := delta_idx - 1;
							END IF;
						END IF;
					ELSE
						c0 := 0;
						c1 := res_h - 1;

						IF (pan_y_inc) THEN
							r0 := res_v - delta_idx;
							r1 := res_v - 1;
						ELSE
							r0 := 0;
							r1 := delta_idx - 1;
						END IF;
					END IF;
				ELSE
					done_i <= '1';
				END IF;

				IF (arm OR pan_x_inc OR pan_x_dec OR pan_y_inc OR pan_y_dec) THEN
					row_lo <= to_unsigned(r0, w_row);
					row_hi <= to_unsigned(r1, w_row);
					col_lo <= to_unsigned(c0, w_col);
					col_hi <= to_unsigned(c1, w_col);
					row_i  <= to_unsigned(r0, w_row);
					col_i  <= to_unsigned(c0, w_col);
					done_i <= '0';

					IF (has_b) THEN
						phase2  <= '1';
						row_lo2 <= to_unsigned(r0b, w_row);
						row_hi2 <= to_unsigned(r1b, w_row);
						col_lo2 <= to_unsigned(c0b, w_col);
						col_hi2 <= to_unsigned(c1b, w_col);
					ELSE
						phase2 <= '0';
					END IF;
				END IF;
			ELSIF (en = '1' AND done_i = '0') THEN
				IF (valid = '0') THEN
					row_i <= row_lo;
					col_i <= col_lo;
					valid <= '1';
				ELSIF (row_i = row_hi) THEN
					IF (col_i = col_hi) THEN
						IF (phase2 = '1') THEN
							row_i  <= row_lo2;
							col_i  <= col_lo2;
							row_lo <= row_lo2;
							row_hi <= row_hi2;
							col_lo <= col_lo2;
							col_hi <= col_hi2;
							phase2 <= '0';
						ELSE
							done_i <= '1';
							valid  <= '0';
						END IF;
					ELSE
						row_i <= row_lo;
						col_i <= col_i + 1;
					END IF;
				ELSE
					row_i <= row_i + 1;
				END IF;
			END IF;
		END IF;

	END PROCESS;

END ARCHITECTURE behavioral;
