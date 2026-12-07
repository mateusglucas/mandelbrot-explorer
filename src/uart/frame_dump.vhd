-- Stream framebuffer bytes over UART (raw, row-major)
-- Asserts active while dumping so video can release the BSRAM read port
-- and compute can stall. Runs in the memory read-clock domain (1-cycle BRAM).
-- gap_cycles idle clocks between bytes keep the BL616 USB-UART bridge from
-- dropping a continuous high-rate stream.

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

ENTITY frame_dump IS
	GENERIC (
		mem_size   : natural := 76800;
		w_data     : natural := 8;
		gap_cycles : natural := 75 -- ~3 bit-times @ 1 Mbaud on 25.2 MHz pclk
	);
	PORT (
		clk    : IN    std_logic;
		rst    : IN    std_logic;
		start  : IN    std_logic; -- one-cycle pulse
		active : OUT   std_logic;

		rd_en   : OUT   std_logic;
		rd_addr : OUT   unsigned(bits_of(mem_size - 1) - 1 DOWNTO 0);
		rd_data : IN    std_logic_vector(w_data - 1 DOWNTO 0);

		tx_start : OUT   std_logic;
		tx_data  : OUT   std_logic_vector(7 DOWNTO 0);
		tx_busy  : IN    std_logic
	);
END ENTITY frame_dump;

ARCHITECTURE behavioral OF frame_dump IS

	CONSTANT w_addr : natural := bits_of(mem_size - 1);

	TYPE state_t IS (idle, settle, issue, pipe_rd, capture, send_byte, wait_busy_hi, wait_busy_lo, gap);

	SIGNAL state   : state_t;
	SIGNAL addr    : unsigned(w_addr - 1 DOWNTO 0);
	SIGNAL byte    : std_logic_vector(w_data - 1 DOWNTO 0);
	SIGNAL act     : std_logic;
	SIGNAL gap_cnt : natural RANGE 0 TO gap_cycles;

BEGIN

	active  <= act;
	rd_addr <= addr;
	tx_data <= STD_LOGIC_VECTOR(resize(UNSIGNED(byte), 8));

	PROCESS (clk) IS
	BEGIN

		IF RISING_EDGE(clk) THEN
			rd_en    <= '0';
			tx_start <= '0';

			IF (rst = '1') THEN
				state   <= idle;
				act     <= '0';
				addr    <= (OTHERS => '0');
				byte    <= (OTHERS => '0');
				gap_cnt <= 0;
			ELSE

				CASE state IS

					WHEN idle =>

						act <= '0';
						IF (start = '1') THEN
							act   <= '1';
							addr  <= (OTHERS => '0');
							state <= settle;
						END IF;

					WHEN settle =>

						act   <= '1';
						state <= issue;

					WHEN issue =>

						act   <= '1';
						rd_en <= '1';
						state <= pipe_rd;

					WHEN pipe_rd =>

						act   <= '1';
						state <= capture;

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
							IF (addr = to_unsigned(mem_size - 1, w_addr)) THEN
								act   <= '0';
								state <= idle;
							ELSIF (gap_cycles = 0) THEN
								addr  <= addr + 1;
								state <= issue;
							ELSE
								addr    <= addr + 1;
								gap_cnt <= 1;
								state   <= gap;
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
