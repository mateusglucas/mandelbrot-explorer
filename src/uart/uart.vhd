-- UART wrapper: uart_rx + commands
-- Parser stays in reset while en is low (scheduler scanning).

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;

ENTITY uart IS
	GENERIC (
		clk_hz : natural := 81_000_000;
		baud   : natural := 115_200
	);
	PORT (
		clk      : IN    std_logic;
		rst      : IN    std_logic;
		en       : IN    std_logic;
		rx       : IN    std_logic;
		inc_x    : OUT   std_logic;
		dec_x    : OUT   std_logic;
		inc_y    : OUT   std_logic;
		dec_y    : OUT   std_logic;
		inc_zoom : OUT   std_logic;
		dec_zoom : OUT   std_logic;
		reset    : OUT   std_logic
	);
END ENTITY uart;

ARCHITECTURE structural OF uart IS

	SIGNAL rx_data  : std_logic_vector(7 DOWNTO 0);
	SIGNAL rx_valid : std_logic;

BEGIN

	RX_U : ENTITY work.uart_rx
		GENERIC MAP (
			clk_hz => clk_hz,
			baud   => baud
		)
		PORT MAP (
			clk   => clk,
			rx    => rx,
			data  => rx_data,
			valid => rx_valid
		);

	CMD : ENTITY work.commands
		PORT MAP (
			clk      => clk,
			rst      => rst OR (NOT en),
			data     => rx_data,
			valid    => rx_valid,
			inc_x    => inc_x,
			dec_x    => dec_x,
			inc_y    => inc_y,
			dec_y    => dec_y,
			inc_zoom => inc_zoom,
			dec_zoom => dec_zoom,
			reset    => reset
		);

END ARCHITECTURE structural;
