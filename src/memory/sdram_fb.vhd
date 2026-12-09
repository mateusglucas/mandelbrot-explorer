-- Framebuffer on nand2mario Tang Nano 20K SDRAM controller (byte R/W).
-- Arbiter: refresh > pixel write > line fill.
-- Command handshake: pulse rd/wr/refresh one cycle, then wait busy↑ then busy↓
-- (or data_ready on reads). Dual line buffers for video.
--
-- Circular offsets (same mapping as calc_addr): FB stores mem_row/mem_col.
-- Line fill bursts one memory row for screen req_row:
--   mem_row = (req_row + offset_y) mod fb_v
-- Readout rotates the line buffer by offset_x:
--   mem_col = (rd_col + offset_x) mod fb_h
-- fb_h must be a multiple of 4 (32-bit line-buffer words).

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

ENTITY sdram_fb IS
	GENERIC (
		fb_h       : natural := 640;
		fb_v       : natural := 480;
		w_data     : natural := 8;
		clk_hz     : natural := 64_800_000;
		refresh_us : natural := 15
	);
	PORT (
		clk       : IN    std_logic;
		clk_sdram : IN    std_logic;
		rst_n     : IN    std_logic;
		init_done : OUT   std_logic;

		wr_ready : OUT   std_logic;
		wr_en    : IN    std_logic;
		wr_addr  : IN    unsigned(bits_of(fb_h * fb_v - 1) - 1 DOWNTO 0);
		wr_data  : IN    std_logic_vector(w_data - 1 DOWNTO 0);

		-- circular scroll offsets (clk domain; same as compute writes)
		offset_x : IN    unsigned(bits_of(fb_h - 1) - 1 DOWNTO 0);
		offset_y : IN    unsigned(bits_of(fb_v - 1) - 1 DOWNTO 0);

		clk_rd  : IN    std_logic;
		rd_rst  : IN    std_logic;
		rd_en   : IN    std_logic;
		rd_col  : IN    unsigned(bits_of(fb_h - 1) - 1 DOWNTO 0);
		rd_row  : IN    unsigned(bits_of(fb_v - 1) - 1 DOWNTO 0);
		req_row : IN    unsigned(bits_of(fb_v - 1) - 1 DOWNTO 0);
		rd_data : OUT   std_logic_vector(w_data - 1 DOWNTO 0);

		sdram_dq   : INOUT std_logic_vector(31 DOWNTO 0);
		sdram_a    : OUT   std_logic_vector(10 DOWNTO 0);
		sdram_ba   : OUT   std_logic_vector(1 DOWNTO 0);
		sdram_ncs  : OUT   std_logic;
		sdram_nwe  : OUT   std_logic;
		sdram_nras : OUT   std_logic;
		sdram_ncas : OUT   std_logic;
		sdram_clk  : OUT   std_logic;
		sdram_cke  : OUT   std_logic;
		sdram_dqm  : OUT   std_logic_vector(3 DOWNTO 0)
	);
END ENTITY sdram_fb;

ARCHITECTURE structural OF sdram_fb IS

	COMPONENT sdram IS
		GENERIC (
			FREQ : integer := 64_800_000
		);
		PORT (
			SDRAM_DQ   : INOUT std_logic_vector(31 DOWNTO 0);
			SDRAM_A    : OUT   std_logic_vector(10 DOWNTO 0);
			SDRAM_BA   : OUT   std_logic_vector(1 DOWNTO 0);
			SDRAM_nCS  : OUT   std_logic;
			SDRAM_nWE  : OUT   std_logic;
			SDRAM_nRAS : OUT   std_logic;
			SDRAM_nCAS : OUT   std_logic;
			SDRAM_CLK  : OUT   std_logic;
			SDRAM_CKE  : OUT   std_logic;
			SDRAM_DQM  : OUT   std_logic_vector(3 DOWNTO 0);
			clk        : IN    std_logic;
			clk_sdram  : IN    std_logic;
			resetn     : IN    std_logic;
			rd         : IN    std_logic;
			wr         : IN    std_logic;
			refresh    : IN    std_logic;
			addr       : IN    std_logic_vector(22 DOWNTO 0);
			din        : IN    std_logic_vector(7 DOWNTO 0);
			dout       : OUT   std_logic_vector(7 DOWNTO 0);
			dout32     : OUT   std_logic_vector(31 DOWNTO 0);
			data_ready : OUT   std_logic;
			busy       : OUT   std_logic
		);
	END COMPONENT sdram;

	CONSTANT w_row   : natural := bits_of(fb_v - 1);
	CONSTANT w_col   : natural := bits_of(fb_h - 1);
	CONSTANT words_h : natural := fb_h / 4;
	CONSTANT w_word  : natural := bits_of(words_h - 1);
	CONSTANT ref_max : natural := (clk_hz / 1_000_000) * refresh_us;

	TYPE state_t IS (
		st_idle,
		st_cmd,      -- command pulsed; wait busy=1
		st_wait,     -- wait busy=0 (write/refresh) or data_ready (read)
		st_after_rd  -- capture read data
	);

	SIGNAL state : state_t;
	SIGNAL cmd_is_rd, cmd_is_wr, cmd_is_ref : std_logic;
	SIGNAL saw_busy : std_logic;

	SIGNAL rd_i, wr_i, ref_i : std_logic;
	SIGNAL addr_i : std_logic_vector(22 DOWNTO 0);
	SIGNAL din_i  : std_logic_vector(7 DOWNTO 0);
	SIGNAL dout_i : std_logic_vector(7 DOWNTO 0);
	SIGNAL dout32_i : std_logic_vector(31 DOWNTO 0);
	SIGNAL data_ready, busy : std_logic;

	SIGNAL need_refresh : std_logic;
	SIGNAL ref_cnt      : unsigned(15 DOWNTO 0);

	SIGNAL pending_wr : std_logic;
	SIGNAL pend_addr  : unsigned(22 DOWNTO 0);
	SIGNAL pend_data  : std_logic_vector(7 DOWNTO 0);

	SIGNAL fill_pending : std_logic;
	SIGNAL fill_row     : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL fill_wix     : unsigned(w_word - 1 DOWNTO 0);
	SIGNAL fill_sel     : std_logic;
	SIGNAL have_a, have_b : std_logic;
	SIGNAL row_a, row_b   : unsigned(w_row - 1 DOWNTO 0);

	SIGNAL line_wr_en   : std_logic;
	SIGNAL line_wr_addr : unsigned(w_word - 1 DOWNTO 0);
	SIGNAL line_wr_data : std_logic_vector(31 DOWNTO 0);
	SIGNAL line_a_wren, line_b_wren : std_logic;
	SIGNAL line_a_dout, line_b_dout : std_logic_vector(31 DOWNTO 0);
	SIGNAL line_rd_addr : unsigned(w_word - 1 DOWNTO 0);
	SIGNAL col_rot : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL col_d   : unsigned(w_col - 1 DOWNTO 0);

	SIGNAL req_hold : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL req_tog, req_meta, req_sync, req_prev : std_logic;
	SIGNAL rd_hold  : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL rd_tog, rd_meta, rd_sync, rd_prev : std_logic;
	SIGNAL req_row_s, rd_row_s : unsigned(w_row - 1 DOWNTO 0);

	SIGNAL row_disp : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL have_a_m, have_b_m, have_a_d, have_b_d : std_logic;
	SIGNAL row_a_m, row_b_m, row_a_d, row_b_d : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL use_a, use_b : std_logic;

	SIGNAL inited : std_logic;
	SIGNAL busy_d : std_logic;

	-- offset CDC (clk → clk_rd); latch a stable pair when the scan returns to (0,0)
	CONSTANT w_off : natural := w_col + w_row;
	SIGNAL off_src    : unsigned(w_off - 1 DOWNTO 0);
	SIGNAL cdc1       : unsigned(w_off - 1 DOWNTO 0);
	SIGNAL cdc2       : unsigned(w_off - 1 DOWNTO 0);
	SIGNAL cdc3       : unsigned(w_off - 1 DOWNTO 0);
	SIGNAL off_stable : unsigned(w_off - 1 DOWNTO 0);
	SIGNAL off_x_rd   : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL off_y_rd   : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL off_y_prev : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL fill_mem_row : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL fill_stale : std_logic;

	FUNCTION pix_addr(row : unsigned; col : unsigned) RETURN unsigned IS
		VARIABLE r : unsigned(20 DOWNTO 0);
	BEGIN
		r := resize(row, 21);
		RETURN resize(to_unsigned(fb_h, 21) * r + resize(col, 21), 23);
	END FUNCTION;

	FUNCTION add_mod(a : unsigned; b : unsigned; modulus : natural) RETURN unsigned IS
		VARIABLE sum : unsigned(a'LENGTH DOWNTO 0);
	BEGIN
		sum := resize(a, sum'LENGTH) + resize(b, sum'LENGTH);
		IF (sum >= modulus) THEN
			sum := sum - to_unsigned(modulus, sum'LENGTH);
		END IF;
		RETURN resize(sum, a'LENGTH);
	END FUNCTION;

BEGIN

	CTRL : COMPONENT sdram
		GENERIC MAP (FREQ => clk_hz)
		PORT MAP (
			SDRAM_DQ => sdram_dq, SDRAM_A => sdram_a, SDRAM_BA => sdram_ba,
			SDRAM_nCS => sdram_ncs, SDRAM_nWE => sdram_nwe,
			SDRAM_nRAS => sdram_nras, SDRAM_nCAS => sdram_ncas,
			SDRAM_CLK => sdram_clk, SDRAM_CKE => sdram_cke, SDRAM_DQM => sdram_dqm,
			clk => clk, clk_sdram => clk_sdram, resetn => rst_n,
			rd => rd_i, wr => wr_i, refresh => ref_i,
			addr => addr_i, din => din_i, dout => dout_i, dout32 => dout32_i,
			data_ready => data_ready, busy => busy
		);

	init_done <= inited;

	line_a_wren <= line_wr_en AND (NOT fill_sel);
	line_b_wren <= line_wr_en AND fill_sel;

	U_A : ENTITY work.line_ram
		GENERIC MAP (depth => words_h, width => 32)
		PORT MAP (
			clk_wr => clk, wr_en => line_a_wren, wr_addr => line_wr_addr, wr_data => line_wr_data,
			clk_rd => clk_rd, rd_en => rd_en, rd_addr => line_rd_addr, rd_data => line_a_dout
		);
	U_B : ENTITY work.line_ram
		GENERIC MAP (depth => words_h, width => 32)
		PORT MAP (
			clk_wr => clk, wr_en => line_b_wren, wr_addr => line_wr_addr, wr_data => line_wr_data,
			clk_rd => clk_rd, rd_en => rd_en, rd_addr => line_rd_addr, rd_data => line_b_dout
		);

	off_src      <= offset_y & offset_x;
	col_rot      <= add_mod(rd_col, off_x_rd, fb_h);
	line_rd_addr <= resize(SHIFT_RIGHT(col_rot, 2), w_word);

	PROCESS (clk_rd) IS
		VARIABLE word : std_logic_vector(31 DOWNTO 0);
	BEGIN
		IF RISING_EDGE(clk_rd) THEN
			IF (rd_rst = '1') THEN
				rd_data    <= (OTHERS => '0');
				req_tog    <= '0';
				rd_tog     <= '0';
				have_a_d   <= '0';
				have_b_d   <= '0';
				use_a      <= '0';
				use_b      <= '0';
				col_d      <= (OTHERS => '0');
				cdc1       <= (OTHERS => '0');
				cdc2       <= (OTHERS => '0');
				cdc3       <= (OTHERS => '0');
				off_stable <= (OTHERS => '0');
				off_x_rd   <= (OTHERS => '0');
				off_y_rd   <= (OTHERS => '0');
			ELSE
				cdc1 <= off_src;
				cdc2 <= cdc1;
				cdc3 <= cdc2;
				IF (cdc2 = cdc3) THEN
					off_stable <= cdc2;
				END IF;
				IF ((rd_row = 0) AND (rd_col = 0)) THEN
					off_x_rd <= off_stable(w_col - 1 DOWNTO 0);
					off_y_rd <= off_stable(w_off - 1 DOWNTO w_col);
				END IF;

				col_d    <= col_rot;
				row_disp <= rd_row;
				have_a_m <= have_a;
				have_b_m <= have_b;
				have_a_d <= have_a_m;
				have_b_d <= have_b_m;
				row_a_m  <= row_a;
				row_b_m  <= row_b;
				row_a_d  <= row_a_m;
				row_b_d  <= row_b_m;

				IF (req_row /= req_hold) THEN
					req_hold <= req_row;
					req_tog  <= NOT req_tog;
				END IF;
				IF (rd_row /= rd_hold) THEN
					rd_hold <= rd_row;
					rd_tog  <= NOT rd_tog;
				END IF;

				IF (have_a_d = '1' AND row_disp = row_a_d) THEN
					use_a <= '1';
					use_b <= '0';
				ELSIF (have_b_d = '1' AND row_disp = row_b_d) THEN
					use_a <= '0';
					use_b <= '1';
				ELSE
					use_a <= '0';
					use_b <= '0';
				END IF;

				IF (use_a = '1') THEN
					word := line_a_dout;
				ELSIF (use_b = '1') THEN
					word := line_b_dout;
				ELSE
					word := x"01010101";
				END IF;
				CASE col_d(1 DOWNTO 0) IS
					WHEN "00" => rd_data <= word(7 DOWNTO 0);
					WHEN "01" => rd_data <= word(15 DOWNTO 8);
					WHEN "10" => rd_data <= word(23 DOWNTO 16);
					WHEN OTHERS => rd_data <= word(31 DOWNTO 24);
				END CASE;
			END IF;
		END IF;
	END PROCESS;

	PROCESS (clk) IS
		VARIABLE a : unsigned(22 DOWNTO 0);
	BEGIN
		IF RISING_EDGE(clk) THEN
			rd_i <= '0'; wr_i <= '0'; ref_i <= '0';
			line_wr_en <= '0';
			busy_d <= busy;
			req_meta <= req_tog; req_sync <= req_meta;
			rd_meta  <= rd_tog;  rd_sync  <= rd_meta;

			IF (rst_n = '0') THEN
				state <= st_idle;
				need_refresh <= '0';
				ref_cnt <= (OTHERS => '0');
				pending_wr <= '0';
				fill_pending <= '0';
				have_a <= '0';
				have_b <= '0';
				fill_sel <= '0';
				inited <= '0';
				wr_ready <= '0';
				saw_busy <= '0';
				cmd_is_rd <= '0';
				cmd_is_wr <= '0';
				cmd_is_ref <= '0';
				req_prev <= '0';
				rd_prev <= '0';
				off_y_prev <= (OTHERS => '0');
				fill_mem_row <= (OTHERS => '0');
				fill_stale <= '0';
			ELSE
				IF (inited = '0' AND busy_d = '1' AND busy = '0') THEN
					inited <= '1';
				END IF;

				-- accept compute writes even while a line fill is queued
				IF (inited = '1' AND pending_wr = '0' AND state = st_idle AND busy = '0') THEN
					wr_ready <= '1';
				ELSE
					wr_ready <= '0';
				END IF;

				IF (ref_cnt < ref_max) THEN
					ref_cnt <= ref_cnt + 1;
				ELSE
					need_refresh <= '1';
				END IF;

				-- offset_y change → memory rows remap; drop cached screen lines
				IF (offset_y /= off_y_prev) THEN
					off_y_prev <= offset_y;
					have_a     <= '0';
					have_b     <= '0';
					IF (fill_pending = '1') THEN
						fill_stale <= '1';
					END IF;
				END IF;

				IF (rd_sync /= rd_prev) THEN
					rd_prev  <= rd_sync;
					rd_row_s <= rd_hold;
				END IF;

				IF (wr_en = '1' AND pending_wr = '0' AND inited = '1') THEN
					pending_wr <= '1';
					pend_addr  <= resize(wr_addr, 23);
					pend_data  <= wr_data;
				END IF;

				IF (fill_pending = '0' AND req_sync /= req_prev) THEN
					req_prev  <= req_sync;
					req_row_s <= req_hold;
					IF (NOT ((have_a = '1' AND req_hold = row_a) OR
						(have_b = '1' AND req_hold = row_b))) THEN
						fill_row     <= req_hold;
						fill_mem_row <= add_mod(req_hold, offset_y, fb_v);
						fill_wix     <= (OTHERS => '0');
						fill_pending <= '1';
						-- keep the buffer that is on screen now (rd_hold), fill the other
						IF (have_a = '1' AND row_a = rd_hold) THEN
							fill_sel <= '1';
						ELSIF (have_b = '1' AND row_b = rd_hold) THEN
							fill_sel <= '0';
						ELSIF (have_a = '0') THEN
							fill_sel <= '0';
						ELSE
							fill_sel <= '1';
						END IF;
					END IF;
				ELSIF (fill_pending = '0' AND have_a = '0' AND have_b = '0' AND inited = '1') THEN
					fill_row     <= rd_hold;
					fill_mem_row <= add_mod(rd_hold, offset_y, fb_v);
					fill_wix     <= (OTHERS => '0');
					fill_pending <= '1';
					fill_sel     <= '0';
				END IF;

				CASE state IS
					WHEN st_idle =>
						IF (busy = '0') THEN
							cmd_is_rd <= '0';
							cmd_is_wr <= '0';
							cmd_is_ref <= '0';
							saw_busy <= '0';
							IF (need_refresh = '1') THEN
								ref_i <= '1';
								cmd_is_ref <= '1';
								state <= st_cmd;
							ELSIF (fill_pending = '1') THEN
								-- drop the tag of the buffer we are about to overwrite, never the one on screen
								IF (fill_wix = 0) THEN
									IF (fill_sel = '0' AND NOT (have_a = '1' AND row_a = rd_hold)) THEN
										have_a <= '0';
									ELSIF (fill_sel = '1' AND NOT (have_b = '1' AND row_b = rd_hold)) THEN
										have_b <= '0';
									END IF;
								END IF;
								a := pix_addr(fill_mem_row, SHIFT_LEFT(resize(fill_wix, w_col), 2));
								addr_i <= STD_LOGIC_VECTOR(a);
								rd_i <= '1';
								cmd_is_rd <= '1';
								state <= st_cmd;
							ELSIF (pending_wr = '1') THEN
								addr_i <= STD_LOGIC_VECTOR(pend_addr);
								din_i  <= pend_data;
								wr_i   <= '1';
								cmd_is_wr <= '1';
								state  <= st_cmd;
							END IF;
						END IF;

					WHEN st_cmd =>
						-- pulse was this/previous cycle; controller samples next edge
						IF (busy = '1') THEN
							saw_busy <= '1';
							state <= st_wait;
						END IF;

					WHEN st_wait =>
						IF (cmd_is_rd = '1') THEN
							IF (data_ready = '1') THEN
								line_wr_en   <= '1';
								line_wr_addr <= fill_wix;
								line_wr_data <= dout32_i;
								state <= st_after_rd;
							END IF;
						ELSIF (busy = '0' AND saw_busy = '1') THEN
							IF (cmd_is_wr = '1') THEN
								pending_wr <= '0';
							ELSIF (cmd_is_ref = '1') THEN
								need_refresh <= '0';
								ref_cnt <= (OTHERS => '0');
							END IF;
							state <= st_idle;
						END IF;

					WHEN st_after_rd =>
						IF (fill_wix = words_h - 1) THEN
							fill_pending <= '0';
							IF (fill_stale = '1') THEN
								fill_stale <= '0';
							ELSIF (fill_sel = '0') THEN
								have_a <= '1';
								row_a  <= fill_row;
							ELSE
								have_b <= '1';
								row_b  <= fill_row;
							END IF;
							state <= st_idle;
						ELSIF (need_refresh = '1' OR busy = '1') THEN
							fill_wix <= fill_wix + 1;
							state <= st_idle;
						ELSE
							-- next word immediately; a full line has to finish inside one scanline
							fill_wix <= fill_wix + 1;
							a := pix_addr(fill_mem_row, SHIFT_LEFT(resize(fill_wix + 1, w_col), 2));
							addr_i <= STD_LOGIC_VECTOR(a);
							rd_i <= '1';
							cmd_is_rd <= '1';
							cmd_is_wr <= '0';
							cmd_is_ref <= '0';
							saw_busy <= '0';
							state <= st_cmd;
						END IF;

					WHEN OTHERS =>
						state <= st_idle;
				END CASE;
			END IF;
		END IF;
	END PROCESS;

END ARCHITECTURE structural;
