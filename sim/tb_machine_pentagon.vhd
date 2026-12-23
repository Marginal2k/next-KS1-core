--
-- Testbench for machine(pentagon): boots the real pentagon.rom.
--
-- * clocks 28/14/7 MHz with coincident rising edges (as from the Next PLL),
--   PSG clock enable 1.75 MHz
-- * 2 MB SRAM with ports A (r/w, priority) and B (read, toggle request)
--   modelled cycle by cycle like ks1_top "SRAM INTERFACE"
-- * pentagon.rom (64K) preloaded at 16K page g_rom_page, as the Next
--   firmware does for  resource=pentagon.rom,<page>  in core.cfg
-- * optional DivMMC: g_esx_file (8K esxmmc.bin) preloaded at page
--   g_esx_page, g_sd_image (raw card image) behind the SPI port; "" = none
-- * runs g_frames frames, then dumps
--     - the next frame, one line per 7 MHz pixel "RGB(3 hex) BLANK_n HS_n"
--       (tools/check_sim_frame.py turns it into a PNG)
--     - RAM bank 5 (the screen, 6912 bytes) as a .scr file
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_machine_pentagon is
   generic
   (
      g_rom_file   : string  := "rom/pentagon.rom";
      g_dump_file  : string  := "build/sim-pentagon/frame.txt";
      g_scr_file   : string  := "build/sim-pentagon/screen.scr";
      g_frames     : natural := 60;
      g_rom_page   : natural := 0;
      g_ram_page   : natural := 32;
      g_esx_file   : string  := "";
      g_esx_page   : natural := 4;
      g_uart_trace : boolean := false;
      g_gs_bits    : natural := 5;    -- GS RAM: 5 = 1 MB, 4 = 512K
      g_gs_file    : string  := "";   -- 32K GS ROM at page 5 (g_gsrom_page)
      g_div_page   : natural := 40;
      g_sd_image   : string  := "";
      g_sd_trace   : boolean := false;
      g_fdc_trk    : string  := "";       -- track words (tools/make_fdc_test.py): the Pi loads cylinder 0 side 0
      g_fdc_words  : natural := 1200;     -- words of it sent (the start of the track is enough)
      g_speed      : natural := 0;        -- F8 presses after reset: 1 = 7 MHz, 2 = 14 MHz
      g_trdos      : boolean := false;    -- F7 during reset: TR-DOS mode
      g_mgr_file   : string  := "";       -- 16K manager ROM (mgr.rom) at page 7
      g_m1_frame   : natural := 0;        -- M1 pressed at this frame, B (back) 8 frames later; checks (0 = off)
      g_expbus     : boolean := false;    -- the expansion bus with a test card (tools/sim_expbus.sh)
      g_esp_loop   : boolean := false;    -- the ESP UART Tx wired back to its Rx (tools/sim_esp.sh)
      -- memory access trace: frames g_trace_from .. g_trace_to (0 = off)
      g_trace_file : string  := "build/sim-pentagon/trace.txt";
      g_trace_from : natural := 0;
      g_trace_to   : natural := 0
   );
end entity;

architecture sim of tb_machine_pentagon is

   constant T28 : time := 36 ns;

   signal clk28, clk28_n, clk14, clk7, clk35, psg_en : std_logic := '0';

   signal sd_cs0_n, sd_cs1_n, sd_sck, sd_mosi : std_logic;
   signal sd_sck_q, sd_mosi_q : std_logic := '0';
   signal i2c_scl, i2c_sda : std_logic;   -- open drain bus: machine and the DS1307 model
   signal i2c_scl_o, i2c_sda_o, ds_sda : std_logic := '1';
   signal clk_cpu    : std_logic;
   signal cpu_speed  : std_logic_vector(1 downto 0);
   signal sd_miso    : std_logic := '1';
   signal done : boolean := false;

   signal reset      : std_logic := '1';
   signal fkeys      : std_logic_vector(10 downto 1) := (others => '0');
   signal buttons    : std_logic_vector(1 downto 0) := "00";
   signal space_key  : boolean := false;
   signal kbd_row    : std_logic_vector(7 downto 0);
   signal kbd_col    : std_logic_vector(4 downto 0) := (others => '1');

   signal x_a        : std_logic_vector(15 downto 0);      -- expansion bus and its test card
   signal x_do, x_di, x_di_q : std_logic_vector(7 downto 0) := X"FF";
   signal x_mreq_n, x_iorq_n, x_rd_n, x_wr_n, x_m1_n, x_en : std_logic;
   signal x_wait, x_wait_q : std_logic := '1';
   signal x_romcs, x_romcs_q : std_logic := '0';
   signal x_int, x_int_q, x_nmi, x_nmi_q : std_logic := '1';

   signal rgb        : std_logic_vector(8 downto 0);
   signal vs_n, hs_n, bk_n : std_logic;

   signal a_addr     : std_logic_vector(20 downto 0);
   signal a_req      : std_logic;
   signal a_rd_n     : std_logic;
   signal a_do       : std_logic_vector(7 downto 0);
   signal a_dat      : std_logic_vector(7 downto 0) := (others => '0');

   signal b_addr     : std_logic_vector(20 downto 0);
   signal b_req_t    : std_logic;
   signal b_dat      : std_logic_vector(7 downto 0) := (others => '0');

   type mem_t is array (0 to 2**21 - 1) of natural range 0 to 255;
   shared variable mem : mem_t := (others => 0);

   signal gpio_out         : std_logic_vector(27 downto 0);
   signal gpio_in          : std_logic_vector(27 downto 0);
   signal esp_tx, esp_rx   : std_logic;
   signal pi_cs_n          : std_logic := '1';
   signal pi_sclk          : std_logic := '0';
   signal pi_mosi          : std_logic := '0';
begin

   esp_rx <= esp_tx when g_esp_loop else '1';

   gpio_in <= (14 => gpio_out(15), 7 => pi_cs_n, 10 => pi_mosi, 11 => pi_sclk, others => '1');

   -- the Pi: disk in drive A, the start of cylinder 0 side 0 in the track buffer
   pi_fdc : process
      type words_t is array (0 to 12499) of std_logic_vector(8 downto 0);
      file f : text;
      variable l : line;
      variable v : std_logic_vector(11 downto 0);
      variable w : words_t := (others => (others => '0'));
      procedure sb (tx : std_logic_vector(7 downto 0)) is
      begin
         for i in 7 downto 0 loop
            pi_mosi <= tx(i);
            wait for 125 ns;
            pi_sclk <= '1';
            wait for 125 ns;
            pi_sclk <= '0';
         end loop;
      end procedure;
      procedure cs (b : std_logic) is
      begin
         wait for 200 ns;
         pi_cs_n <= b;
         wait for 200 ns;
      end procedure;
   begin
      if g_fdc_trk = "" then
         wait;
      end if;
      file_open(f, g_fdc_trk, read_mode);
      for i in 0 to g_fdc_words - 1 loop
         readline(f, l);
         hread(l, v);
         w(i) := v(8 downto 0);
      end loop;
      file_close(f);
      wait for 100 us;
      cs('0'); sb(X"07"); sb(X"01"); cs('1');
      cs('0'); sb(X"05"); cs('1');
      cs('0'); sb(X"02"); sb(X"00"); sb(X"00");
      for i in 0 to g_fdc_words - 1 loop
         sb("0000000" & w(i)(8));
         sb(w(i)(7 downto 0));
      end loop;
      cs('1');
      cs('0'); sb(X"04"); sb(X"00"); sb(X"00"); sb(X"18"); sb(X"6A"); cs('1');
      report "Pi: cylinder 0 loaded";
      wait;
   end process;

   -- clocks: all derived in one process so the rising edges coincide

   process
      variable n : natural := 0;
   begin
      while not done loop
         clk28 <= '1'; clk28_n <= '0';
         if n mod 2 = 0 then clk14 <= '1'; end if;
         if n mod 4 = 0 then clk7 <= '1'; end if;
         if n mod 8 = 0 then clk35 <= '1'; end if;
         if n mod 16 = 0 then psg_en <= '1'; else psg_en <= '0'; end if;
         wait for T28 / 2;
         clk28 <= '0'; clk28_n <= '1';
         if n mod 2 = 1 then clk14 <= '0'; end if;
         if n mod 4 = 2 then clk7 <= '0'; end if;
         if n mod 8 = 4 then clk35 <= '0'; end if;
         wait for T28 / 2;
         n := n + 1;
      end loop;
      wait;
   end process;

   -- ROM preload + SRAM model

   process
      type char_file_t is file of character;
      file f : char_file_t;
      variable st : file_open_status;
      variable c  : character;
      variable i  : natural := 0;

      -- registered request (what ks1_top drives onto the SRAM pins)
      variable reg_addr  : natural := 0;
      variable a_active  : boolean := false;
      variable b_active  : boolean := false;
      variable rd_active : boolean := false;
      variable b_seen    : std_logic := '0';
   begin
      file_open(st, f, g_rom_file, read_mode);
      assert st = open_ok report "cannot open " & g_rom_file severity failure;
      while not endfile(f) and i < 65536 loop
         read(f, c);
         mem(g_rom_page * 16384 + i) := character'pos(c);
         i := i + 1;
      end loop;
      file_close(f);
      report "loaded " & integer'image(i) & " bytes of " & g_rom_file & " at page " & integer'image(g_rom_page);

      if g_esx_file /= "" then
         file_open(st, f, g_esx_file, read_mode);
         assert st = open_ok report "cannot open " & g_esx_file severity failure;
         i := 0;
         while not endfile(f) and i < 8192 loop
            read(f, c);
            mem(g_esx_page * 16384 + i) := character'pos(c);
            i := i + 1;
         end loop;
         file_close(f);
         report "loaded " & integer'image(i) & " bytes of " & g_esx_file & " at page " & integer'image(g_esx_page);
      end if;

      if g_gs_file /= "" then
         file_open(st, f, g_gs_file, read_mode);
         assert st = open_ok report "cannot open " & g_gs_file severity failure;
         i := 0;
         while not endfile(f) and i < 32768 loop
            read(f, c);
            mem(5 * 16384 + i) := character'pos(c);
            i := i + 1;
         end loop;
         file_close(f);
         report "loaded " & integer'image(i) & " bytes of " & g_gs_file & " at page 5";
      end if;

      if g_mgr_file /= "" then
         file_open(st, f, g_mgr_file, read_mode);
         assert st = open_ok report "cannot open " & g_mgr_file severity failure;
         i := 0;
         while not endfile(f) and i < 16384 loop
            read(f, c);
            mem(7 * 16384 + i) := character'pos(c);
            i := i + 1;
         end loop;
         file_close(f);
         report "loaded " & integer'image(i) & " bytes of " & g_mgr_file & " at page 7";
      end if;

      loop
         wait until rising_edge(clk28);

         -- data of the cycle registered on the previous edge
         if rd_active then
            if a_active then a_dat <= std_logic_vector(to_unsigned(mem(reg_addr), 8)); end if;
            if b_active then b_dat <= std_logic_vector(to_unsigned(mem(reg_addr), 8)); end if;
         end if;

         -- next cycle: port A has priority, port B only when A is idle
         a_active := false;
         b_active := false;
         rd_active := false;
         if a_req = '1' then
            a_active := true;
            reg_addr := to_integer(unsigned(a_addr));
            if a_rd_n = '0' then
               rd_active := true;
            else
               mem(reg_addr) := to_integer(unsigned(a_do));
            end if;
         elsif (b_req_t xor b_seen) = '1' then
            b_seen := b_req_t;
            b_active := true;
            rd_active := true;
            reg_addr := to_integer(unsigned(b_addr));
         end if;
      end loop;
   end process;

   -- Test card: port #A7 a byte latch, #AF bit 0 = its ROM (each byte = address
   -- low xor #5A) at #0000-#3FFF, bit 1 = INT until acknowledged, bit 2 = NMI,
   -- bit 3 = a Beta 128: its ROM from a fetch of #3Dxx to one in RAM, #1F = #5E then; #B7 read = #C3 after ~3 us of WAIT. The pins
   -- are registered once each way, as in ks1_top; IORQ pulses are measured.

   card : if g_expbus generate
      process (clk28)
         variable latch : std_logic_vector(7 downto 0) := X"00";
         variable rom_on, beta, bdos : std_logic := '0';
         variable a : std_logic_vector(15 downto 0);
         variable d : std_logic_vector(7 downto 0);
         variable mreq_n, iorq_n, rd_n, wr_n, m1_n : std_logic := '1';
         variable w, len, minlen : natural := 0;
      begin
         if rising_edge(clk28) then
            x_int_q <= x_int; x_nmi_q <= x_nmi;
            if iorq_n = '0' and m1_n = '0' then x_int <= '1'; end if;
            x_di_q <= x_di; x_wait_q <= x_wait; x_romcs_q <= x_romcs;
            x_di <= X"FF"; x_wait <= '1';
            if iorq_n = '0' and m1_n = '1' then
               len := len + 1;
               if wr_n = '0' and a(7 downto 0) = X"A7" then latch := d; end if;
               if wr_n = '0' and a(7 downto 0) = X"AF" then rom_on := d(0); x_int <= not d(1); x_nmi <= not d(2); beta := d(3); end if;
               if rd_n = '0' and a(7 downto 0) = X"1F" and bdos = '1' then x_di <= X"5E"; end if;
               if rd_n = '0' and a(7 downto 0) = X"A7" then x_di <= latch; end if;
               if rd_n = '0' and a(7 downto 0) = X"B7" then
                  if w < 84 then w := w + 1; x_wait <= '0'; else x_di <= X"C3"; end if;
               end if;
            else
               if len /= 0 and a(7 downto 0) = X"A7" and (minlen = 0 or len < minlen) then
                  minlen := len;
                  report "EXPBUS: port #A7 cycle " & integer'image(len) & " x 36 ns";
               end if;
               len := 0; w := 0;
            end if;
            x_romcs <= '0';
            if rom_on = '1' and a(15 downto 14) = "00" and mreq_n = '0' then
               x_romcs <= '1';
               if rd_n = '0' then x_di <= a(7 downto 0) xor X"5A"; end if;
            end if;
            if m1_n = '0' and mreq_n = '0' then
               if a(15 downto 8) = X"3D" and beta = '1' then bdos := '1';
               elsif a(15 downto 14) /= "00" then bdos := '0'; end if;
            end if;
            if bdos = '1' and a(15 downto 14) = "00" and mreq_n = '0' then
               x_romcs <= '1';
               if rd_n = '0' then
                  case a(1 downto 0) is            -- #3D00: IN A,(#1F) : RET
                     when "00" => x_di <= X"DB";
                     when "01" => x_di <= X"1F";
                     when others => x_di <= X"C9";
                  end case;
               end if;
            end if;
            a := x_a; d := x_do; mreq_n := x_mreq_n; iorq_n := x_iorq_n; rd_n := x_rd_n; wr_n := x_wr_n; m1_n := x_m1_n;
         end if;
      end process;
   end generate;

   dut : entity work.machine
   generic map
   (
      g_machine_id  => X"0A",
      g_video_def   => "000",
      g_version     => X"00",
      g_sub_version => X"00",
      g_board_issue => X"0",
      g_video_inc   => "10",
      g_rom_page    => g_rom_page,
      g_ram_page    => g_ram_page,
      g_esx_page    => g_esx_page,
      g_div_page    => g_div_page,
      g_gsram_bits  => g_gs_bits,
      g_expbus      => g_expbus,
      g_boot_call   => g_mgr_file /= ""      -- the power-up manager call needs mgr.rom
   )
   port map
   (
      i_CLK_28 => clk28, i_CLK_28_n => clk28_n, i_CLK_14 => clk14, i_CLK_7 => clk7,
      i_CLK_CPU => clk_cpu, i_CLK_PSG_EN => psg_en,
      o_CPU_SPEED => cpu_speed, o_CPU_CONTEND => open, o_CPU_CLK_LSB => open,
      i_RESET => reset, o_RESET_SOFT => open, o_RESET_HARD => open, o_RESET_PERIPHERAL => open,
      o_FLASH_BOOT => open, o_CORE_ID => open,
      i_SPKEY_FUNCTION => fkeys, i_SPKEY_BUTTONS => buttons,
      o_KBD_CANCEL => open, o_KBD_ROW => kbd_row, i_KBD_COL => kbd_col, i_KBD_EXTENDED_KEYS => (others => '0'),
      o_KEYMAP_ADDR => open, o_KEYMAP_DATA => open, o_KEYMAP_WE => open, o_JOYMAP_WE => open,
      i_JOY_LEFT => (others => '0'), i_JOY_RIGHT => (others => '0'),
      o_JOY_IO_MODE_EN => open, o_JOY_IO_MODE_PIN_7 => open, o_JOY_LEFT_TYPE => open, o_JOY_RIGHT_TYPE => open,
      i_MOUSE_X => X"12", i_MOUSE_Y => X"34", i_MOUSE_BUTTON => "010", i_MOUSE_WHEEL => "0101",
      o_PS2_MODE => open, o_MOUSE_CONTROL => open,
      i_I2C_SCL_n => i2c_scl, i_I2C_SDA_n => i2c_sda, o_I2C_SCL_n => i2c_scl_o, o_I2C_SDA_n => i2c_sda_o,
      o_SPI_SS_FLASH_n => open, o_SPI_SS_SD1_n => sd_cs1_n, o_SPI_SS_SD0_n => sd_cs0_n, o_SPI_SCK => sd_sck, o_SPI_MOSI => sd_mosi,
      i_SPI_SD_MISO => sd_miso, i_SPI_FLASH_MISO => '1',
      i_UART0_RX => esp_rx, o_UART0_TX => esp_tx, i_UART0_CTS_n => '0', o_UART0_RTR_n => open,
      o_RGB => rgb, o_RGB_VS_n => vs_n, o_RGB_HS_n => hs_n, o_RGB_BK_n => bk_n,
      o_VIDEO_50_60 => open, o_VIDEO_SCANLINES => open, o_VIDEO_SCANDOUBLE => open, o_VIDEO_MODE => open,
      o_MACHINE_TIMING => open, o_HDMI_RESET => open, o_HDMI_PIXEL => open, o_HDMI_LOCK => open,
      o_AUDIO_HDMI_AUDIO_EN => open, o_AUDIO_SPEAKER_EN => open, o_AUDIO_SPEAKER_EXCL => open, i_AUDIO_EAR => '0',
      o_AUDIO_PI_FE_EAR => open, o_AUDIO_ISSUE2_FE_MIC => open, o_AUDIO_MIC => open, o_AUDIO_EAR => open,
      o_AUDIO_L => open, o_AUDIO_R => open,
      o_RAM_A_ADDR_21 => open, o_RAM_A_ADDR => a_addr, o_RAM_A_REQ => a_req, o_RAM_A_RD_n => a_rd_n,
      i_RAM_A_DI => a_dat, o_RAM_A_DO => a_do,
      o_RAM_B_ADDR => b_addr, o_RAM_B_REQ_T => b_req_t, i_RAM_B_DI => b_dat,
      o_BUS_ADDR => x_a, i_BUS_DI => x_di_q, o_BUS_DO => x_do, o_BUS_MREQ_n => x_mreq_n, o_BUS_IORQ_n => x_iorq_n,
      o_BUS_RD_n => x_rd_n, o_BUS_WR_n => x_wr_n, o_BUS_M1_n => x_m1_n, i_BUS_WAIT_n => x_wait_q, i_BUS_NMI_n => x_nmi_q,
      i_BUS_INT_n => x_int_q, o_BUS_INT_n => open, i_BUS_BUSREQ_n => '1', o_BUS_BUSAK_n => open, o_BUS_HALT_n => open,
      o_BUS_RFSH_n => open, o_BUS_IEO => open, i_BUS_ROMCS_n => x_romcs_q, i_BUS_IORQULA_n => '0',
      o_BUS_P3_MTR_n => open, o_BUS_P3_DRD_n => open, o_BUS_P3_DWR_n => open,
      o_BUS_EN => x_en, o_BUS_CLKEN => open, o_BUS_NMI_DEBOUNCE_DISABLE => open,
      i_ESP_GPIO_20 => (others => '0'), o_ESP_GPIO_0 => open, o_ESP_GPIO_0_EN => open,
      i_GPIO => gpio_in, o_GPIO => gpio_out, o_GPIO_EN => open,   -- Pi UART looped back (15 -> 14)
      o_XDNA_LOAD => open, o_XDNA_SHIFT => open, i_XDNA_DO => '0',
      o_XADC_RESET => open, o_XADC_DEN => open, o_XADC_DADDR => open, o_XADC_DWE => open, i_XADC_DRDY => '0',
      o_XADC_DI => open, i_XADC_DO => (others => '0'), i_XADC_BUSY => '0', i_XADC_EOC => '0', i_XADC_EOS => '0',
      o_XADC_CONVST => open, o_XADC_CONTROL => open
   );

   -- SD card 0

   -- ks1_top registers SCK and MOSI on CLK_CPU before the pins; spi_master
   -- relies on that delay (it samples MISO one CLK_CPU after raising SCK)

   -- CLK_CPU follows o_CPU_SPEED as the BUFGMUX chain in ks1_top does

   clk_cpu <= clk28 when cpu_speed = "11" else clk14 when cpu_speed = "10" else clk7 when cpu_speed = "01" else clk35;

   process (cpu_speed)
   begin
      report "o_CPU_SPEED = " & to_string(cpu_speed);
   end process;

   process
      alias gs_l is <<signal .tb_machine_pentagon.dut.gs_l : unsigned(9 downto 0)>>;
      alias gs_r is <<signal .tb_machine_pentagon.dut.gs_r : unsigned(9 downto 0)>>;
   begin
      wait on gs_l, gs_r;
      report "GS L = " & integer'image(to_integer(gs_l)) & " R = " & integer'image(to_integer(gs_r));
   end process;

   process (clk28)                                    -- Pi UART accesses (debug)
      alias u_rd  is <<signal .tb_machine_pentagon.dut.uart_rd : std_logic>>;
      alias u_wr  is <<signal .tb_machine_pentagon.dut.uart_wr : std_logic>>;
      alias u_reg is <<signal .tb_machine_pentagon.dut.uart_reg : std_logic_vector(1 downto 0)>>;
      alias u_do  is <<signal .tb_machine_pentagon.dut.uart_do : std_logic_vector(7 downto 0)>>;
      alias c_do  is <<signal .tb_machine_pentagon.dut.cpu_do : std_logic_vector(7 downto 0)>>;
   begin
      if rising_edge(clk28) and g_uart_trace then
         if u_wr = '1' then report "UART wr reg " & to_string(u_reg) & " = " & to_hstring(c_do); end if;
         if u_rd = '1' then report "UART rd reg " & to_string(u_reg) & " do " & to_hstring(u_do); end if;
      end if;
   end process;

   process
      alias saa_l is <<signal .tb_machine_pentagon.dut.saa_l : std_logic_vector(7 downto 0)>>;
   begin
      wait on saa_l;
      report "SAA1099 left = " & to_hstring(saa_l);
   end process;

   -- I2C: DS1307 model

   i2c_scl <= i2c_scl_o;
   i2c_sda <= i2c_sda_o and ds_sda;

   rtc_mod : entity work.ds1307_i2c
   port map ( scl => i2c_scl, sda => i2c_sda, sda_o => ds_sda );

   process (clk_cpu)
   begin
      if rising_edge(clk_cpu) then
         sd_sck_q <= sd_sck;
         sd_mosi_q <= sd_mosi;
      end if;
   end process;

   sd_gen : if g_sd_image /= "" generate
      sd_mod : entity work.sd_card_spi
      generic map ( g_image => g_sd_image, g_trace => g_sd_trace )
      port map ( cs_n => sd_cs0_n, sck => sd_sck_q, mosi => sd_mosi_q, miso => sd_miso );
   end generate;

   -- memory access trace: one line per port A request
   --   <frame> <M|R|W> <cpu address> <sram address> <data> E3=<#E3>
   -- M = opcode fetch (M1). Read data is taken from the model memory.

   trace_gen : if g_trace_from /= 0 generate
      alias cpu_m1_n is << signal .tb_machine_pentagon.dut.cpu_m1_n : std_logic >>;
      alias cpu_a    is << signal .tb_machine_pentagon.dut.cpu_a : std_logic_vector(15 downto 0) >>;
      alias port_e3  is << signal .tb_machine_pentagon.dut.port_e3 : std_logic_vector(7 downto 0) >>;
   begin
      process
         file ft : text;
         variable l : line;
         variable frame : natural := 0;
         variable vs_prev : std_logic := '1';
         variable opened : boolean := false;
         variable k : character;
         variable d : std_logic_vector(7 downto 0);
      begin
         wait until rising_edge(clk28);
         if vs_n = '0' and vs_prev = '1' then
            frame := frame + 1;
         end if;
         vs_prev := vs_n;
         if frame >= g_trace_from and frame <= g_trace_to and a_req = '1' then
            if not opened then
               file_open(ft, g_trace_file, write_mode);
               opened := true;
            end if;
            if a_rd_n = '1' then
               k := 'W'; d := a_do;
            else
               if cpu_m1_n = '0' then k := 'M'; else k := 'R'; end if;
               d := std_logic_vector(to_unsigned(mem(to_integer(unsigned(a_addr))), 8));
            end if;
            write(l, frame); write(l, ' '); write(l, k); write(l, ' ');
            hwrite(l, cpu_a); write(l, ' '); hwrite(l, "000" & a_addr); write(l, ' ');
            hwrite(l, d); write(l, string'(" E3=")); hwrite(l, port_e3);
            writeline(ft, l);
         end if;
         if frame > g_trace_to and opened then
            file_close(ft);
            opened := false;
            wait;
         end if;
      end process;
   end generate;

   -- per-frame activity on port A (is the cpu running, where is it)

   process
      variable rd, wr : natural := 0;
      variable last_rd : std_logic_vector(20 downto 0) := (others => '0');
      variable frame : natural := 0;
      variable vs_prev : std_logic := '1';
   begin
      wait until rising_edge(clk28);
      if a_req = '1' then
         if a_rd_n = '0' then rd := rd + 1; last_rd := a_addr; else wr := wr + 1; end if;
      end if;
      if vs_n = '0' and vs_prev = '1' then
         frame := frame + 1;
         report "frame " & integer'image(frame) & ": port A reads " & integer'image(rd) & ", writes " & integer'image(wr)
                & ", last read page " & integer'image(to_integer(unsigned(last_rd(20 downto 14))))
                & " offset " & integer'image(to_integer(unsigned(last_rd(13 downto 0))));
         rd := 0;
         wr := 0;
      end if;
      vs_prev := vs_n;
   end process;

   kbd_col <= "01111" when space_key and kbd_row(7) = '0' else "11111";   -- B (row #7F bit 4): back

   -- manager: M1 at frame g_m1_frame, its screen (title attribute #70) 4 frames
   -- later, B (back), then the program's screen back and its FRAMES counter running

   m1_test : if g_m1_frame /= 0 generate
      process
         type scr_t is array (0 to 6911) of natural;
         variable before : scr_t;
         variable base : natural := (g_ram_page + 5) * 16384;
         variable diff : natural;
         variable fr0, fr1 : natural;
      begin
         for i in 1 to g_m1_frame loop
            wait until falling_edge(vs_n);
         end loop;
         for i in 0 to 6911 loop
            before(i) := mem(base + i);
         end loop;
         buttons(0) <= '1';
         wait for 20 us;
         buttons(0) <= '0';
         for i in 1 to 8 loop                 -- saving the screen + cls take ~4 frames at 3.5 MHz
            wait until falling_edge(vs_n);
         end loop;
         assert mem(base + 6144) = 16#47# and mem(base + 6144 + 32) = 16#38#
            report "M1: no manager screen, attr " & integer'image(mem(base + 6144)) severity error;
         report "M1: manager screen shown";
         space_key <= true;
         for i in 1 to 2 loop
            wait until falling_edge(vs_n);
         end loop;
         space_key <= false;
         for i in 1 to 4 loop
            wait until falling_edge(vs_n);
         end loop;
         diff := 0;
         for i in 0 to 6911 loop
            if mem(base + i) /= before(i) then diff := diff + 1; end if;
         end loop;
         fr0 := mem(base + 16#1C78#);
         for i in 1 to 3 loop
            wait until falling_edge(vs_n);
         end loop;
         fr1 := mem(base + 16#1C78#);
         report "M1: back, screen bytes changed " & integer'image(diff) & ", FRAMES " &
                integer'image(fr0) & " -> " & integer'image(fr1);
         assert diff = 0 report "M1 TEST FAILED" severity error;
         if diff = 0 then report "M1 TEST PASSED (FRAMES moving if the program had interrupts on)"; end if;
         wait;
      end process;
   end generate;

   -- stimulus and dumps

   process
      type char_file_t is file of character;
      file fo : text;
      file fs : char_file_t;
      variable l : line;
      variable vs_d : std_logic := '0';
      variable base : natural;
   begin
      if g_trdos then                 -- F7 during the reset = TR-DOS mode from the start
         wait for 5 * T28;
         fkeys(7) <= '1';
         wait for 5 * T28;
         fkeys(7) <= '0';
         wait for 10 * T28;
      else
         wait for 20 * T28;
      end if;
      reset <= '0';

      for k in 1 to g_speed loop
         wait for 100 * T28;
         fkeys(8) <= '1';
         wait for 100 * T28;
         fkeys(8) <= '0';
      end loop;

      for i in 1 to g_frames loop
         wait until falling_edge(vs_n);
         if i mod 10 = 0 then
            report "frame " & integer'image(i);
         end if;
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
         exit when vs_d = '1' and vs_n = '0';
         vs_d := vs_n;
      end loop;
      file_close(fo);
      report "frame dumped to " & g_dump_file;

      -- dump RAM bank 5 (screen)
      base := (g_ram_page + 5) * 16384;
      file_open(fs, g_scr_file, write_mode);
      for i in 0 to 6911 loop
         write(fs, character'val(mem(base + i)));
      end loop;
      file_close(fs);
      report "bank 5 screen dumped to " & g_scr_file;

      done <= true;
      report "SIMULATION DONE";
      wait;
   end process;

end architecture;
