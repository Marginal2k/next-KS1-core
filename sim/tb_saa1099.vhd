--
-- Unit test of rtl/machine/saa1099.vhd (GHDL)
--
-- 1. channel 0 tone, octave 4, freq 0, amplitude #F0 (right only):
--    half period = 511 * 16 ce = 8176 ce of 8 MHz -> 489 Hz; o_R toggles
--    between 0 and the level, o_L stays 0
-- 2. channel 2 with envelope #82 (enabled, shape 1 = max) and the mixer off:
--    a steady level (37 = 28 * 15 * 91 >> 10), as SAM Coupe sample playback uses
-- 3. sound off (#1C = 0): outputs 0
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_saa1099 is
end entity;

architecture sim of tb_saa1099 is
   signal clk   : std_logic := '0';
   signal ce    : std_logic := '0';
   signal rst   : std_logic := '1';
   signal wr    : std_logic := '0';
   signal a0    : std_logic := '0';
   signal di    : std_logic_vector(7 downto 0) := (others => '0');
   signal o_l, o_r : std_logic_vector(7 downto 0);
   signal acc   : natural := 0;
   signal done  : boolean := false;
begin

   clk <= not clk after 17.857 ns when not done;    -- 28 MHz

   process (clk)                                      -- 8 MHz = 2/7
   begin
      if rising_edge(clk) then
         if acc >= 5 then acc <= acc - 5; ce <= '1'; else acc <= acc + 2; ce <= '0'; end if;
      end if;
   end process;

   dut : entity work.saa1099
   port map (i_CLK => clk, i_CE => ce, i_reset => rst, i_wr => wr, i_a0 => a0, i_di => di, o_L => o_l, o_R => o_r);

   process
      procedure w (reg : natural; val : natural) is
      begin
         wait until rising_edge(clk);
         wr <= '1'; a0 <= '1'; di <= std_logic_vector(to_unsigned(reg, 8));
         wait until rising_edge(clk);
         wr <= '0';
         wait until rising_edge(clk);
         wr <= '1'; a0 <= '0'; di <= std_logic_vector(to_unsigned(val, 8));
         wait until rising_edge(clk);
         wr <= '0';
      end procedure;

      variable edges : natural;
      variable t0, t1 : time;
      variable maxl, maxr : natural;
      variable last : std_logic_vector(7 downto 0);
   begin
      wait for 200 ns;
      rst <= '0';
      w(16#1C#, 2); w(16#1C#, 1);       -- reset generators, sound on
      w(16#00#, 16#F0#);                -- ch0 amplitude: right F, left 0
      w(16#08#, 0);                     -- ch0 freq 0
      w(16#10#, 4);                     -- ch0 octave 4
      w(16#14#, 1);                     -- tone on ch0

      -- measure o_R rising edges over 20 ms (after reset the counter still
      -- holds the octave 0 period, ~16 ms, before the new one is loaded)
      wait for 18 ms;
      edges := 0; maxl := 0; maxr := 0; t0 := now; last := o_r;
      while now - t0 < 20 ms loop
         wait until rising_edge(clk);
         if unsigned(o_r) > maxr then maxr := to_integer(unsigned(o_r)); end if;
         if unsigned(o_l) > maxl then maxl := to_integer(unsigned(o_l)); end if;
         if unsigned(last) = 0 and unsigned(o_r) /= 0 then edges := edges + 1; end if;
         last := o_r;
      end loop;
      report "tone: " & integer'image(edges) & " periods in 20 ms (expect ~9.8), max R " &
             integer'image(maxr) & ", max L " & integer'image(maxl);
      assert edges >= 9 and edges <= 10 report "TONE FREQUENCY WRONG" severity error;
      assert maxr > 0 and maxl = 0 report "TONE LEVEL WRONG" severity error;

      -- envelope on channel 2: tone off, amplitude FF, envelope #82 (max level)
      w(16#14#, 0);
      w(16#02#, 16#FF#);
      w(16#18#, 16#82#);
      wait for 2 ms;
      report "envelope max: L " & integer'image(to_integer(unsigned(o_l))) & " R " & integer'image(to_integer(unsigned(o_r)));
      assert unsigned(o_l) = 37 and unsigned(o_r) = 37 report "envelope with the mixer off is a DC level (SAM sample playback)" severity error;
      w(16#14#, 4);                     -- tone on ch2 (freq 0, octave 0: 15.6 Hz)
      maxl := 0; t0 := now;
      while now - t0 < 70 ms loop
         wait until rising_edge(clk);
         if unsigned(o_l) > maxl then maxl := to_integer(unsigned(o_l)); end if;
      end loop;
      report "envelope + tone: max L " & integer'image(maxl);
      assert maxl > 0 report "ENVELOPE CHANNEL SILENT" severity error;

      w(16#1C#, 0);                     -- sound off
      wait for 100 us;
      assert unsigned(o_l) = 0 and unsigned(o_r) = 0 report "SOUND OFF NOT SILENT" severity error;
      report "TB_SAA1099 DONE";
      done <= true;
      wait;
   end process;

end architecture;
