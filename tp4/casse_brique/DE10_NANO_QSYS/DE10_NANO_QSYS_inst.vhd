	component DE10_NANO_QSYS is
		port (
			clk_clk                       : in  std_logic                    := 'X';             -- clk
			pll_sys_locked_export         : out std_logic;                                       -- export
			pll_sys_outclk2_clk           : out std_logic;                                       -- clk
			reset_reset_n                 : in  std_logic                    := 'X';             -- reset_n
			sw_external_connection_export : in  std_logic_vector(9 downto 0) := (others => 'X')  -- export
		);
	end component DE10_NANO_QSYS;

	u0 : component DE10_NANO_QSYS
		port map (
			clk_clk                       => CONNECTED_TO_clk_clk,                       --                    clk.clk
			pll_sys_locked_export         => CONNECTED_TO_pll_sys_locked_export,         --         pll_sys_locked.export
			pll_sys_outclk2_clk           => CONNECTED_TO_pll_sys_outclk2_clk,           --        pll_sys_outclk2.clk
			reset_reset_n                 => CONNECTED_TO_reset_reset_n,                 --                  reset.reset_n
			sw_external_connection_export => CONNECTED_TO_sw_external_connection_export  -- sw_external_connection.export
		);

