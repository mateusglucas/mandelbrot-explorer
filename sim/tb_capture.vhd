-- Simulate mandelbrot_core at the board resolution and write one frame.
-- Stop when the scheduler has issued every pixel and the pipeline has
-- committed it, then read the framebuffer through the same port as video
-- and color it with the palette ROM.
--
--   ghdl -r --std=08 tb_capture
-- writes sim/out/mandelbrot.ppm (ASCII P3).

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.config.ALL;
	USE work.utils.ALL;
	USE std.textio.ALL;
	USE std.env.ALL;

ENTITY tb_capture IS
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

BEGIN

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
			dec_zoom => dec_zoom,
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

		REPORT "capture started" SEVERITY note;
		WAIT UNTIL rising_edge(clk);
		WAIT UNTIL rising_edge(clk);
		rst <= '0';
		n   := 0;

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

		file_open(status, ppm, "sim/out/mandelbrot.ppm", write_mode);

		IF (status /= open_ok) THEN
			REPORT "cannot open sim/out/mandelbrot.ppm" SEVERITY failure;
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

		REPORT "wrote sim/out/mandelbrot.ppm" SEVERITY note;
		finish(0);

	END PROCESS;

END ARCHITECTURE sim;
