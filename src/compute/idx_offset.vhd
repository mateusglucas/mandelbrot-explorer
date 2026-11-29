-- idx_offset: block to store pixel index offset

LIBRARY ieee;
	USE ieee.std_logic_1164.ALL;
	USE ieee.numeric_std.ALL;
	USE work.utils.ALL;

ENTITY idx_offset IS
	GENERIC (
		res       : natural;
		delta_idx : natural
	);
	PORT (
		clk      : IN    std_logic;
		rst      : IN    std_logic;
		zoom_inc : IN    std_logic;
		zoom_dec : IN    std_logic;
		idx_inc  : IN    std_logic;
		idx_dec  : IN    std_logic;
		offset   : OUT   unsigned(bits_of(res - 1) - 1 DOWNTO 0)
	);
END ENTITY idx_offset;

ARCHITECTURE behavioral OF idx_offset IS

	CONSTANT delta_idx_unsigned : unsigned(bits_of(delta_idx) - 1 DOWNTO 0) := to_unsigned(delta_idx, bits_of(delta_idx));

	SIGNAL offset_i   : unsigned(bits_of(res - 1) - 1 DOWNTO 0);
	SIGNAL rst_offset : std_logic;

BEGIN

	offset <= offset_i;

	rst_offset <= rst OR (zoom_inc XOR zoom_dec);

	PROCESS (clk) IS

		VARIABLE offset_sum  : unsigned(bits_of(2 * (res - 1)) - 1 DOWNTO 0);
		VARIABLE offset_diff : unsigned(bits_of(res - 1) - 1 DOWNTO 0);

	BEGIN

		IF RISING_EDGE(clk) THEN
			IF (rst_offset = '1') THEN
				offset_i <= (OTHERS => '0');
			ELSIF (idx_inc = '1' XOR idx_dec = '1') THEN
				IF (idx_inc = '1') THEN
					offset_sum := resize(offset_i, bits_of(2 * (res - 1))) + resize(delta_idx_unsigned, bits_of(2 * (res - 1)));
					IF (offset_sum >= res) THEN
						offset_sum := offset_sum - to_unsigned(res, bits_of(2 * (res - 1)));
					END IF;
					offset_i <= resize(offset_sum, bits_of(res - 1));
				ELSE
					IF (offset_i >= delta_idx_unsigned) THEN
						offset_diff := offset_i - resize(delta_idx_unsigned, bits_of(res - 1));
					ELSE
						offset_diff := offset_i + resize(to_unsigned(res, bits_of(res)) - resize(delta_idx_unsigned, bits_of(res)), bits_of(res - 1));
					END IF;
					offset_i <= offset_diff;
				END IF;
			END IF;
		END IF;

	END PROCESS;

END ARCHITECTURE behavioral;
