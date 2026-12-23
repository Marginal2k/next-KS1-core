--
-- Testbench for machine(testpattern).
--
-- * clocks 28/14/7 MHz with coincident rising edges (as from the Next PLL)
-- * SRAM port B modelled like ks1_top: request on (REQ_T xor seen) at a
--   CLK_28 edge, data registered on the following edge
-- * the 16K page g_screen_page is preloaded from a .scr file
-- * frame 3 is dumped, one line per 7 MHz pixel: "RGB(3 hex) BLANK_n HS_n"
--   (tools/check_sim_frame.py turns it into a PNG and compares it with
--   the expected picture)
-- * then: a key press must turn the border red and toggle the beeper,
--   F1 must give exactly one o_RESET_HARD pulse
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_machine_testpattern is
   generic
   (
      g_scr_file   : string := "sdcard/machines/ks1test/screen.scr";
      g_dump_file  : string := "build/sim/frame.txt";
      g_page       : natural := 10
   );
end entity;

architecture sim of tb_machine_testpattern is

   constant T28 : time := 36 ns;

   signal clk28, clk28_n, clk14, clk7 : std_logic := '0';
   signal done : boolean := false;

   signal reset      : std_logic := '1';
   signal fkeys      : std_logic_vector(10 downto 1) := (others => '0');
   signal kbd_col    : std_logic_vector(4 downto 0) := (others => '1');

   signal rgb        : std_logic_vector(8 downto 0);
   signal vs_n, hs_n, bk_n, hdmi_pix, hdmi_lock : std_logic;
   signal audio_ear  : std_logic;
   signal reset_hard, reset_soft : std_logic;

   signal b_addr     : std_logic_vector(20 downto 0);
   signal b_req_t    : std_logic;
   signal b_seen     : std_logic := '0';
   signal b_active   : std_logic := '0';
   signal b_addr_reg : std_logic_vector(20 downto 0) := (others => '0');
   signal b_dat      : std_logic_vector(7 downto 0) := (others => '0');

   type page_t is array (0 to 16383) of std_logic_vector(7 downto 0);

   impure function load_page return page_t is
      type char_file_t is file of character;
      file f : char_file_t;
      variable st : file_open_status;
      variable c  : character;
      variable p  : page_t := (others => X"5A");
      variable i  : natural := 0;
   begin
      file_open(st, f, g_scr_file, read_mode);
      assert st = open_ok report "cannot open " & g_scr_file severity failure;
      while not endfile(f) and i < 16384 loop
         read(f, c);
         p(i) := std_logic_vector(to_unsigned(character'pos(c), 8));
         i := i + 1;
      end loop;
      file_close(f);
      report "loaded " & integer'image(i) & " bytes into SRAM page " & integer'image(g_page);
      return p;
   end function;

   signal page : page_t := load_page;

begin

   -- clocks: all derived in one process so the rising edges coincide

   process
      variable n : natural := 0;
   begin
      while not done loop
         clk28 <= '1'; clk28_n <= '0';
         if n mod 2 = 0 then clk14 <= '1'; end if;
         if n mod 4 = 0 then clk7 <= '1'; end if;
         wait for T28 / 2;
         clk28 <= '0'; clk28_n <= '1';
         if n mod 2 = 1 then clk14 <= '0'; end if;
         if n mod 4 = 2 then clk7 <= '0'; end if;
         wait for T28 / 2;
         n := n + 1;
      end loop;
      wait;
   end process;

   -- SRAM port B model (see ks1_top "SRAM INTERFACE")

   process (clk28)
      variable a : unsigned(20 downto 0);
   begin
      if rising_edge(clk28) then
         if b_active = '1' then
            a := unsigned(b_addr_reg);
            if to_integer(a(20 downto 14)) = g_page then
               b_dat <= page(to_integer(a(13 downto 0)));
            else
               b_dat <= X"A5";
            end if;
         end if;
         b_active <= b_req_t xor b_seen;
         if (b_req_t xor b_seen) = '1' then
            b_seen <= b_req_t;
            b_addr_reg <= b_addr;
         end if;
      end if;
   end process;

   dut : entity work.machine
   generic map
   (
      g_machine_id  => X"0A",
      g_video_def   => "000",
      g_version     => X"00",
      g_sub_version => X"00",
      g_board_issue => X"0",
      g_video_inc   => "10",
      g_screen_page => g_page
   )
   port map
   (
      i_CLK_28 => clk28, i_CLK_28_n => clk28_n, i_CLK_14 => clk14, i_CLK_7 => clk7,
      i_CLK_CPU => clk7, i_CLK_PSG_EN => '0',
      o_CPU_SPEED => open, o_CPU_CONTEND => open, o_CPU_CLK_LSB => open,
      i_RESET => reset, o_RESET_SOFT => reset_soft, o_RESET_HARD => reset_hard, o_RESET_PERIPHERAL => open,
      o_FLASH_BOOT => open, o_CORE_ID => open,
      i_SPKEY_FUNCTION => fkeys, i_SPKEY_BUTTONS => "00",
      o_KBD_CANCEL => open, o_KBD_ROW => open, i_KBD_COL => kbd_col, i_KBD_EXTENDED_KEYS => (others => '0'),
      o_KEYMAP_ADDR => open, o_KEYMAP_DATA => open, o_KEYMAP_WE => open, o_JOYMAP_WE => open,
      i_JOY_LEFT => (others => '0'), i_JOY_RIGHT => (others => '0'),
      o_JOY_IO_MODE_EN => open, o_JOY_IO_MODE_PIN_7 => open, o_JOY_LEFT_TYPE => open, o_JOY_RIGHT_TYPE => open,
      i_MOUSE_X => (others => '0'), i_MOUSE_Y => (others => '0'), i_MOUSE_BUTTON => (others => '0'), i_MOUSE_WHEEL => (others => '0'),
      o_PS2_MODE => open, o_MOUSE_CONTROL => open,
      i_I2C_SCL_n => '1', i_I2C_SDA_n => '1', o_I2C_SCL_n => open, o_I2C_SDA_n => open,
      o_SPI_SS_FLASH_n => open, o_SPI_SS_SD1_n => open, o_SPI_SS_SD0_n => open, o_SPI_SCK => open, o_SPI_MOSI => open,
      i_SPI_SD_MISO => '1', i_SPI_FLASH_MISO => '1',
      i_UART0_RX => '1', o_UART0_TX => open, i_UART0_CTS_n => '0', o_UART0_RTR_n => open,
      o_RGB => rgb, o_RGB_VS_n => vs_n, o_RGB_HS_n => hs_n, o_RGB_BK_n => bk_n,
      o_VIDEO_50_60 => open, o_VIDEO_SCANLINES => open, o_VIDEO_SCANDOUBLE => open, o_VIDEO_MODE => open,
      o_MACHINE_TIMING => open, o_HDMI_RESET => open, o_HDMI_PIXEL => hdmi_pix, o_HDMI_LOCK => hdmi_lock,
      o_AUDIO_HDMI_AUDIO_EN => open, o_AUDIO_SPEAKER_EN => open, o_AUDIO_SPEAKER_EXCL => open, i_AUDIO_EAR => '0',
      o_AUDIO_PI_FE_EAR => open, o_AUDIO_ISSUE2_FE_MIC => open, o_AUDIO_MIC => open, o_AUDIO_EAR => audio_ear,
      o_AUDIO_L => open, o_AUDIO_R => open,
      o_RAM_A_ADDR_21 => open, o_RAM_A_ADDR => open, o_RAM_A_REQ => open, o_RAM_A_RD_n => open,
      i_RAM_A_DI => (others => '0'), o_RAM_A_DO => open,
      o_RAM_B_ADDR => b_addr, o_RAM_B_REQ_T => b_req_t, i_RAM_B_DI => b_dat,
      o_BUS_ADDR => open, i_BUS_DI => (others => '1'), o_BUS_DO => open, o_BUS_MREQ_n => open, o_BUS_IORQ_n => open,
      o_BUS_RD_n => open, o_BUS_WR_n => open, o_BUS_M1_n => open, i_BUS_WAIT_n => '1', i_BUS_NMI_n => '1',
      i_BUS_INT_n => '1', o_BUS_INT_n => open, i_BUS_BUSREQ_n => '1', o_BUS_BUSAK_n => open, o_BUS_HALT_n => open,
      o_BUS_RFSH_n => open, o_BUS_IEO => open, i_BUS_ROMCS_n => '0', i_BUS_IORQULA_n => '0',
      o_BUS_P3_MTR_n => open, o_BUS_P3_DRD_n => open, o_BUS_P3_DWR_n => open,
      o_BUS_EN => open, o_BUS_CLKEN => open, o_BUS_NMI_DEBOUNCE_DISABLE => open,
      i_ESP_GPIO_20 => (others => '0'), o_ESP_GPIO_0 => open, o_ESP_GPIO_0_EN => open,
      i_GPIO => (others => '0'), o_GPIO => open, o_GPIO_EN => open,
      o_XDNA_LOAD => open, o_XDNA_SHIFT => open, i_XDNA_DO => '0',
      o_XADC_RESET => open, o_XADC_DEN => open, o_XADC_DADDR => open, o_XADC_DWE => open, i_XADC_DRDY => '0',
      o_XADC_DI => open, i_XADC_DO => (others => '0'), i_XADC_BUSY => '0', i_XADC_EOC => '0', i_XADC_EOS => '0',
      o_XADC_CONVST => open, o_XADC_CONTROL => open
   );

   -- stimulus and checks

   process
      file fo : text;
      variable l : line;
      variable pulses, ear_edges, red_px : natural := 0;
      variable ear_d : std_logic := '0';
      variable vs_d  : std_logic := '0';   -- '0': the vsync we just waited for is still low
   begin
      wait for 20 * T28;
      reset <= '0';

      -- skip two frames (fetch pipeline, timing counters settle)
      for i in 1 to 3 loop
         wait until falling_edge(vs_n);
      end loop;

      -- dump one frame
      file_open(fo, g_dump_file, write_mode);
      loop
         wait until rising_edge(clk7);
         hwrite(l, "000" & rgb);
         write(l, ' ');
         write(l, bk_n);
         write(l, ' ');
         write(l, hs_n);
         writeline(fo, l);
         exit when vs_d = '1' and vs_n = '0';   -- next frame's vsync
         vs_d := vs_n;
      end loop;
      file_close(fo);
      report "frame dumped to " & g_dump_file;

      -- key press: border red, beeper toggles
      kbd_col <= "11110";
      for i in 0 to 400000 loop
         wait until rising_edge(clk28);
         if rgb = "101000000" then red_px := red_px + 1; end if;
         if audio_ear /= ear_d then ear_edges := ear_edges + 1; end if;
         ear_d := audio_ear;
      end loop;
      kbd_col <= "11111";
      assert red_px > 1000 report "border did not turn red on key press" severity error;
      assert ear_edges >= 4 report "beeper did not toggle on key press" severity error;
      report "key test: red border samples = " & integer'image(red_px) & ", beeper edges = " & integer'image(ear_edges);

      -- F1 -> exactly one hard reset pulse
      fkeys(1) <= '1';
      for i in 0 to 2000 loop
         wait until rising_edge(clk28);
         if reset_hard = '1' then pulses := pulses + 1; end if;
      end loop;
      fkeys(1) <= '0';
      assert pulses = 1 report "F1 gave " & integer'image(pulses) & " hard reset pulses (expected 1)" severity error;
      report "F1 test: hard reset pulses = " & integer'image(pulses);

      done <= true;
      report "SIMULATION DONE";
      wait;
   end process;

end architecture;
