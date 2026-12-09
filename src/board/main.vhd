-- Board top: Tang Nano 20K (GW2AR-18C)
--
-- clk_calc (64.8 MHz) + clk_sdram phase 1010: UART → commands → mandelbrot_core → sdram_fb
-- pclk (37.125 MHz): video line-buffer readout → palette → HDMI 1280x720@30
-- Frame buffer is 1280x720×8 in SIP SDRAM (1:1)

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.config.ALL;
	USE work.utils.ALL;

ENTITY main IS
	PORT (
		clk_27        : IN    std_logic;
		uart_rx       : IN    std_logic;
		led           : OUT   std_logic_vector(5 DOWNTO 0);  -- active low
		tmds_clk_p    : OUT   std_logic;
		tmds_clk_n    : OUT   std_logic;
		tmds_d_p      : OUT   std_logic_vector(2 DOWNTO 0);
		tmds_d_n      : OUT   std_logic_vector(2 DOWNTO 0);
		o_sdram_clk   : OUT   std_logic;
		o_sdram_cke   : OUT   std_logic;
		o_sdram_cs_n  : OUT   std_logic;
		o_sdram_cas_n : OUT   std_logic;
		o_sdram_ras_n : OUT   std_logic;
		o_sdram_wen_n : OUT   std_logic;
		o_sdram_dqm   : OUT   std_logic_vector(3 DOWNTO 0);
		o_sdram_addr  : OUT   std_logic_vector(10 DOWNTO 0);
		o_sdram_ba    : OUT   std_logic_vector(1 DOWNTO 0);
		io_sdram_dq   : INOUT std_logic_vector(31 DOWNTO 0)
	);
END ENTITY main;

ARCHITECTURE structural OF main IS

	-- 64.8 MHz: 27*(11+1)/(4+1). VCO = 64.8*16 = 1036.8. Same set that worked on nand2mario bring-up.
	CONSTANT calc_idiv   : integer := 4;
	CONSTANT calc_fbdiv  : integer := 11;
	CONSTANT calc_odiv   : integer := 16;
	CONSTANT clk_calc_hz : natural := 64_800_000;

	CONSTANT res_h    : natural := 1280;
	CONSTANT res_v    : natural := 720;
	CONSTANT max_iter : natural := 1023;
	CONSTANT w_data   : natural := 8;
	CONSTANT w_zoom   : natural := bits_of(zoom_max);
	CONSTANT w_addr   : natural := bits_of(res_h * res_v - 1);
	CONSTANT w_row    : natural := bits_of(res_v - 1);
	CONSTANT w_col    : natural := bits_of(res_h - 1);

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

	SIGNAL clk_calc, clk_sdram, lock_calc : std_logic;
	SIGNAL clk_ser,  lock_ser             : std_logic;
	SIGNAL pclk                           : std_logic;

	SIGNAL por_cnt      : unsigned(15 DOWNTO 0);
	SIGNAL por          : std_logic;
	SIGNAL rst          : std_logic;
	SIGNAL rst_n        : std_logic;
	SIGNAL rst_pix_sync : std_logic_vector(1 DOWNTO 0);
	SIGNAL rst_pix      : std_logic;

	SIGNAL rx_data            : std_logic_vector(7 DOWNTO 0);
	SIGNAL rx_valid           : std_logic;
	SIGNAL inc_x,    dec_x    : std_logic;
	SIGNAL inc_y,    dec_y    : std_logic;
	SIGNAL inc_zoom, dec_zoom : std_logic;
	SIGNAL cmd_reset          : std_logic;
	SIGNAL sched_valid        : std_logic;

	SIGNAL zoom      : unsigned(w_zoom - 1 DOWNTO 0);
	SIGNAL heartbeat : unsigned(25 DOWNTO 0);

	SIGNAL fb_init              : std_logic;
	SIGNAL wr_ready, wr_en      : std_logic;
	SIGNAL wr_addr              : unsigned(w_addr - 1 DOWNTO 0);
	SIGNAL wr_data              : std_logic_vector(w_data - 1 DOWNTO 0);
	SIGNAL offset_x             : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL offset_y             : unsigned(w_row - 1 DOWNTO 0);

	SIGNAL rd_en   : std_logic;
	SIGNAL rd_row  : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL rd_col  : unsigned(w_col - 1 DOWNTO 0);
	SIGNAL req_row : unsigned(w_row - 1 DOWNTO 0);
	SIGNAL rd_data : std_logic_vector(w_data - 1 DOWNTO 0);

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
			fclkin       => "27",
			idiv_sel     => CALC_IDIV,
			fbdiv_sel    => CALC_FBDIV,
			odiv_sel     => CALC_ODIV,
			psda_sel     => "1010"
		)
		PORT MAP (
			clkin   => clk_27,
			clkout  => clk_calc,
			clkoutp => clk_sdram,
			lock    => lock_calc
		);

	-- 185.625 MHz = 5 * 37.125 MHz → 720p30 with the same porches as 720p60
	PLL_SER : ENTITY work.pll
		GENERIC MAP (
			fclkin    => "27",
			idiv_sel  => 7,
			fbdiv_sel => 54,
			odiv_sel  => 4
		)
		PORT MAP (
			clkin   => clk_27,
			clkout  => clk_ser,
			clkoutp => OPEN,
			lock    => lock_ser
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
			rst       <= por OR cmd_reset OR (NOT fb_init);
			heartbeat <= heartbeat + 1;
		END IF;

	END PROCESS;

	rst_n <= lock_calc AND (NOT por);

	PROCESS (pclk, lock_ser) IS
	BEGIN

		IF (lock_ser = '0') THEN
			rst_pix_sync <= (OTHERS => '1');
		ELSIF RISING_EDGE(pclk) THEN
			rst_pix_sync <= rst_pix_sync(0) & '0';
		END IF;

	END PROCESS;

	rst_pix <= rst_pix_sync(1);

	---------------------------------------------------------------------------
	-- UART → nav pulses
	---------------------------------------------------------------------------
	RX : ENTITY work.uart_rx
		GENERIC MAP (
			clk_hz => CLK_CALC_HZ, baud => 115_200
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
			reset    => cmd_reset
		);

	---------------------------------------------------------------------------
	-- compute + SDRAM framebuffer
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
			offset_x    => offset_x,
			offset_y    => offset_y,
			wr_ready    => wr_ready,
			wr_en       => wr_en,
			wr_addr     => wr_addr,
			wr_data     => wr_data
		);

	FB : ENTITY work.sdram_fb
		GENERIC MAP (
			fb_h   => RES_H,
			fb_v   => RES_V,
			w_data => W_DATA,
			clk_hz => CLK_CALC_HZ
		)
		PORT MAP (
			clk        => clk_calc,
			clk_sdram  => clk_sdram,
			rst_n      => rst_n,
			init_done  => fb_init,
			wr_ready   => wr_ready,
			wr_en      => wr_en,
			wr_addr    => wr_addr,
			wr_data    => wr_data,
			offset_x   => offset_x,
			offset_y   => offset_y,
			clk_rd     => pclk,
			rd_rst     => rst_pix,
			rd_en      => rd_en,
			rd_col     => rd_col,
			rd_row     => rd_row,
			req_row    => req_row,
			rd_data    => rd_data,
			sdram_dq   => io_sdram_dq,
			sdram_a    => o_sdram_addr,
			sdram_ba   => o_sdram_ba,
			sdram_ncs  => o_sdram_cs_n,
			sdram_nwe  => o_sdram_wen_n,
			sdram_nras => o_sdram_ras_n,
			sdram_ncas => o_sdram_cas_n,
			sdram_clk  => o_sdram_clk,
			sdram_cke  => o_sdram_cke,
			sdram_dqm  => o_sdram_dqm
		);

	-- led0 = SDRAM init; led1..4 = zoom; led5 = heartbeat
	led(0)          <= NOT fb_init;
	led(4 DOWNTO 1) <= NOT STD_LOGIC_VECTOR(resize(zoom(3 DOWNTO 0), 4));
	led(5)          <= NOT heartbeat(25);

	---------------------------------------------------------------------------
	-- video + HDMI
	---------------------------------------------------------------------------
	VID : ENTITY work.video
		GENERIC MAP (
			res_h     => RES_H,
			res_v     => RES_V,
			w_data    => W_DATA,
			h_visible => 1280,
			h_fporch  => 110,
			h_sync_w  => 40,
			h_bporch  => 220,
			v_visible => 720,
			v_fporch  => 5,
			v_sync_w  => 5,
			v_bporch  => 20
		)
		PORT MAP (
			clk     => pclk,
			rst     => rst_pix,
			rd_en   => rd_en,
			rd_col  => rd_col,
			rd_row  => rd_row,
			req_row => req_row,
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
