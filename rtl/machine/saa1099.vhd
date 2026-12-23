--
-- SAA1099 sound generator (VHDL)
--
-- Line by line translation of MiSTer ZX-Spectrum rtl/saa1099.sv
--   Copyright (C) 2016 Sorgelig
--   Based on SAA1099.v code from Miguel Angel Rodriguez Jodar
--   Based on SAASound code from Dave Hooper
--
-- This program is free software; you can redistribute it and/or modify it
-- under the terms of the GNU General Public License as published by the Free
-- Software Foundation; either version 2 of the License, or (at your option)
-- any later version.
--
-- Differences from the original:
--   * one entity; the triplet / tone / noise / amp / mixer modules are
--     processes over arrays indexed by channel 0..5 (triplet = ch / 3)
--   * enabling the envelope loads the shape of that same write
--   * the bus is a one clock write strobe (i_wr, i_a0, i_di) instead of
--     cs_n / wr_n edge detection; i_a0 = 1 writes the address register
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity saa1099 is
   port
   (
      i_CLK    : in  std_logic;
      i_CE     : in  std_logic;                       -- 8 MHz
      i_reset  : in  std_logic;
      i_wr     : in  std_logic;                       -- one clock
      i_a0     : in  std_logic;                       -- 0 data, 1 address
      i_di     : in  std_logic_vector(7 downto 0);
      o_L      : out std_logic_vector(7 downto 0);
      o_R      : out std_logic_vector(7 downto 0)
   );
end entity;

architecture rtl of saa1099 is

   type byte6_t  is array (0 to 5) of std_logic_vector(7 downto 0);
   type oct6_t   is array (0 to 5) of std_logic_vector(2 downto 0);
   type cnt6_t   is array (0 to 5) of unsigned(16 downto 0);
   type byte2_t  is array (0 to 1) of std_logic_vector(7 downto 0);
   type lfsr2_t  is array (0 to 1) of std_logic_vector(16 downto 0);
   type ncnt2_t  is array (0 to 1) of unsigned(10 downto 0);
   type nib2_t   is array (0 to 1) of unsigned(3 downto 0);
   type shp2_t   is array (0 to 1) of std_logic_vector(2 downto 0);
   type v9_6_t   is array (0 to 5) of unsigned(8 downto 0);

   signal amplit     : byte6_t := (others => (others => '0'));
   signal freq       : byte6_t := (others => (others => '0'));
   signal oct10, oct32, oct54 : std_logic_vector(7 downto 0) := (others => '0');
   signal freqenable : std_logic_vector(7 downto 0) := (others => '0');
   signal noiseenable: std_logic_vector(7 downto 0) := (others => '0');
   signal noisegen   : std_logic_vector(7 downto 0) := (others => '0');
   signal envreg     : byte2_t := (others => (others => '0'));
   signal ctrl       : std_logic_vector(7 downto 0) := (others => '0');
   signal addr       : std_logic_vector(4 downto 0) := (others => '0');

   signal rst        : std_logic;
   signal wr         : std_logic := '0';
   signal wr_a0      : std_logic := '0';
   signal wr_di      : std_logic_vector(4 downto 0) := (others => '0');
   signal wr_addr    : std_logic_vector(1 downto 0);  -- per triplet
   signal wr_data    : std_logic_vector(1 downto 0);

   -- tone generators
   signal octave     : oct6_t;
   signal tcount     : cnt6_t := (others => (others => '0'));
   signal tone       : std_logic_vector(5 downto 0) := (others => '0');
   signal tpulse     : std_logic_vector(5 downto 0) := (others => '0');

   -- noise generators (one per triplet)
   signal lfsr       : lfsr2_t := (others => (others => '0'));
   signal ncount     : ncnt2_t := (others => (others => '0'));
   signal noise      : std_logic_vector(1 downto 0);

   -- envelope (on channel 2 of each triplet)
   signal shape      : shp2_t := (others => (others => '0'));
   signal stereo     : std_logic_vector(1 downto 0) := (others => '0');
   signal eclock     : std_logic_vector(1 downto 0) := (others => '0');
   signal phase      : std_logic_vector(1 downto 0) := (others => '0');
   signal new_data   : std_logic_vector(1 downto 0) := (others => '0');
   signal ecounter   : nib2_t := (others => (others => '0'));
   signal env_en_d   : std_logic_vector(1 downto 0) := (others => '0');
   signal env_l      : nib2_t;
   signal env_r      : nib2_t;

   signal out_l, out_r : v9_6_t;
   signal sum_l, sum_r : unsigned(11 downto 0);
   signal mix_l, mix_r : unsigned(17 downto 0);
   signal ce_d       : std_logic := '0';

   function noise_count (nf : std_logic_vector(1 downto 0)) return unsigned is
   begin
      return shift_left(to_unsigned(256, 11), to_integer(unsigned(nf))) - 1;
   end function;

   function tone_count (f : std_logic_vector(7 downto 0); o : std_logic_vector(2 downto 0)) return unsigned is
      variable v : unsigned(16 downto 0);
   begin
      v := to_unsigned(511, 17) - unsigned(f);
      return shift_left(v, 8 - to_integer(unsigned(o))) - 1;
   end function;

   -- env[shape][phase] -> waveform: 0 zero, 1 max, 2 down, 3 up
   function wave (s : std_logic_vector(2 downto 0); p : std_logic) return natural is
   begin
      case s is
         when "000"         => return 0;
         when "001"         => return 1;
         when "010" | "011" => if p = '0' then return 2; else return 0; end if;
         when "100" | "101" => if p = '0' then return 3; else return 2; end if;
         when others        => if p = '0' then return 3; else return 0; end if;
      end case;
   end function;

   function level (w : natural; c : unsigned(3 downto 0)) return unsigned is
   begin
      case w is
         when 0      => return "0000";
         when 1      => return "1111";
         when 2      => return 15 - c;
         when others => return c;
      end case;
   end function;

   function mul_env (vol : unsigned(4 downto 0); env : unsigned(3 downto 0)) return unsigned is
      variable r : unsigned(8 downto 0) := (others => '0');
   begin
      if env(0) = '1' then r := r + resize(vol, 9); end if;
      if env(1) = '1' then r := r + shift_left(resize(vol, 9), 1); end if;
      if env(2) = '1' then r := r + shift_left(resize(vol, 9), 2); end if;
      if env(3) = '1' then r := r + shift_left(resize(vol, 9), 3); end if;
      return r;
   end function;

begin

   rst <= i_reset or ctrl(1);

   -- registers

   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         wr <= '0';
         if i_reset = '1' then
            addr <= (others => '0');
            amplit <= (others => (others => '0'));
            freq <= (others => (others => '0'));
            oct10 <= (others => '0'); oct32 <= (others => '0'); oct54 <= (others => '0');
            freqenable <= (others => '0'); noiseenable <= (others => '0'); noisegen <= (others => '0');
            envreg <= (others => (others => '0'));
            ctrl <= (others => '0');
         elsif i_wr = '1' then
            wr <= '1';
            wr_a0 <= i_a0;
            wr_di <= i_di(4 downto 0);
            if i_a0 = '1' then
               addr <= i_di(4 downto 0);
            else
               case to_integer(unsigned(addr)) is
                  when 16#00# to 16#05# => amplit(to_integer(unsigned(addr(2 downto 0)))) <= i_di;
                  when 16#08# to 16#0D# => freq(to_integer(unsigned(addr(2 downto 0)))) <= i_di;
                  when 16#10# => oct10 <= i_di;
                  when 16#11# => oct32 <= i_di;
                  when 16#12# => oct54 <= i_di;
                  when 16#14# => freqenable <= i_di;
                  when 16#15# => noiseenable <= i_di;
                  when 16#16# => noisegen <= i_di;
                  when 16#18# => envreg(0) <= i_di;
                  when 16#19# => envreg(1) <= i_di;
                  when 16#1C# => ctrl <= i_di;
                  when others => null;
               end case;
            end if;
         end if;
      end if;
   end process;

   wr_addr(0) <= wr and wr_a0 when wr_di = "11000" else '0';
   wr_addr(1) <= wr and wr_a0 when wr_di = "11001" else '0';
   wr_data(0) <= wr and not wr_a0 when addr = "11000" else '0';
   wr_data(1) <= wr and not wr_a0 when addr = "11001" else '0';

   octave(0) <= oct10(2 downto 0);
   octave(1) <= oct10(6 downto 4);
   octave(2) <= oct32(2 downto 0);
   octave(3) <= oct32(6 downto 4);
   octave(4) <= oct54(2 downto 0);
   octave(5) <= oct54(6 downto 4);

   -- tone generators

   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         for i in 0 to 5 loop
            tpulse(i) <= '0';
            if rst = '1' then
               tcount(i) <= tone_count(freq(i), octave(i));
               tone(i) <= '0';
            elsif i_CE = '1' then
               if tcount(i) = 0 then
                  tcount(i) <= tone_count(freq(i), octave(i));
                  tpulse(i) <= '1';
                  tone(i) <= not tone(i);
               else
                  tcount(i) <= tcount(i) - 1;
               end if;
            end if;
         end loop;
      end if;
   end process;

   -- noise generators: clocked by the 8 MHz divider or by tone 0 of the triplet

   process (i_CLK)
      variable nf  : std_logic_vector(1 downto 0);
      variable fb  : std_logic;
   begin
      if rising_edge(i_CLK) then
         for t in 0 to 1 loop
            if t = 0 then nf := noisegen(1 downto 0); else nf := noisegen(5 downto 4); end if;
            fb := lfsr(t)(0) xor lfsr(t)(2);
            if unsigned(lfsr(t)) = 0 then fb := not fb; end if;
            if rst = '1' then
               ncount(t) <= noise_count(nf);
            elsif nf /= "11" then
               if i_CE = '1' then
                  if ncount(t) = 0 then
                     ncount(t) <= noise_count(nf);
                     lfsr(t) <= fb & lfsr(t)(16 downto 1);
                  else
                     ncount(t) <= ncount(t) - 1;
                  end if;
               end if;
            elsif tpulse(3 * t) = '1' then
               lfsr(t) <= fb & lfsr(t)(16 downto 1);
            end if;
         end loop;
      end if;
   end process;

   noise(0) <= lfsr(0)(0);
   noise(1) <= lfsr(1)(0);

   -- envelope generators: clocked by tone 1 of the triplet or by an address write

   process (i_CLK)
      variable res  : std_logic;
      variable mask : unsigned(3 downto 0);
      variable clk_e: std_logic;
      variable ph   : std_logic;
   begin
      if rising_edge(i_CLK) then
         for t in 0 to 1 loop
            res := envreg(t)(4);
            mask := "000" & res;
            env_en_d(t) <= envreg(t)(7);
            -- env_en_d: the write that enables the envelope also loads its
            -- shape (MiSTer kept the shape latched one clock before)
            if rst = '1' or envreg(t)(7) = '0' or env_en_d(t) = '0' then
               new_data(t) <= '0';
               stereo(t) <= envreg(t)(0);
               shape(t) <= envreg(t)(3 downto 1);
               eclock(t) <= envreg(t)(5);
               phase(t) <= '0';
               ecounter(t) <= (others => '0');
            else
               if wr_data(t) = '1' then
                  new_data(t) <= '1';
               end if;
               if eclock(t) = '1' then clk_e := wr_addr(t); else clk_e := tpulse(3 * t + 1); end if;
               if clk_e = '1' then
                  if res = '1' then
                     ecounter(t) <= ecounter(t) + 2;
                  else
                     ecounter(t) <= ecounter(t) + 1;
                  end if;
                  if (ecounter(t) or mask) = 15 then
                     if shape(t) = "100" or shape(t) = "101" then ph := '1'; else ph := '0'; end if;
                     if phase(t) >= ph then
                        if shape(t)(0) = '0' then
                           ecounter(t) <= "1111";
                        end if;
                        if new_data(t) = '1' or shape(t)(0) = '1' then
                           new_data(t) <= '0';
                           stereo(t) <= envreg(t)(0);
                           shape(t) <= envreg(t)(3 downto 1);
                           eclock(t) <= envreg(t)(5);
                           phase(t) <= '0';
                           if new_data(t) = '1' then
                              ecounter(t) <= (others => '0');
                           end if;
                        end if;
                     else
                        phase(t) <= '1';
                     end if;
                  end if;
               end if;
            end if;
         end loop;
      end if;
   end process;

   g_env : for t in 0 to 1 generate
      signal mask : unsigned(3 downto 0);
   begin
      mask <= "000" & envreg(t)(4);
      env_l(t) <= level(wave(shape(t), phase(t)), ecounter(t)) and not mask;
      env_r(t) <= ((to_unsigned(15, 4) and not mask) - env_l(t)) when stereo(t) = '1' else env_l(t);
   end generate;

   -- amplifiers

   g_amp : for i in 0 to 5 generate
      signal mixmode : std_logic_vector(1 downto 0);
      signal outmix  : std_logic_vector(1 downto 0);
      signal enable  : std_logic;
      signal vm_l, vm_r : unsigned(8 downto 0);
      signal eo_l, eo_r : unsigned(8 downto 0);
      signal sel     : std_logic_vector(2 downto 0);
   begin
      mixmode <= noiseenable(i) & freqenable(i);
      with mixmode select outmix <=
         "00"                                                   when "00",
         tone(i) & '0'                                          when "01",
         noise(i / 3) & '0'                                     when "10",
         (tone(i) and not noise(i / 3)) & (tone(i) and noise(i / 3)) when others;

      -- only channel 2 of each triplet has the envelope
      enable <= envreg(i / 3)(7) when i mod 3 = 2 else '0';

      vm_l <= shift_right(unsigned(std_logic_vector'(amplit(i)(3 downto 1) & (amplit(i)(0) and not enable) & "00000")), 1)
              when outmix(0) = '1' else
              unsigned(std_logic_vector'(amplit(i)(3 downto 1) & (amplit(i)(0) and not enable) & "00000"));
      vm_r <= shift_right(unsigned(std_logic_vector'(amplit(i)(7 downto 5) & (amplit(i)(4) and not enable) & "00000")), 1)
              when outmix(0) = '1' else
              unsigned(std_logic_vector'(amplit(i)(7 downto 5) & (amplit(i)(4) and not enable) & "00000"));

      eo_l <= mul_env(vm_l(8 downto 4), env_l(i / 3));
      eo_r <= mul_env(vm_r(8 downto 4), env_r(i / 3));

      sel <= enable & outmix;
      out_l(i) <= eo_l when sel = "100" or sel = "101" else
                  vm_l when sel = "001" or sel = "010" else
                  (others => '0');
      out_r(i) <= eo_r when sel = "100" or sel = "101" else
                  vm_r when sel = "001" or sel = "010" else
                  (others => '0');
   end generate;

   -- output mixers: triplet sums are 11 bit, 91 * (sum0 + sum1) >> 10

   sum_l <= resize(resize(out_l(0), 11) + out_l(1) + out_l(2), 12) + resize(resize(out_l(3), 11) + out_l(4) + out_l(5), 12);
   sum_r <= resize(resize(out_r(0), 11) + out_r(1) + out_r(2), 12) + resize(resize(out_r(3), 11) + out_r(4) + out_r(5), 12);
   mix_l <= resize(sum_l * to_unsigned(91, 7), 18);
   mix_r <= resize(sum_r * to_unsigned(91, 7), 18);

   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         ce_d <= i_CE;
         if ce_d = '1' then
            if ctrl(0) = '0' then
               o_L <= (others => '0');
               o_R <= (others => '0');
            else
               o_L <= std_logic_vector(mix_l(17 downto 10));
               o_R <= std_logic_vector(mix_r(17 downto 10));
            end if;
         end if;
      end if;
   end process;

end architecture;
