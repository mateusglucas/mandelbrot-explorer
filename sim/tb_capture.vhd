-- Simulate mandelbrot_core at the board resolution and write one frame.
-- Stop when the scheduler has issued every pixel and the pipeline has
-- committed it, then read the framebuffer through the same port as video
-- and color it with the palette ROM.
--
--   ghdl -r --std=08 tb_capture -gre=-0.75 -gim=0.1 -gview_zoom=4
-- writes sim/out/mandelbrot.ppm (ASCII P3).
-- re/im are decimal strings for the complex center.
-- view_zoom is the hardware shift, 0 .. zoom_max.

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.config.ALL;
	USE work.utils.ALL;
	USE std.textio.ALL;
	USE std.env.ALL;

ENTITY tb_capture IS
	GENERIC (
		re        : string  := "0";
		im        : string  := "0";
		view_zoom : natural := 0;
		ppm_path  : string  := "sim/out/mandelbrot.ppm"
	);
END ENTITY tb_capture;

ARCHITECTURE sim OF tb_capture IS

	CONSTANT res_h    : natural := 320;
	CONSTANT res_v    : natural := 240;
	CONSTANT max_iter : natural := 255;
	CONSTANT w_data   : natural := 8;
	CONSTANT w_row    : natural := bits_of(res_v - 1);
	CONSTANT w_col    : natural := bits_of(res_h - 1);

	SIGNAL clk      : std_logic := '0';
	SIGNAL rst      : std_logic := '1';
	SIGNAL inc_x    : std_logic := '0';
	SIGNAL dec_x    : std_logic := '0';
	SIGNAL inc_y    : std_logic := '0';
	SIGNAL dec_y    : std_logic := '0';
	SIGNAL inc_zoom : std_logic := '0';
	SIGNAL dec_zoom : std_logic := '0';
	SIGNAL rd_en    : std_logic := '0';
	SIGNAL rd_row   : unsigned(w_row - 1 DOWNTO 0) := (OTHERS => '0');
	SIGNAL rd_col   : unsigned(w_col - 1 DOWNTO 0) := (OTHERS => '0');
	SIGNAL rd_data  : std_logic_vector(w_data - 1 DOWNTO 0);
	SIGNAL rgb      : std_logic_vector(23 DOWNTO 0);

	SIGNAL frame_ready : std_logic;
	SIGNAL load_view   : std_logic := '0';
	SIGNAL view_x      : signed(k - 1 DOWNTO 0);
	SIGNAL view_y      : signed(k - 1 DOWNTO 0);
	SIGNAL view_z      : unsigned(bits_of(zoom_max) - 1 DOWNTO 0);

	FUNCTION parse_real (
		s : string
	) RETURN real IS

		VARIABLE v         : real    := 0.0;
		VARIABLE sign      : real    := 1.0;
		VARIABLE frac      : real    := 0.1;
		VARIABLE seen_dot  : boolean := false;
		VARIABLE i         : integer := s'LOW;
		VARIABLE c         : character;

	BEGIN

		IF (s'LENGTH = 0) THEN
			RETURN 0.0;
		END IF;

		IF (s(i) = '-') THEN
			sign := -1.0;
			i    := i + 1;
		ELSIF (s(i) = '+') THEN
			i := i + 1;
		END IF;

		WHILE i <= s'HIGH LOOP

			c := s(i);

			IF (c = '.') THEN
				seen_dot := true;
			ELSIF (c >= '0') AND (c <= '9') THEN
				IF seen_dot THEN
					v    := v + REAL(CHARACTER'POS(c) - CHARACTER'POS('0')) * frac;
					frac := frac / 10.0;
				ELSE
					v := v * 10.0 + REAL(CHARACTER'POS(c) - CHARACTER'POS('0'));
				END IF;
			ELSE
				REPORT "coordinate must be a decimal number, got '" & s & "'" SEVERITY failure;
			END IF;

			i := i + 1;

		END LOOP;

		RETURN sign * v;

	END FUNCTION parse_real;

	-- Q4.32. Bit i has weight 2^(i-32). Magnitudes at or above 8 saturate.
	FUNCTION real_to_q (
		v : real
	) RETURN signed IS

		VARIABLE neg : boolean;
		VARIABLE mag : real;
		VARIABLE acc : signed(k - 1 DOWNTO 0);
		VARIABLE w   : real;

	BEGIN

		neg := v < 0.0;
		mag := ABS(v);

		IF (mag >= 8.0) THEN
			mag := 8.0 - 1.0 / 2.0 ** 32;
		END IF;

		mag := mag + 0.5 / 2.0 ** 32;

		IF (mag >= 8.0) THEN
			mag := 8.0 - 1.0 / 2.0 ** 32;
		END IF;

		acc := (OTHERS => '0');
		w   := 4.0;

		FOR i IN 34 DOWNTO 0 LOOP

			IF (mag >= w) THEN
				acc(i) := '1';
				mag    := mag - w;
			END IF;

			w := w / 2.0;

		END LOOP;

		IF neg THEN
			acc := -acc;
		END IF;

		RETURN acc;

	END FUNCTION real_to_q;

BEGIN

	ASSERT view_zoom <= zoom_max
		REPORT "view_zoom must be 0 .. zoom_max"
		SEVERITY failure;

	ASSERT real_to_q(-0.75) = signed'(x"F40000000")
		REPORT "Q4.32 conversion of -0.75"
		SEVERITY failure;

	ASSERT real_to_q(parse_real("-0.75")) = signed'(x"F40000000")
		REPORT "decimal parse of -0.75"
		SEVERITY failure;

	view_x <= real_to_q(parse_real(re));
	view_y <= real_to_q(parse_real(im));
	view_z <= to_unsigned(view_zoom, view_z'LENGTH);

	clk <= NOT clk AFTER 5 ns;

	DUT : ENTITY work.mandelbrot_core
		GENERIC MAP (
			k         => k,
			res_h     => res_h,
			res_v     => res_v,
			max_iter  => max_iter,
			zoom_max  => zoom_max,
			w_data    => w_data,
			delta_idx => delta_idx_c,
			ratio     => ratio_c
		)
		PORT MAP (
			clk      => clk,
			rst      => rst,
			inc_x    => inc_x,
			dec_x    => dec_x,
			inc_y    => inc_y,
			dec_y    => dec_y,
			inc_zoom => inc_zoom,
			dec_zoom    => dec_zoom,
			load_view   => load_view,
			view_x      => view_x,
			view_y      => view_y,
			view_zoom   => view_z,
			zoom_out    => OPEN,
			frame_ready => frame_ready,
			clk_rd   => clk,
			rd_en    => rd_en,
			rd_row   => rd_row,
			rd_col   => rd_col,
			rd_data  => rd_data
		);

	PAL : ENTITY work.palette
		PORT MAP (
			clk  => clk,
			iter => rd_data,
			rgb  => rgb
		);

	PROCESS IS

		FILE ppm       : text;
		VARIABLE status : file_open_status;
		VARIABLE l      : line;
		VARIABLE n      : natural;

	BEGIN

		REPORT "capture re=" & re & " im=" & im & " zoom=" & integer'image(view_zoom) SEVERITY note;
		WAIT UNTIL rising_edge(clk);
		WAIT UNTIL rising_edge(clk);
		rst       <= '0';
		load_view <= '1';
		WAIT UNTIL rising_edge(clk);
		load_view <= '0';
		n         := 0;

		LOOP

			WAIT UNTIL rising_edge(clk);
			WAIT FOR 1 ns;
			n := n + 1;

			IF (frame_ready = '1') THEN
				EXIT;
			END IF;

			IF (n MOD 1000000 = 0) THEN
				REPORT integer'image(n) & " cycles, frame not ready" SEVERITY note;
			END IF;

			IF (n > 80000000) THEN
				REPORT "frame did not finish" SEVERITY failure;
			END IF;

		END LOOP;

		REPORT "frame ready after " & integer'image(n) & " cycles" SEVERITY note;

		file_open(status, ppm, ppm_path, write_mode);

		IF (status /= open_ok) THEN
			REPORT "cannot open " & ppm_path SEVERITY failure;
		END IF;

		rd_en <= '1';
		write(l, string'("P3"));
		writeline(ppm, l);
		write(l, res_h);
		write(l, character'(' '));
		write(l, res_v);
		writeline(ppm, l);
		write(l, integer'(255));
		writeline(ppm, l);

		FOR r IN 0 TO res_v - 1 LOOP

			FOR c IN 0 TO res_h - 1 LOOP

				rd_row <= to_unsigned(r, w_row);
				rd_col <= to_unsigned(c, w_col);

				-- calc_addr (2) + memory (1); one extra, then palette
				FOR beat IN 1 TO 5 LOOP

					WAIT UNTIL rising_edge(clk);

				END LOOP;

				WAIT FOR 1 ns;
				write(l, to_integer(unsigned(rgb(23 DOWNTO 16))));
				write(l, character'(' '));
				write(l, to_integer(unsigned(rgb(15 DOWNTO 8))));
				write(l, character'(' '));
				write(l, to_integer(unsigned(rgb(7 DOWNTO 0))));
				writeline(ppm, l);

			END LOOP;

		END LOOP;

		REPORT "wrote " & ppm_path SEVERITY note;
		finish(0);

	END PROCESS;

END ARCHITECTURE sim;
