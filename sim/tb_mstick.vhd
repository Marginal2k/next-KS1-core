-- Unit test for membrane_stick (Next joystick -> membrane keys) with the KS1
-- change: Sinclair 1/2 and Cursor take the extra buttons (C A START Y Z X
-- MODE, bits 5..11) from the user defined map, as Kempston does.
-- Run: tools/sim_mstick.sh. The keymap RAM is a Xilinx core, so a plain
-- model of it (initialised as keyjoy_64_6.coe) is in this file.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity keyjoy_sdpram_64_6 is
   port (
      a    : in  std_logic_vector(5 downto 0);
      d    : in  std_logic_vector(5 downto 0);
      dpra : in  std_logic_vector(5 downto 0);
      clk  : in  std_logic;
      we   : in  std_logic;
      dpo  : out std_logic_vector(5 downto 0)
   );
end entity;

architecture model of keyjoy_sdpram_64_6 is
   type mem_t is array (0 to 63) of std_logic_vector(5 downto 0);
   -- per side: Sinclair 1 (0..4), Sinclair 2 (5..9), Cursor (10..14), 15 unused,
   -- user defined (16..27, none = 000111), 28..31 unused
   constant c_side : mem_t := (
      "100011", "100100", "100010", "100001", "100000",
      "011001", "011000", "011010", "011011", "011100",
      "100010", "011100", "100100", "100011", "100000",
      "111111", others => "000111");
   function init return mem_t is
      variable m : mem_t;
   begin
      for i in 0 to 31 loop
         m(i) := c_side(i);
         m(32 + i) := c_side(i);
      end loop;
      return m;
   end function;
   signal mem : mem_t := init;
begin
   process (clk)
   begin
      if rising_edge(clk) then
         if we = '1' then
            mem(to_integer(unsigned(a))) <= d;
         end if;
      end if;
   end process;
   dpo <= mem(to_integer(unsigned(dpra)));
end architecture;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_mstick is
end entity;

architecture sim of tb_mstick is
   signal clk, clk_en, we : std_logic := '0';
   signal jl, jr : std_logic_vector(11 downto 0) := (others => '0');
   signal tl, tr : std_logic_vector(2 downto 0) := "011";
   signal row    : std_logic_vector(2 downto 0) := "000";
   signal col    : std_logic_vector(6 downto 0);
   signal ka     : std_logic_vector(4 downto 0) := (others => '0');
   signal kd     : std_logic_vector(5 downto 0) := (others => '0');
   signal done   : boolean := false;
   signal fails  : natural := 0;
begin
   clk <= not clk after 5 ns when not done;

   process
   begin
      while not done loop
         for i in 1 to 39 loop wait until rising_edge(clk); end loop;
         clk_en <= '1';
         wait until rising_edge(clk);
         clk_en <= '0';
      end loop;
      wait;
   end process;

   dut : entity work.membrane_stick
      port map (
         i_CLK => clk, i_CLK_EN => clk_en, i_reset => '0', i_joy_en_n => '0',
         i_joy_left => jl, i_joy_left_type => tl,
         i_joy_right => jr, i_joy_right_type => tr,
         i_membrane_row => row, o_membrane_col => col,
         i_keymap_addr => ka, i_keymap_data => kd, i_keymap_we => we);

   process
      procedure put (side : std_logic; btn : natural; d : std_logic_vector(5 downto 0)) is
      begin
         wait until rising_edge(clk);
         ka <= side & std_logic_vector(to_unsigned(btn, 4));
         kd <= d;
         we <= '1';
         wait until rising_edge(clk);
         we <= '0';
      end procedure;

      procedure check (name : string; r : natural; expect : std_logic_vector(6 downto 0)) is
      begin
         row <= std_logic_vector(to_unsigned(r, 3));
         for i in 1 to 3 loop wait until clk_en = '1'; end loop;
         wait until rising_edge(clk);
         if col = expect then
            report "ok   " & name;
         else
            report "FAIL " & name & ": row " & integer'image(r) & " cols " & to_string(col) & ", want " & to_string(expect);
            fails <= fails + 1;
         end if;
      end procedure;
   begin
      -- extras: left C (bit 5) = SPACE (row 7 col 0), right A (bit 6) = Z (row 0 col 1),
      -- left MODE (bit 11) = ENTER (row 6 col 0)
      put('0', 5, "111000");
      put('1', 6, "000001");
      put('0', 11, "110000");

      tl <= "011"; tr <= "010";                     -- Sinclair 1 left, Cursor right
      jl <= (0 => '1', others => '0');              -- right on Sinclair 1 = 7
      check("Sinclair 1 right = 7", 4, "1110111");
      jl <= (5 => '1', others => '0');              -- C = SPACE
      check("Sinclair 1 C = SPACE", 7, "1111110");
      check("Sinclair 1 C: nothing on row 4", 4, "1111111");
      jl <= (11 => '1', others => '0');             -- MODE = ENTER
      check("Sinclair 1 MODE = ENTER", 6, "1111110");
      jl <= (8 => '1', others => '0');              -- Y: no key
      check("Sinclair 1 Y: no key (row 7)", 7, "1111111");
      jl <= (others => '0');
      jr <= (6 => '1', others => '0');              -- right A = Z
      check("Cursor A = Z", 0, "1111101");
      jr <= (4 => '1', others => '0');              -- Cursor fire = 0
      check("Cursor fire = 0", 4, "1111110");
      jr <= (others => '0');
      tl <= "000";                                  -- Sinclair 2: fire = 5, C = SPACE
      jl <= (4 => '1', others => '0');
      check("Sinclair 2 fire = 5", 3, "1101111");
      jl <= (5 => '1', 4 => '1', others => '0');
      check("Sinclair 2 fire + C: SPACE", 7, "1111110");
      tl <= "001";                                  -- Kempston: C = SPACE as before
      jl <= (5 => '1', others => '0');
      check("Kempston C = SPACE", 7, "1111110");
      jl <= (0 => '1', others => '0');
      check("Kempston right: no key", 4, "1111111");

      if fails = 0 then
         report "MSTICK TEST PASSED";
      else
         report "MSTICK TEST FAILED: " & integer'image(fails);
      end if;
      done <= true;
      wait;
   end process;
end architecture;
