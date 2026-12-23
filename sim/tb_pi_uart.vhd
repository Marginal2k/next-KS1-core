--
-- Unit test of rtl/machine/pi_uart.vhd (GHDL): Tx looped back to Rx.
-- 1. default 115200: status, send "AB", read them back (pop at the end of the read)
-- 2. prescaler 14 (2 Mbit): send 100 bytes, all arrive in order
-- 3. Rx overflow over 2047 bytes sets status bit 2
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_pi_uart is
end entity;

architecture sim of tb_pi_uart is
   signal clk   : std_logic := '0';
   signal rst   : std_logic := '1';
   signal rd, wr : std_logic := '0';
   signal reg   : std_logic_vector(1 downto 0) := "00";
   signal di, do : std_logic_vector(7 downto 0);
   signal line  : std_logic;
   signal done  : boolean := false;
begin
   clk <= not clk after 17.857 ns when not done;

   dut : entity work.pi_uart
   port map (i_CLK => clk, i_reset => rst, i_rd => rd, i_wr => wr, i_reg => reg,
             i_di => di, o_do => do, i_rx => line, o_tx => line);

   process
      procedure w (r : std_logic_vector(1 downto 0); v : natural) is
      begin
         wait until rising_edge(clk);
         reg <= r; di <= std_logic_vector(to_unsigned(v, 8)); wr <= '1';
         wait until rising_edge(clk);
         wr <= '0';
      end procedure;
      procedure r (rg : std_logic_vector(1 downto 0); v : out natural) is
      begin
         wait until rising_edge(clk);
         reg <= rg;
         wait until rising_edge(clk);
         wait until rising_edge(clk);
         v := to_integer(unsigned(do));          -- CPU samples, then the read ends
         rd <= '1';
         wait until rising_edge(clk);
         rd <= '0';
         wait until rising_edge(clk);
      end procedure;
      procedure send (v : natural) is
         variable s : natural;
      begin
         loop
            r("11", s);
            exit when (s / 2) mod 2 = 0;           -- Tx not full
         end loop;
         w("11", v);
      end procedure;
      variable s, v : natural;
      variable errs : natural := 0;
   begin
      wait for 200 ns;
      rst <= '0';
      r("11", s);
      report "status after reset = " & integer'image(s) & " (expect 16: Tx empty)";
      if s /= 16 then errs := errs + 1; end if;
      r("01", s);
      if s /= 64 then errs := errs + 1; report "153B wrong" severity error; end if;

      send(65); send(66);
      wait for 200 us;                             -- 2 bytes at 115200 = 174 us
      r("11", s);
      if s mod 2 /= 1 then errs := errs + 1; report "no Rx data" severity error; end if;
      r("00", v); if v /= 65 then errs := errs + 1; report "byte 1 = " & integer'image(v) severity error; end if;
      r("00", v); if v /= 66 then errs := errs + 1; report "byte 2 = " & integer'image(v) severity error; end if;
      r("11", s);
      if s mod 2 /= 0 then errs := errs + 1; report "Rx not empty" severity error; end if;
      r("00", v); if v /= 0 then errs := errs + 1; report "empty read not 0" severity error; end if;

      -- 2 Mbit: prescaler 14
      w("00", 14); w("00", 16#80#);
      for i in 0 to 99 loop send(i * 7 mod 256); end loop;
      wait for 20 us;
      for i in 0 to 99 loop
         r("00", v);
         if v /= i * 7 mod 256 then errs := errs + 1; report "2M byte " & integer'image(i) & " = " & integer'image(v) severity error; end if;
      end loop;

      -- overflow
      for i in 0 to 2099 loop send(i mod 256); end loop;
      wait for 20 us;
      r("11", s);
      report "status after 2100 bytes = " & integer'image(s) & " (expect bits 3, 2, 0)";
      if (s / 4) mod 2 /= 1 or (s / 8) mod 2 /= 1 then errs := errs + 1; report "overflow/near full not set" severity error; end if;
      r("00", v);
      if v /= 0 then errs := errs + 1; report "first byte after overflow = " & integer'image(v) severity error; end if;

      report "TB_PI_UART DONE, errors: " & integer'image(errs);
      done <= true;
      wait;
   end process;
end architecture;
