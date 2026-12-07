-- Stream framebuffer bytes over UART (raw, row-major screen order).
-- Asserts active while dumping so video can release the BSRAM read port
-- and compute can stall. Walks (row,col) through the same calc_addr+offset
-- path as HDMI (rd_latency = calc_addr stages + BRAM).
-- gap_cycles idle clocks between bytes keep the BL616 USB-UART bridge happy.

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

ENTITY frame_dump IS
	GENERIC (
		res_h      : natural := 320;
		res_v      : natural := 240;
		w_data     : natural := 8;
		rd_latency : natural := 3; -- calc_addr (2) + BRAM (1)
		gap_cycles : natural := 75 -- ~3 bit-times @ 1 Mbaud on 25.2 MHz pclk
	);
	PORT (
		clk    : IN    std_logic;
		rst    : IN    std_logic;
		start  : IN    std_logic; -- one-cycle pulse
		active : OUT   std_logic;

		rd_en  : OUT   std_logic;
		rd_row : OUT   unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
		rd_col : OUT   unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
		rd_data : IN    std_logic_vector(w_data - 1 DOWNTO 0);

		tx_start : OUT   std_logic;
		tx_data  : OUT   std_logic_vector(7 DOWNTO 0);
		tx_busy  : IN    std_logic
	);
END ENTITY frame_dump;

ARCHITECTURE behavioral OF frame_dump IS

	CONSTANT w_row : natural := bits_of(res_v - 1);
	CONSTANT w_col : natural := bits_of(res_h - 1);

	TYPE state_t IS (idle, settle, issue, pipe_rd, capture, send_byte, wait_busy_hi, wait_busy_lo, gap);

	SIGNAL state   : state_t;
	SIGNAL row     : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL col     : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL byte    : std_logic_vector(w_data - 1 DOWNTO 0);
	SIGNAL act     : std_logic;
	SIGNAL gap_cnt : natural RANGE 0 TO gap_cycles;
	SIGNAL pipe_cnt : natural RANGE 0 TO rd_latency;

BEGIN

	active  <= act;
	rd_row  <= row;
	rd_col  <= col;
	tx_data <= STD_LOGIC_VECTOR(resize(UNSIGNED(byte), 8));

	PROCESS (clk) IS
	BEGIN

		IF RISING_EDGE(clk) THEN
			rd_en    <= '0';
			tx_start <= '0';

			IF (rst = '1') THEN
				state    <= idle;
				act      <= '0';
				row      <= (OTHERS => '0');
				col      <= (OTHERS => '0');
				byte     <= (OTHERS => '0');
				gap_cnt  <= 0;
				pipe_cnt <= 0;
			ELSE

				CASE state IS

					WHEN idle =>

						act <= '0';
						IF (start = '1') THEN
							act   <= '1';
							row   <= (OTHERS => '0');
							col   <= (OTHERS => '0');
							state <= settle;
						END IF;

					WHEN settle =>

						-- hold (0,0) one cycle so core latches offsets like video
						act   <= '1';
						state <= issue;

					WHEN issue =>

						act      <= '1';
						rd_en    <= '1';
						pipe_cnt <= 1;
						state    <= pipe_rd;

					WHEN pipe_rd =>

						act   <= '1';
						rd_en <= '1'; -- keep calc_addr + BRAM advancing
						IF (pipe_cnt >= rd_latency) THEN
							state <= capture;
						ELSE
							pipe_cnt <= pipe_cnt + 1;
						END IF;

					WHEN capture =>

						act   <= '1';
						byte  <= rd_data;
						state <= send_byte;

					WHEN send_byte =>

						act <= '1';
						IF (tx_busy = '0') THEN
							tx_start <= '1';
							state    <= wait_busy_hi;
						END IF;

					WHEN wait_busy_hi =>

						act <= '1';
						IF (tx_busy = '1') THEN
							state <= wait_busy_lo;
						END IF;

					WHEN wait_busy_lo =>

						act <= '1';
						IF (tx_busy = '0') THEN
							IF (row = to_unsigned(res_v - 1, w_row)
								AND col = to_unsigned(res_h - 1, w_col)) THEN
								act   <= '0';
								state <= idle;
							ELSE
								IF (col = to_unsigned(res_h - 1, w_col)) THEN
									col <= (OTHERS => '0');
									row <= row + 1;
								ELSE
									col <= col + 1;
								END IF;
								IF (gap_cycles = 0) THEN
									state <= issue;
								ELSE
									gap_cnt <= 1;
									state   <= gap;
								END IF;
							END IF;
						END IF;

					WHEN gap =>

						act <= '1';
						IF (gap_cnt >= gap_cycles) THEN
							gap_cnt <= 0;
							state   <= issue;
						ELSE
							gap_cnt <= gap_cnt + 1;
						END IF;

				END CASE;

			END IF;
		END IF;

	END PROCESS;

END ARCHITECTURE behavioral;
