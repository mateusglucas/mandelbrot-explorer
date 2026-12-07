-- Board top: Tang Nano 20K (GW2AR-18C)
--
-- clk_calc (135 MHz): UART RX @ 1 Mbaud → commands → mandelbrot_core
-- pclk (25.2 MHz): video readout / frame dump TX (muxed BSRAM read) → HDMI
-- Frame buffer is 320x240 BSRAM; video repeats pixels/lines 2x; dump yields video

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.config.ALL;
	USE work.utils.ALL;

ENTITY main IS
	PORT (
		clk_27     : IN    std_logic;
		uart_rx    : IN    std_logic;
		uart_tx    : OUT   std_logic;
		led        : OUT   std_logic_vector(5 DOWNTO 0); -- active low
		tmds_clk_p : OUT   std_logic;
		tmds_clk_n : OUT   std_logic;
		tmds_d_p   : OUT   std_logic_vector(2 DOWNTO 0);
		tmds_d_n   : OUT   std_logic_vector(2 DOWNTO 0)
	);
END ENTITY main;

ARCHITECTURE structural OF main IS

	-- clk_calc = 27*(FBDIV+1)/(IDIV+1) = 135 MHz (VCO = 540 MHz; PFD = 3 MHz)
	-- ~15% below Fmax ~160 MHz (coord registered + 4-stage iterator + barrel N=2).
	CONSTANT calc_idiv   : integer := 8;
	CONSTANT calc_fbdiv  : integer := 44;
	CONSTANT calc_odiv   : integer := 4;
	CONSTANT clk_calc_hz : natural := 135_000_000;
	CONSTANT clk_pix_hz  : natural := 25_200_000;
	-- Onboard BL616 USB-UART (FTDI-compatible). Continuous TX above ~1 Mbaud
	-- drops/wedges the bridge; 1 Mbaud is exact on both clocks, with idle gaps.
	CONSTANT uart_baud      : natural := 1_000_000;
	CONSTANT dump_gap_bits  : natural := 3;
	CONSTANT dump_gap_cycles : natural := dump_gap_bits * (clk_pix_hz / uart_baud);

	CONSTANT res_h    : natural := 320;
	CONSTANT res_v    : natural := 240;
	CONSTANT max_iter : natural := 255;
	CONSTANT w_data   : natural := 8;
	CONSTANT w_zoom   : natural := bits_of(zoom_max);
	CONSTANT mem_size : natural := res_h * res_v;

	COMPONENT clkdiv IS
		GENERIC (
			div_mode : string := "2";
			gsren    : string := "false"
		);
		PORT (
			hclkin : IN    std_logic;
			resetn : IN    std_logic;
			calib  : IN    std_logic;
			clkout : OUT   std_logic
		);
	END COMPONENT clkdiv;

	SIGNAL clk_calc, lock_calc : std_logic;
	SIGNAL clk_ser,  lock_ser  : std_logic;
	SIGNAL pclk                : std_logic;

	SIGNAL por_cnt      : unsigned(15 DOWNTO 0);
	SIGNAL por          : std_logic;
	SIGNAL rst          : std_logic;
	SIGNAL rst_pix_sync : std_logic_vector(1 DOWNTO 0);
	SIGNAL rst_pix      : std_logic;

	SIGNAL rx_data            : std_logic_vector(7 DOWNTO 0);
	SIGNAL rx_valid           : std_logic;
	SIGNAL inc_x,    dec_x    : std_logic;
	SIGNAL inc_y,    dec_y    : std_logic;
	SIGNAL inc_zoom, dec_zoom : std_logic;
	SIGNAL cmd_reset   : std_logic;
	SIGNAL sched_valid : std_logic;
	SIGNAL cmd_dump    : std_logic;

	SIGNAL dump_active    : std_logic;
	SIGNAL dump_tog       : std_logic;
	SIGNAL dump_tog_pix   : std_logic_vector(2 DOWNTO 0);
	SIGNAL dump_start_pix : std_logic;
	SIGNAL dump_act_calc  : std_logic_vector(1 DOWNTO 0);
	SIGNAL rst_calc_pix   : std_logic_vector(1 DOWNTO 0);
	SIGNAL rst_dump       : std_logic;
	SIGNAL dump_rd_en  : std_logic;
	SIGNAL dump_rd_row : unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
	SIGNAL dump_rd_col : unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
	SIGNAL tx_start       : std_logic;
	SIGNAL tx_data        : std_logic_vector(7 DOWNTO 0);
	SIGNAL tx_busy        : std_logic;

	SIGNAL zoom      : unsigned(w_zoom - 1 DOWNTO 0);
	SIGNAL heartbeat : unsigned(26 DOWNTO 0);

	SIGNAL vid_rd_en : std_logic;
	SIGNAL vid_rd_row : unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
	SIGNAL vid_rd_col : unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
	SIGNAL rd_en      : std_logic;
	SIGNAL rd_row     : unsigned(bits_of(res_v - 1) - 1 DOWNTO 0);
	SIGNAL rd_col     : unsigned(bits_of(res_h - 1) - 1 DOWNTO 0);
	SIGNAL rd_data    : std_logic_vector(w_data - 1 DOWNTO 0);

	SIGNAL rgb    : std_logic_vector(23 DOWNTO 0);
	SIGNAL h_sync : std_logic;
	SIGNAL v_sync : std_logic;
	SIGNAL de     : std_logic;

BEGIN

	---------------------------------------------------------------------------
	-- clocks
	---------------------------------------------------------------------------
	PLL_CALC : ENTITY work.pll
		GENERIC MAP (
			fclkin    => "27",
			idiv_sel  => CALC_IDIV,
			fbdiv_sel => CALC_FBDIV,
			odiv_sel  => CALC_ODIV
		)
		PORT MAP (
			clkin  => clk_27,
			clkout => clk_calc,
			lock   => lock_calc
		);

	-- 126 MHz = 5x pixel clock (VCO = 504 MHz)
	PLL_SER : ENTITY work.pll
		GENERIC MAP (
			fclkin    => "27",
			idiv_sel  => 2,
			fbdiv_sel => 13,
			odiv_sel  => 4
		)
		PORT MAP (
			clkin  => clk_27,
			clkout => clk_ser,
			lock   => lock_ser
		);

	DIV_PIX : COMPONENT clkdiv
		GENERIC MAP (
			div_mode => "5", gsren => "false"
		)
		PORT MAP (
			hclkin => clk_ser,
			resetn => lock_ser,
			calib  => '0',
			clkout => pclk
		);

	---------------------------------------------------------------------------
	-- resets
	---------------------------------------------------------------------------
	PROCESS (clk_calc, lock_calc) IS
	BEGIN

		IF (lock_calc = '0') THEN
			por_cnt <= (OTHERS => '0');
			por     <= '1';
		ELSIF RISING_EDGE(clk_calc) THEN
			IF (por_cnt /= x"FFFF") THEN
				por_cnt <= por_cnt + 1;
				por     <= '1';
			ELSE
				por <= '0';
			END IF;
		END IF;

	END PROCESS;

	PROCESS (clk_calc) IS
	BEGIN

		IF RISING_EDGE(clk_calc) THEN
			rst       <= por OR cmd_reset;
			heartbeat <= heartbeat + 1;
		END IF;

	END PROCESS;

	PROCESS (pclk, lock_ser) IS
	BEGIN

		IF (lock_ser = '0') THEN
			rst_pix_sync <= (OTHERS => '1');
		ELSIF RISING_EDGE(pclk) THEN
			rst_pix_sync <= rst_pix_sync(0) & '0';
		END IF;

	END PROCESS;

	rst_pix <= rst_pix_sync(1);

	-- calc rst → pclk (so 'r' aborts a stuck dump)
	PROCESS (pclk) IS
	BEGIN

		IF RISING_EDGE(pclk) THEN
			IF (rst_pix = '1') THEN
				rst_calc_pix <= (OTHERS => '1');
			ELSE
				rst_calc_pix <= rst_calc_pix(0) & rst;
			END IF;
		END IF;

	END PROCESS;

	-- Pixel POR, plus synced calc rst so 'r' aborts a stuck dump.
	rst_dump <= rst_pix OR rst_calc_pix(1);

	-- cmd_dump (clk_calc) → one-cycle dump_start_pix (pclk) via toggle
	-- Do NOT clear dump_tog on rst: 1→0 would look like another dump request.
	PROCESS (clk_calc) IS
	BEGIN

		IF RISING_EDGE(clk_calc) THEN
			IF (cmd_dump = '1') THEN
				dump_tog <= NOT dump_tog;
			END IF;
		END IF;

	END PROCESS;

	PROCESS (pclk) IS
	BEGIN

		IF RISING_EDGE(pclk) THEN
			IF (rst_dump = '1') THEN
				dump_tog_pix <= (OTHERS => '0');
			ELSE
				dump_tog_pix <= dump_tog_pix(1 DOWNTO 0) & dump_tog;
			END IF;
		END IF;

	END PROCESS;

	dump_start_pix <= dump_tog_pix(2) XOR dump_tog_pix(1);

	-- dump_active (pclk) → stall compute (clk_calc)
	PROCESS (clk_calc) IS
	BEGIN

		IF RISING_EDGE(clk_calc) THEN
			IF (rst = '1') THEN
				dump_act_calc <= (OTHERS => '0');
			ELSE
				dump_act_calc <= dump_act_calc(0) & dump_active;
			END IF;
		END IF;

	END PROCESS;

	-- video yields BSRAM read while dumping (same pclk domain);
	-- dump walks screen (row,col) through calc_addr + circular offsets
	rd_en  <= dump_rd_en WHEN dump_active = '1' ELSE
	          vid_rd_en;
	rd_row <= dump_rd_row WHEN dump_active = '1' ELSE
	          vid_rd_row;
	rd_col <= dump_rd_col WHEN dump_active = '1' ELSE
	          vid_rd_col;

	---------------------------------------------------------------------------
	-- UART → nav pulses + frame dump TX
	---------------------------------------------------------------------------
	RX : ENTITY work.uart_rx
		GENERIC MAP (
			clk_hz => CLK_CALC_HZ, baud => UART_BAUD
		)
		PORT MAP (
			clk   => clk_calc,
			rx    => uart_rx,
			data  => rx_data,
			valid => rx_valid
		);

	-- parser stays in reset while the scheduler is scanning
	CMD : ENTITY work.commands
		PORT MAP (
			clk      => clk_calc,
			rst      => rst OR sched_valid,
			data     => rx_data,
			valid    => rx_valid,
			inc_x    => inc_x,
			dec_x    => dec_x,
			inc_y    => inc_y,
			dec_y    => dec_y,
			inc_zoom => inc_zoom,
			dec_zoom => dec_zoom,
			reset    => cmd_reset,
			dump     => cmd_dump
		);

	DUMP : ENTITY work.frame_dump
		GENERIC MAP (
			res_h      => RES_H,
			res_v      => RES_V,
			w_data     => W_DATA,
			gap_cycles => DUMP_GAP_CYCLES
		)
		PORT MAP (
			clk      => pclk,
			rst      => rst_dump,
			start    => dump_start_pix,
			active   => dump_active,
			rd_en    => dump_rd_en,
			rd_row   => dump_rd_row,
			rd_col   => dump_rd_col,
			rd_data  => rd_data,
			tx_start => tx_start,
			tx_data  => tx_data,
			tx_busy  => tx_busy
		);

	TX : ENTITY work.uart_tx
		GENERIC MAP (
			clk_hz => CLK_PIX_HZ, baud => UART_BAUD
		)
		PORT MAP (
			clk   => pclk,
			rst   => rst_dump,
			start => tx_start,
			data  => tx_data,
			busy  => tx_busy,
			tx    => uart_tx
		);

	---------------------------------------------------------------------------
	-- compute + frame buffer
	---------------------------------------------------------------------------
	MB : ENTITY work.mandelbrot_core
		GENERIC MAP (
			k         => K,
			res_h     => RES_H,
			res_v     => RES_V,
			max_iter  => MAX_ITER,
			zoom_max  => ZOOM_MAX,
			w_data    => W_DATA,
			delta_idx => DELTA_IDX_C,
			ratio     => RATIO_C
		)
		PORT MAP (
			clk         => clk_calc,
			rst         => rst,
			inc_x       => inc_x,
			dec_x       => dec_x,
			inc_y       => inc_y,
			dec_y       => dec_y,
			inc_zoom    => inc_zoom,
			dec_zoom    => dec_zoom,
			sched_valid => sched_valid,
			zoom_out    => zoom,
			dump_active => dump_act_calc(1),
			clk_rd      => pclk,
			rd_en       => rd_en,
			rd_row      => rd_row,
			rd_col      => rd_col,
			rd_data     => rd_data
		);

	led(4 DOWNTO 0) <= NOT STD_LOGIC_VECTOR(resize(zoom, 5));
	led(5)          <= NOT heartbeat(26);

	---------------------------------------------------------------------------
	-- video + HDMI
	---------------------------------------------------------------------------
	VID : ENTITY work.video
		GENERIC MAP (
			res_h => RES_H, res_v => RES_V, w_data => W_DATA
		)
		PORT MAP (
			clk     => pclk,
			rst     => rst_pix,
			hold    => dump_active,
			rd_en   => vid_rd_en,
			rd_row  => vid_rd_row,
			rd_col  => vid_rd_col,
			rd_data => rd_data,
			rgb     => rgb,
			h_sync  => h_sync,
			v_sync  => v_sync,
			de      => de
		);

	HDMI : ENTITY work.hdmi_tx
		PORT MAP (
			pclk       => pclk,
			sclk       => clk_ser,
			rst        => rst_pix,
			rgb        => rgb,
			de         => de,
			h_sync     => h_sync,
			v_sync     => v_sync,
			tmds_clk_p => tmds_clk_p,
			tmds_clk_n => tmds_clk_n,
			tmds_d_p   => tmds_d_p,
			tmds_d_n   => tmds_d_n
		);

END ARCHITECTURE structural;
