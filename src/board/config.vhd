-- Project numbers shared by the board top and the tests.

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;

PACKAGE config IS

	CONSTANT k           : natural := 36;
	CONSTANT zoom_max    : natural := 25;
	CONSTANT delta_idx_c : natural := 32; -- pan step in pixels (2.5% of 1280)
	-- pixel step at zoom 0 = 4.0625/1280 in Q4.32 (exact pan step through zoom 25)
	CONSTANT ratio_c : signed(k - 1 DOWNTO 0) := to_signed(16#00D00000#, k);

END PACKAGE config;
