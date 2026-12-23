--
-- next-KS1-core : Pentagon 512 "machine" for the KS1 board shell (stage 1)
--
-- Contents:
--   * Z80: T80pa (MiSTer ZX-Spectrum, rtl/machine/t80), clock enables at
--     3.5 MHz on CLK_28, no contention (Pentagon)
--   * ULA: Pentagon timing from the Next zxula_timing (71680 T/frame,
--     INT 17988 T before the first paper pixel, 32 T long), screen fetched
--     from SRAM port B, border, port #FE (keyboard, EAR in, beeper, MIC)
--   * memory: #7FFD paging, ROM and RAM in SRAM
--       ROM  : 64K "pentagon.rom" (Service, TR-DOS, 128, 48) loaded by the
--              Next firmware with  resource=pentagon.rom,<g_rom_page>
--       RAM  : 512K at 16K pages g_ram_page .. g_ram_page+31 (Pentagon 512:
--              #7FFD bits 7:6 = bank bits 4:3; #EFF7 bit 2 = 1 limits to 128K)
--   * AY: Next turbosound (two AY with the standard #FFFD #FF/#FE select)
--   * Kempston joystick (#1F, all 8 bits as the Next MD mode), left connector
--   * DivMMC (Next divmmc.vhd + spi_master): #E3 paging, #E7 card select,
--     #EB SPI data, automap with the Next default entry points
--       ROM  : 8K esxmmc.bin, resource=esxmmc.bin,<g_esx_page>
--       RAM  : 128K at 16K pages g_div_page .. g_div_page+7
--     NMI (esxDOS browser): the Drive button (or its PS/2 key in ks1_top)
--   * Z-Controller: #77 card select, #57 SPI data, same card and SPI master
--   * Kempston mouse (#FBDF X, #FFDF Y, #FADF wheel + buttons, as in Next)
--   * I2C bit-bang as in Next (#103B SCL, #113B SDA) for the Next RTC
--   * Gluk CMOS clock (#EFF7 bit 7, #DFF7 address, #BFF7 data) on the same
--     DS1307 (gluk_rtc.vhd)
--   * ULA+ (#BF3B register, #FF3B data): 64 colour palette
--   * Covox #FB, Soundrive 1.05 (#0F/#1F/#4F/#5F), Profi Covox (#3F/#5F)
--   * #EFF7 bit 4 = 1 forces 3.5 MHz (Pentagon 1024 / ZX-Evo turbo off)
--   * CPU 3.5 / 7 / 14 MHz: F8 (or M1 + 8 on the KS1 keyboard) cycles
--   * F1 = back to the Next core, F4 = reset, F7 (M1 + 7) = esxDOS / TR-DOS mode
--   * F6 (M1 + 6) = 512K / 128K only (as #EFF7 bit 2), power-up 512K
--   * M1 alone (or F9): NMI into the image manager (like Multiface): mgr.rom
--     (resource=mgr.rom,<g_mgr_page>) at #0000 and its 16K RAM (page g_mgr_ram)
--     at #8000 from the opcode fetch of #0066 until its RETN; the screen shows
--     bank 5 and no ULA+ meanwhile, the sound is muted, the cpu runs at 7 MHz;
--     ports #00EF..#05EF
--     (see below) then. The manager reads the SD card itself through the
--     Z-Controller ports (and SRAM pages 19 20 22 23 at #C000 for its list)
--
--   * SAA1099: #1FF address, #FF data (saa1099.vhd, from MiSTer)
--   * UART to the Raspberry Pi (pi_uart.vhd): Next ports #133B/#143B/#153B/#163B,
--     GPIO 14 Rx, 15 Tx, 115200 by default
--   * General Sound 1 MB (gs.vhd, after ZXM-GeneralSound CPLD v1.02): #B3/#BB,
--     #33 bit 4 = 1 disables; GS ROM at SRAM pages 5..6, GS RAM at 64..127
--   * TR-DOS (Beta 128): DOS mode on an opcode fetch from #3Dxx with the 48K ROM
--     paged, off on a fetch from #4000 and up; pentagon.rom page 1 at #0000.
--     WD1793 (fdc_wd.vhd) on raw tracks, #1F/#3F/#5F/#7F/#FF in DOS mode only;
--     the Raspberry Pi fills its track buffer from disk images over SPI0 CE1
--     (pi_spi.vhd). Only in TR-DOS mode (F7 switches and resets; power-up is
--     esxDOS mode): esxDOS and TR-DOS share entry points, so in TR-DOS mode the
--     DivMMC never automaps (SD card ports and #E3 still work).
-- Not yet: Pentagon 1024.
--
-- The entity MUST keep exactly the port list of entity zxnext
-- (tools/check_machine_ports.py). License: GPLv3.
--

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity machine is
   generic
   (
      g_machine_id         : unsigned(7 downto 0);
      g_video_def          : unsigned(2 downto 0);
      g_version            : unsigned(7 downto 0);
      g_sub_version        : unsigned(7 downto 0);
      g_board_issue        : unsigned(3 downto 0);
      g_video_inc          : unsigned(1 downto 0);

      -- machine specific (not mapped by ks1_top, defaults apply)
      g_rom_page           : natural range 0 to 124 := 0;    -- 16K SRAM page of pentagon.rom page 0
      g_ram_page           : natural range 0 to 120 := 32;   -- 16K SRAM page of RAM bank 0 (above the 512K resource area)
      g_esx_page           : natural range 0 to 127 := 4;    -- 16K SRAM page of esxmmc.bin (first 8K used)
      g_div_page           : natural range 0 to 120 := 8;    -- 16K SRAM page of DivMMC RAM bank 0
      g_gsrom_page         : natural range 0 to 126 := 5;    -- 16K SRAM page of the 32K GS ROM (gs105a / gs108)
      g_gsram_page         : natural range 0 to 64  := 64;   -- 16K SRAM page of GS RAM (1 MB: 64..127)
      g_gsram_bits         : natural range 4 to 5   := 5;     -- GS RAM: 5 = 1 MB, 4 = 512K
      g_mgr_page           : natural range 0 to 127 := 7;    -- 16K SRAM page of the manager ROM (mgr.rom)
      g_mgr_ram            : natural range 0 to 127 := 17;   -- 16K SRAM page of the manager RAM
      g_boot_call          : boolean := true;                -- call the manager once after power-up (ks1.cfg)
      g_ay_uart            : boolean := false;               -- the ESP UART on AY port A too
      g_expbus             : boolean := true                 -- the expansion bus (#0F DEVOPTS2 bit 7 = on)
   );
   port
   (
      i_CLK_28             : in std_logic;
      i_CLK_28_n           : in std_logic;
      i_CLK_14             : in std_logic;
      i_CLK_7              : in std_logic;
      i_CLK_CPU            : in std_logic;
      i_CLK_PSG_EN         : in std_logic;
      o_CPU_SPEED          : out std_logic_vector(1 downto 0);
      o_CPU_CONTEND        : out std_logic;
      o_CPU_CLK_LSB        : out std_logic;
      -- RESET
      i_RESET              : in std_logic;
      o_RESET_SOFT         : out std_logic;
      o_RESET_HARD         : out std_logic;
      o_RESET_PERIPHERAL   : out std_logic;
      -- FLASH BOOT
      o_FLASH_BOOT         : out std_logic;
      o_CORE_ID            : out std_logic_vector(4 downto 0);
      -- SPECIAL KEYS
      i_SPKEY_FUNCTION     : in std_logic_vector(10 downto 1);
      i_SPKEY_BUTTONS      : in std_logic_vector(1 downto 0);
      -- MEMBRANE KEYBOARD
      o_KBD_CANCEL         : out std_logic;
      o_KBD_ROW            : out std_logic_vector(7 downto 0);
      i_KBD_COL            : in std_logic_vector(4 downto 0);
      i_KBD_EXTENDED_KEYS  : in std_logic_vector(15 downto 0);
      -- PS/2 KEYBOARD SETUP
      o_KEYMAP_ADDR        : out std_logic_vector(8 downto 0);
      o_KEYMAP_DATA        : out std_logic_vector(7 downto 0);
      o_KEYMAP_WE          : out std_logic;
      o_JOYMAP_WE          : out std_logic;
      -- JOYSTICK
      i_JOY_LEFT           : in std_logic_vector(11 downto 0);
      i_JOY_RIGHT          : in std_logic_vector(11 downto 0);
      o_JOY_IO_MODE_EN     : out std_logic;
      o_JOY_IO_MODE_PIN_7  : out std_logic;
      o_JOY_LEFT_TYPE      : out std_logic_vector(2 downto 0);
      o_JOY_RIGHT_TYPE     : out std_logic_vector(2 downto 0);
      -- MOUSE
      i_MOUSE_X            : in std_logic_vector(7 downto 0);
      i_MOUSE_Y            : in std_logic_vector(7 downto 0);
      i_MOUSE_BUTTON       : in std_logic_vector(2 downto 0);
      i_MOUSE_WHEEL        : in std_logic_vector(3 downto 0);
      o_PS2_MODE           : out std_logic;
      o_MOUSE_CONTROL      : out std_logic_vector(2 downto 0);
      -- I2C
      i_I2C_SCL_n          : in std_logic;
      i_I2C_SDA_n          : in std_logic;
      o_I2C_SCL_n          : out std_logic;
      o_I2C_SDA_n          : out std_logic;
      -- SPI
      o_SPI_SS_FLASH_n     : out std_logic;
      o_SPI_SS_SD1_n       : out std_logic;
      o_SPI_SS_SD0_n       : out std_logic;
      o_SPI_SCK            : out std_logic;
      o_SPI_MOSI           : out std_logic;
      i_SPI_SD_MISO        : in std_logic;
      i_SPI_FLASH_MISO     : in std_logic;
      -- UART
      i_UART0_RX           : in std_logic;
      o_UART0_TX           : out std_logic;
      i_UART0_CTS_n        : in std_logic;
      o_UART0_RTR_n        : out std_logic;
      -- VIDEO (synchronized to i_CLK_14)
      o_RGB                : out std_logic_vector(8 downto 0);
      o_RGB_VS_n           : out std_logic;
      o_RGB_HS_n           : out std_logic;
      o_RGB_BK_n           : out std_logic;
      o_VIDEO_50_60        : out std_logic;
      o_VIDEO_SCANLINES    : out std_logic_vector(1 downto 0);
      o_VIDEO_SCANDOUBLE   : out std_logic;
      o_VIDEO_MODE         : out std_logic_vector(2 downto 0);
      o_MACHINE_TIMING     : out std_logic_vector(2 downto 0);
      o_HDMI_RESET         : out std_logic;
      o_HDMI_PIXEL         : out std_logic;
      o_HDMI_LOCK          : out std_logic;
      -- AUDIO
      o_AUDIO_HDMI_AUDIO_EN : out std_logic;
      o_AUDIO_SPEAKER_EN   : out std_logic;
      o_AUDIO_SPEAKER_EXCL : out std_logic;
      i_AUDIO_EAR          : in std_logic;
      o_AUDIO_PI_FE_EAR     : out std_logic;
      o_AUDIO_ISSUE2_FE_MIC : out std_logic;
      o_AUDIO_MIC          : out std_logic;
      o_AUDIO_EAR          : out std_logic;
      o_AUDIO_L            : out std_logic_vector(12 downto 0);
      o_AUDIO_R            : out std_logic_vector(12 downto 0);
      -- EXTERNAL SRAM (synchronized to i_CLK_28)
      o_RAM_A_ADDR_21      : out std_logic;
      o_RAM_A_ADDR         : out std_logic_vector(20 downto 0);
      o_RAM_A_REQ          : out std_logic;
      o_RAM_A_RD_n         : out std_logic;
      i_RAM_A_DI           : in std_logic_vector(7 downto 0);
      o_RAM_A_DO           : out std_logic_vector(7 downto 0);
      o_RAM_B_ADDR         : out std_logic_vector(20 downto 0);
      o_RAM_B_REQ_T        : out std_logic;
      i_RAM_B_DI           : in std_logic_vector(7 downto 0);
      -- EXPANSION BUS
      o_BUS_ADDR           : out std_logic_vector(15 downto 0);
      i_BUS_DI             : in std_logic_vector(7 downto 0);
      o_BUS_DO             : out std_logic_vector(7 downto 0);
      o_BUS_MREQ_n         : out std_logic;
      o_BUS_IORQ_n         : out std_logic;
      o_BUS_RD_n           : out std_logic;
      o_BUS_WR_n           : out std_logic;
      o_BUS_M1_n           : out std_logic;
      i_BUS_WAIT_n         : in std_logic;
      i_BUS_NMI_n          : in std_logic;
      i_BUS_INT_n          : in std_logic;
      o_BUS_INT_n          : out std_logic;
      i_BUS_BUSREQ_n       : in std_logic;
      o_BUS_BUSAK_n        : out std_logic;
      o_BUS_HALT_n         : out std_logic;
      o_BUS_RFSH_n         : out std_logic;
      o_BUS_IEO            : out std_logic;
      i_BUS_ROMCS_n        : in std_logic;
      i_BUS_IORQULA_n      : in std_logic;
      o_BUS_P3_MTR_n       : out std_logic;
      o_BUS_P3_DRD_n       : out std_logic;
      o_BUS_P3_DWR_n       : out std_logic;
      o_BUS_EN             : out std_logic;
      o_BUS_CLKEN          : out std_logic;
      o_BUS_NMI_DEBOUNCE_DISABLE  : out std_logic;
      -- ESP GPIO
      i_ESP_GPIO_20        : in std_logic_vector(2 downto 0);
      o_ESP_GPIO_0         : out std_logic;
      o_ESP_GPIO_0_EN      : out std_logic;
      -- PI GPIO
      i_GPIO               : in std_logic_vector(27 downto 0);
      o_GPIO               : out std_logic_vector(27 downto 0);
      o_GPIO_EN            : out std_logic_vector(27 downto 0);
      -- XILINX PERIPHERALS
      o_XDNA_LOAD          : out std_logic;
      o_XDNA_SHIFT         : out std_logic;
      i_XDNA_DO            : in std_logic;
      o_XADC_RESET         : out std_logic;
      o_XADC_DEN           : out std_logic;
      o_XADC_DADDR         : out std_logic_vector(6 downto 0);
      o_XADC_DWE           : out std_logic;
      i_XADC_DRDY          : in std_logic;
      o_XADC_DI            : out std_logic_vector(15 downto 0);
      i_XADC_DO            : in std_logic_vector(15 downto 0);
      i_XADC_BUSY          : in std_logic;
      i_XADC_EOC           : in std_logic;
      i_XADC_EOS           : in std_logic;
      o_XADC_CONVST        : out std_logic;
      o_XADC_CONTROL       : out std_logic
   );
end entity;

architecture pentagon of machine is

   -- ZX colour index (G R B) + bright -> RGB333 (R2:0 G2:0 B2:0)

   function zx_rgb (idx : std_logic_vector(2 downto 0); bright : std_logic) return std_logic_vector is
      variable lvl : std_logic_vector(2 downto 0);
      variable r, g, b : std_logic_vector(2 downto 0);
   begin
      if bright = '1' then lvl := "111"; else lvl := "101"; end if;
      if idx(1) = '1' then r := lvl; else r := "000"; end if;
      if idx(2) = '1' then g := lvl; else g := "000"; end if;
      if idx(0) = '1' then b := lvl; else b := "000"; end if;
      return r & g & b;
   end function;

   -- ULA+ colour GRB 3:3:2 -> RGB333 (blue lsb = B1 or B0)

   function ulap_rgb (c : std_logic_vector(7 downto 0)) return std_logic_vector is
   begin
      return c(4 downto 2) & c(7 downto 5) & c(1 downto 0) & (c(1) or c(0));
   end function;

   function page7 (n : natural) return unsigned is
   begin
      return to_unsigned(n, 7);
   end function;

   constant c_rom_page     : unsigned(6 downto 0) := page7(g_rom_page);
   constant c_ram_page     : unsigned(6 downto 0) := page7(g_ram_page);
   constant c_esx_page     : unsigned(6 downto 0) := page7(g_esx_page);
   constant c_div_page     : unsigned(6 downto 0) := page7(g_div_page);
   constant c_mgr_page     : unsigned(6 downto 0) := page7(g_mgr_page);
   constant c_mgr_ram      : unsigned(6 downto 0) := page7(g_mgr_ram);

   constant c_int_len      : natural := 32 * 8;   -- INT length: 32 T-states at 3.5 MHz in CLK_28 cycles

   signal reset            : std_logic;

   -- video timing

   signal blank_n          : std_logic;
   signal hsync_n          : std_logic;
   signal vsync_n          : std_logic;
   signal frame_sync       : std_logic;
   signal hdmi_pixel_en    : std_logic;
   signal hdmi_frame_lock  : std_logic;
   signal hc_ula           : unsigned(8 downto 0);
   signal vc_ula           : unsigned(8 downto 0);
   signal phc              : unsigned(8 downto 0);
   signal int_ula          : std_logic;

   -- pixel stage (CLK_7)

   signal nx               : unsigned(8 downto 0);
   signal shift_r          : std_logic_vector(7 downto 0) := (others => '0');
   signal attr_r           : std_logic_vector(7 downto 0) := (others => '0');
   signal flash_cnt        : unsigned(4 downto 0) := (others => '0');

   signal rgb_7            : std_logic_vector(8 downto 0) := (others => '0');
   signal blank_n_7        : std_logic := '0';
   signal hsync_n_7        : std_logic := '1';
   signal vsync_n_7        : std_logic := '1';
   signal hdmi_en_7        : std_logic := '0';

   signal fetch_req_t7     : std_logic := '0';
   signal fetch_col        : unsigned(4 downto 0) := (others => '0');
   signal fetch_y          : unsigned(7 downto 0) := (others => '0');

   -- screen fetch (CLK_28)

   type fetch_state_t is (F_IDLE, F_BMP_WAIT, F_ATTR_WAIT);
   signal fstate           : fetch_state_t := F_IDLE;
   signal fetch_req_d      : std_logic := '0';
   signal fetch_req_dd     : std_logic := '0';
   signal fetch_ack_t      : std_logic := '0';
   signal wait_cnt         : unsigned(2 downto 0) := (others => '0');
   signal ram_b_addr       : std_logic_vector(20 downto 0) := (others => '0');
   signal ram_b_req_t      : std_logic := '0';
   signal bmp_next         : std_logic_vector(7 downto 0) := (others => '0');
   signal attr_next        : std_logic_vector(7 downto 0) := (others => '0');
   signal scr_page         : unsigned(6 downto 0);

   -- cpu (CLK_28 with clock enables)

   signal cpu_ph           : unsigned(2 downto 0) := (others => '0');
   signal cpu_speed        : std_logic_vector(1 downto 0) := "00";   -- 00 3.5, 01 7, 10 14 MHz
   signal cpu_speed_req    : std_logic_vector(1 downto 0) := "00";
   signal cpu_wait_n       : std_logic;
   signal m1_waited        : std_logic := '0';
   signal cpu_cen_p        : std_logic := '0';
   signal cpu_cen_n        : std_logic := '0';

   signal cpu_a            : std_logic_vector(15 downto 0);
   signal cpu_do           : std_logic_vector(7 downto 0);
   signal cpu_di           : std_logic_vector(7 downto 0);
   signal cpu_m1_n         : std_logic;
   signal cpu_mreq_n       : std_logic;
   signal cpu_iorq_n       : std_logic;
   signal cpu_rd_n         : std_logic;
   signal cpu_wr_n         : std_logic;
   signal cpu_rfsh_n       : std_logic;
   signal cpu_int_n        : std_logic := '1';
   signal cpu_nmi_n        : std_logic := '1';

   signal int_ula_d        : std_logic := '0';
   signal int_cnt          : natural range 0 to c_int_len := 0;

   -- memory (SRAM port A)

   signal mem_rd           : std_logic;
   signal mem_wr           : std_logic;
   signal mem_rd_d         : std_logic := '0';
   signal mem_wr_d         : std_logic := '0';
   signal mem_page         : unsigned(6 downto 0);
   signal mem_ro           : std_logic;
   signal mem_a13          : std_logic;
   signal req_m1           : std_logic_vector(2 downto 0) := (others => '0');
   signal ed_prev          : std_logic := '0';
   signal retn_seen        : std_logic := '0';       -- RETN, for DivMMC
   signal retn_mgr         : std_logic := '0';       -- RETN in the manager: leave it

   -- manager (M1 button): its ROM at #0000, its RAM at #8000 from the opcode
   -- fetch at #0066 of the M1 NMI until RETN
   signal mgr              : std_logic := '0';
   signal mgr_pend         : std_logic := '0';       -- M1 NMI given, #0066 not yet fetched
   -- once after power-up (FPGA configuration) the manager is called without a
   -- key, 4 frames after the last reset: it loads ks1.cfg (resource in SRAM)
   -- into the KeyJoy map and #E3 and returns at once. #07EF bit 0 = 0 in it.
   signal mgr_boot         : std_logic := '1';       -- that call is still to come
   signal mgr_bootc        : std_logic := '0';       -- this manager call is that one
   signal boot_fr          : natural range 0 to 7 := 0;  -- frames since the last reset
   signal m1_btn_d         : std_logic := '0';
   signal m1_used          : std_logic := '0';       -- M1 + digit was a function key
   signal mgr_m128_wr      : std_logic := '0';
   signal mgr_win          : std_logic_vector(7 downto 0) := (others => '0');  -- #05EF: bit 7 = SRAM page 6..0 at #C000
   signal sel_mgr          : std_logic;
   signal ulap_vid         : std_logic;
   signal ram_a_req        : std_logic := '0';
   signal ram_a_rd_n       : std_logic := '1';
   signal ram_a_addr       : std_logic_vector(20 downto 0) := (others => '0');
   signal ram_a_do         : std_logic_vector(7 downto 0) := (others => '0');
   signal rd_pipe          : std_logic_vector(2 downto 0) := (others => '0');
   signal mem_di           : std_logic_vector(7 downto 0) := (others => '1');

   -- i/o

   signal io_rd            : std_logic;
   signal io_wr            : std_logic;
   signal io_wr_d          : std_logic := '0';
   signal sel_fe           : std_logic;
   signal sel_7ffd         : std_logic;
   signal sel_fffd         : std_logic;
   signal sel_bffd         : std_logic;
   signal sel_kemp         : std_logic;
   signal sel_e3           : std_logic;
   signal sel_e7           : std_logic;
   signal sel_eb           : std_logic;
   signal sel_57           : std_logic;
   signal sel_77           : std_logic;
   signal sel_mouse        : std_logic;
   signal sel_103b         : std_logic;
   signal sel_113b         : std_logic;
   signal spi_sel          : std_logic;
   signal sel_bf3b         : std_logic;
   signal sel_ff3b         : std_logic;
   signal sel_eff7         : std_logic;
   signal sel_dff7         : std_logic;
   signal sel_bff7         : std_logic;

   -- ula+

   type pal_t is array (0 to 63) of std_logic_vector(7 downto 0);
   signal ulap_pal         : pal_t := (others => (others => '0'));
   signal ulap_reg         : std_logic_vector(7 downto 0) := (others => '0');
   signal ulap_en          : std_logic := '0';
   signal ulap_we          : std_logic := '0';
   signal ulap_wa          : natural range 0 to 63 := 0;
   signal ulap_wd          : std_logic_vector(7 downto 0) := (others => '0');
   signal ulap_rd          : std_logic_vector(7 downto 0);

   -- covox / soundrive (#80 = silence)

   signal dac_a            : unsigned(7 downto 0) := X"80";
   signal dac_b            : unsigned(7 downto 0) := X"80";
   signal dac_c            : unsigned(7 downto 0) := X"80";
   signal dac_d            : unsigned(7 downto 0) := X"80";

   -- gluk cmos

   signal port_eff7        : std_logic_vector(7 downto 0) := (others => '0');
   signal cmos_addr        : std_logic_vector(7 downto 0) := (others => '0');
   signal cmos_access      : std_logic;
   signal cmos_wr          : std_logic := '0';
   signal cmos_do          : std_logic_vector(7 downto 0);
   signal rtc_scl          : std_logic;
   signal rtc_sda          : std_logic;

   -- z-controller, i2c

   signal zc_cs_n          : std_logic := '1';
   signal i2c_scl          : std_logic := '1';
   signal i2c_sda          : std_logic := '1';
   signal i2c_scl_in       : std_logic := '1';
   signal i2c_sda_in       : std_logic := '1';

   -- divmmc

   signal port_e3          : std_logic_vector(7 downto 0) := (others => '0');
   signal port_e7          : std_logic_vector(1 downto 0) := (others => '1');
   signal a_00xx           : std_logic;
   signal rst_ep           : std_logic;
   signal am_delayed_on    : std_logic;
   signal am_delayed_off   : std_logic;
   signal am_rom3_instant  : std_logic;
   signal am_rom3_delayed  : std_logic;
   signal am_nmi_delayed   : std_logic;
   signal am_delayed_on_q    : std_logic := '0';
   signal am_delayed_off_q   : std_logic := '0';
   signal am_rom3_instant_q  : std_logic := '0';
   signal am_rom3_delayed_q  : std_logic := '0';
   signal am_nmi_delayed_q   : std_logic := '0';
   signal divmmc_rom_en    : std_logic;
   signal divmmc_ram_en    : std_logic;
   signal divmmc_rdonly    : std_logic;
   signal divmmc_bank      : std_logic_vector(3 downto 0);
   signal divmmc_nmi_hold  : std_logic;
   signal divmmc_button    : std_logic := '0';
   signal nmi_btn_d        : std_logic := '0';
   signal nmi_cnt          : natural range 0 to 1023 := 0;

   -- spi (i_CLK_CPU domain, 3.5 MHz: SCK 1.75 MHz as on a 3.5 MHz Next)

   signal spi_rd_q         : std_logic := '0';
   signal spi_wr_q         : std_logic := '0';
   signal spi_do_q         : std_logic_vector(7 downto 0) := (others => '1');
   signal spi_di           : std_logic_vector(7 downto 0);
   signal spi_sck          : std_logic;
   signal spi_mosi         : std_logic;
   signal spi_miso         : std_logic;
   signal io_di            : std_logic_vector(7 downto 0);

   signal port_7ffd        : std_logic_vector(7 downto 0) := (others => '0');
   signal ram_bank         : unsigned(4 downto 0);       -- #C000 bank, 0..31
   signal border           : std_logic_vector(2 downto 0) := (others => '0');
   signal ear_out          : std_logic := '0';
   signal mic_out          : std_logic := '0';
   signal ear_in           : std_logic := '0';

   -- ay

   signal psg_addr_wr      : std_logic := '0';
   signal psg_data_wr      : std_logic := '0';
   signal psg_di           : std_logic_vector(7 downto 0) := (others => '0');
   signal psg_do           : std_logic_vector(7 downto 0);
   signal psg_L            : std_logic_vector(11 downto 0);
   signal psg_R            : std_logic_vector(11 downto 0);
   signal beep             : unsigned(12 downto 0);
   signal ts_di            : std_logic_vector(7 downto 0);
   signal saa_wr           : std_logic := '0';
   signal saa_a0           : std_logic := '0';
   signal saa_ce           : std_logic := '0';
   signal saa_acc          : unsigned(2 downto 0) := (others => '0');
   signal saa_l, saa_r     : std_logic_vector(7 downto 0);
   signal io_rd_d          : std_logic := '0';
   signal sel_gs           : std_logic;
   signal gs_en            : std_logic;
   signal gs_zx_wr         : std_logic := '0';
   signal gs_zx_rd         : std_logic := '0';
   signal gs_33_wr         : std_logic := '0';
   signal gs_zx_do         : std_logic_vector(7 downto 0);
   signal gs_req           : std_logic;
   signal gs_addr          : std_logic_vector(20 downto 0);
   signal gs_rd_n          : std_logic;
   signal gs_do            : std_logic_vector(7 downto 0);
   signal gs_l, gs_r       : unsigned(9 downto 0);

   signal sel_uart         : std_logic;
   signal uart_rd          : std_logic := '0';
   signal uart_wr          : std_logic := '0';
   signal uart_rd_pend     : std_logic := '0';
   signal uart_reg         : std_logic_vector(1 downto 0) := "00";
   signal uart_do          : std_logic_vector(7 downto 0);
   signal uart_tx          : std_logic;
   -- the ESP (WiFi): ZX-Uno UART (#FC3B #C6 data, #C7 status) and the AY-UART
   -- (AY #0 port A: bit 3 Tx out, bit 7 Rx in, as the 128K RS232); one line each way
   signal esp_rd           : std_logic := '0';
   signal esp_rd_pend      : std_logic := '0';
   signal esp_wr           : std_logic := '0';
   signal esp_reg          : std_logic_vector(1 downto 0);
   signal esp_do           : std_logic_vector(7 downto 0);
   signal esp_tx           : std_logic;
   signal esp_rx           : std_logic;
   signal ay_pa_i          : std_logic_vector(7 downto 0);
   signal ay_pa_o          : std_logic_vector(7 downto 0);
   signal ay_pa_oe         : std_logic;
   signal audio_L          : unsigned(12 downto 0) := (others => '0');

   -- TR-DOS
   signal trdos_en         : std_logic := '0';       -- F7: esxDOS (0) / TR-DOS (1) mode, kept over resets
   signal disk_off         : std_logic := '0';       -- mode OFF: no DivMMC, no Beta 128 (an external one can work)
   signal cfg_boot_off     : std_logic := '0';       -- mode OFF at power-up
   -- configuration registers (ZX-Uno style #FC3B index / #FD3B data), kept over resets
   signal sel_fc3b, sel_fd3b : std_logic;
   signal cfg_do           : std_logic_vector(7 downto 0);

   function joy_kind (k : std_logic_vector(2 downto 0)) return std_logic_vector is
   begin
      case k is
         when "001"  => return "110";   -- Kempston 2: MD pad 2
         when "010"  => return "011";   -- Sinclair 1
         when "011"  => return "000";   -- Sinclair 2
         when "100"  => return "010";   -- Cursor
         when "101" | "110" => return "111";   -- KeyJoy 1 / 2: user defined (the manager writes the set)
         when others => return "101";   -- Kempston 1, off: MD pad 1 (Y Z X MODE from the map only)
      end case;
   end function;

   function bool2sl (b : boolean) return std_logic is
   begin
      if b then return '1'; else return '0'; end if;
   end function;

   -- #FF COREID: "KS1-PENT512-0612" (16 bytes)
   constant c_coreid : string(1 to 16) := "KS1-PENT512-0612";
   function coreid_char (i : natural) return std_logic_vector is
   begin
      return std_logic_vector(to_unsigned(character'pos(c_coreid(i + 1)), 8));
   end function;
   signal cfg_idx          : std_logic_vector(7 downto 0) := (others => '0');
   signal cfg_scan         : std_logic_vector(5 downto 0) := (others => '0');   -- SCANDBLCTRL 5:0 (no effect here)
   signal cfg_dev          : std_logic_vector(7 downto 0) := (others => '0');   -- #0E DEVOPTIONS
   signal cfg_dev2         : std_logic_vector(7 downto 0) := (others => '0');   -- #0F DEVOPTS2
   signal cfg_ks1          : std_logic_vector(7 downto 0) := (others => '0');   -- #E1 our devices / AY mode
   signal cfg_wr           : std_logic := '0';       -- one cycle: #FD3B written (cfg_idx, cfg_wd)
   signal cfg_wd           : std_logic_vector(7 downto 0) := (others => '0');
   signal cfg_rd           : std_logic := '0';       -- one cycle: #FD3B read
   signal cfg_id_p         : unsigned(3 downto 0) := (others => '0');          -- COREID string position
   signal cfg_joy          : std_logic_vector(7 downto 0) := X"30";  -- #E3: joystick 1 (2:0), 2 (6:4) kind
   signal cfg_kja          : std_logic_vector(7 downto 0) := (others => '0');   -- #E4: KeyJoy map address
   signal cfg_kjd          : std_logic_vector(7 downto 0) := (others => '0');   -- #E5: KeyJoy map data
   signal kj_we            : std_logic := '0';
   signal sel_kemp2        : std_logic;
   signal kemp1, kemp2     : std_logic_vector(7 downto 0);
   signal cfg_boot_trd     : std_logic := '0';       -- #E0 bit 2: TR-DOS mode at power-up (saved)
   signal cfg_speed_def    : std_logic_vector(1 downto 0) := "00";              -- speed after reset (saved)
   signal cfg_applied      : std_logic := '0';       -- settings from the DS1307 taken (once after power-up)
   signal cfg_loaded       : std_logic := '0';       -- ... and they were valid
   signal cfg_apply        : std_logic := '0';       -- one cycle: take rtc_cfg
   signal cfg_save         : std_logic := '0';       -- one cycle: store the settings in the DS1307
   signal rtc_cfg          : std_logic_vector(31 downto 0);
   signal rtc_cfg_ready    : std_logic;
   signal rtc_cfg_busy     : std_logic;
   signal cfg_store        : std_logic_vector(31 downto 0);
   -- expansion bus
   signal ext_en           : std_logic := '0';       -- on; changes between cpu cycles
   signal ext_act          : std_logic;              -- on, and not in the manager
   signal ext_rom          : std_logic;              -- a card replaces #0000-#3FFF (ROMCS)
   signal ext_wait_n       : std_logic;              -- turbo: stretches the cycles of the cards
   signal ext_cnt          : unsigned(4 downto 0) := (others => '0');
   signal ext_nmi_d        : std_logic := '1';
   signal io_int           : std_logic;              -- a port of the core itself
   signal int_n            : std_logic;
   signal cpu_halt_n       : std_logic;
   signal ext_dos          : std_logic := '0';       -- the program runs in a card's ROM: a Beta 128 has #1F..#FF
   signal dosx             : std_logic;              -- dos or ext_dos

   signal dis_ay, dis_ts, dis_7ffd, dis_sd, dis_ulap, dis_covox : std_logic;
   signal dis_gs, dis_saa, dis_mouse, dis_kemp, dis_zc : std_logic;
   signal mem128           : std_logic := '0';       -- F6: 512K (0) / 128K only (1), kept over resets
   signal dos              : std_logic := '0';
   signal rom3_active      : std_logic;
   signal sel_wd           : std_logic;
   signal fdc_wr           : std_logic := '0';
   signal fdc_rd           : std_logic := '0';
   signal fdc_rd_pend      : std_logic := '0';
   signal fdc_reg          : std_logic_vector(2 downto 0) := "000";
   signal fdc_reg_rd       : std_logic_vector(2 downto 0);
   signal fdc_do           : std_logic_vector(7 downto 0);
   signal pis_req, pis_we, pis_ack, pis_inval, pis_load, pis_clean : std_logic;
   signal pis_addr         : std_logic_vector(13 downto 0);
   signal pis_wd, pis_rd   : std_logic_vector(8 downto 0);
   signal pis_drive, fdc_drive, fdc_buf_drive : std_logic_vector(1 downto 0);
   signal pis_cyl, fdc_cyl, fdc_buf_cyl : std_logic_vector(7 downto 0);
   signal pis_len, pis_len1 : std_logic_vector(12 downto 0);
   signal pis_len1_set     : std_logic;
   signal pis_disks, pis_wp : std_logic_vector(3 downto 0);
   signal fdc_need, fdc_valid, fdc_dirty, fdc_busy : std_logic;
   signal pis_miso, pis_miso_en : std_logic;
   signal audio_R          : unsigned(12 downto 0) := (others => '0');

   -- keys

   signal fkey_d           : std_logic_vector(10 downto 1) := (others => '0');
   signal reset_hard       : std_logic := '0';
   signal reset_soft       : std_logic := '0';

begin

   reset <= i_RESET;

   ------------------------------------------------------------
   -- VIDEO TIMING (Next zxula_timing, Pentagon)
   ------------------------------------------------------------

   timing_mod : entity work.zxula_timing
   port map
   (
      i_CLK_28           => i_CLK_28,
      i_50_60            => '0',
      i_timing           => "100",
      i_cu_offset        => (others => '0'),
      i_CLK_7            => i_CLK_7,
      o_blank_n          => blank_n,
      o_hsync_n          => hsync_n,
      o_vsync_n          => vsync_n,
      o_frame_sync       => frame_sync,
      o_hdmi_pixel_en    => hdmi_pixel_en,
      o_hdmi_frame_lock  => hdmi_frame_lock,
      o_hc_ula           => hc_ula,
      o_vc_ula           => vc_ula,
      o_vc_cu            => open,
      o_whc              => open,
      o_wvc              => open,
      o_phc              => phc,
      o_sc               => open,
      i_inten_ula_n      => '0',
      i_inten_line       => '0',
      i_int_line         => (others => '0'),
      o_int_ula          => int_ula,
      o_int_line         => open
   );

   ------------------------------------------------------------
   -- PIXEL STAGE (CLK_7)
   ------------------------------------------------------------

   nx <= phc + 8;

   process (i_CLK_7)
      variable sh_v    : std_logic_vector(7 downto 0);
      variable at_v    : std_logic_vector(7 downto 0);
      variable pix_v   : std_logic;
      variable paper_v : boolean;
   begin
      if rising_edge(i_CLK_7) then

         if frame_sync = '1' then
            flash_cnt <= flash_cnt + 1;
         end if;

         if phc(2 downto 0) = "000" then
            sh_v := bmp_next;
            at_v := attr_next;
            fetch_col <= nx(7 downto 3);
            fetch_y <= vc_ula(7 downto 0);
            fetch_req_t7 <= not fetch_req_t7;
         else
            sh_v := shift_r(6 downto 0) & '0';
            at_v := attr_r;
         end if;

         shift_r <= sh_v;
         attr_r <= at_v;

         pix_v := sh_v(7) xor (at_v(7) and flash_cnt(4) and not ulap_vid);
         paper_v := (phc(8) = '0') and (vc_ula(8) = '0') and (vc_ula(7 downto 6) /= "11");

         if ulap_vid = '1' then
            -- ink = CLUT (flash, bright) entries 0-7, paper 8-15, border = paper of CLUT 0
            if paper_v then
               if pix_v = '1' then
                  rgb_7 <= ulap_rgb(ulap_pal(to_integer(unsigned(std_logic_vector'(at_v(7 downto 6) & '0' & at_v(2 downto 0))))));
               else
                  rgb_7 <= ulap_rgb(ulap_pal(to_integer(unsigned(std_logic_vector'(at_v(7 downto 6) & '1' & at_v(5 downto 3))))));
               end if;
            else
               rgb_7 <= ulap_rgb(ulap_pal(to_integer(unsigned(std_logic_vector'("001" & border)))));
            end if;
         elsif paper_v then
            if pix_v = '1' then
               rgb_7 <= zx_rgb(at_v(2 downto 0), at_v(6));
            else
               rgb_7 <= zx_rgb(at_v(5 downto 3), at_v(6));
            end if;
         else
            rgb_7 <= zx_rgb(border, '0');
         end if;

         blank_n_7 <= blank_n;
         hsync_n_7 <= hsync_n;
         vsync_n_7 <= vsync_n;
         hdmi_en_7 <= hdmi_pixel_en;

      end if;
   end process;

   -- output stage (CLK_14), same structure as zxnext pipeline stage 3

   process (i_CLK_14)
   begin
      if rising_edge(i_CLK_14) then
         o_RGB_VS_n <= vsync_n_7;
         o_RGB_HS_n <= hsync_n_7;
         o_RGB_BK_n <= blank_n_7;
         if blank_n_7 = '1' then
            o_RGB <= rgb_7;
         else
            o_RGB <= (others => '0');
         end if;
         o_HDMI_PIXEL <= hdmi_en_7;
      end if;
   end process;

   o_HDMI_LOCK <= hdmi_frame_lock;   -- undelayed, as in zxnext

   ------------------------------------------------------------
   -- SCREEN FETCH FROM SRAM PORT B (CLK_28)
   ------------------------------------------------------------

   -- Port B data is registered by ks1_top two edges after the request is
   -- seen, one edge later if the cpu holds port A in that cycle (the cpu
   -- never issues two port A requests in a row). wait_cnt = 5 leaves
   -- margin; two fetches take ~14 of the 32 CLK_28 cycles of a cell.

   -- the manager draws on bank 5 (it saves and restores it)
   scr_page <= c_ram_page + 7 when port_7ffd(3) = '1' and mgr = '0' else c_ram_page + 5;
   ulap_vid <= ulap_en and not mgr and not dis_ulap;

   process (i_CLK_28)
   begin
      if rising_edge(i_CLK_28) then

         fetch_req_d <= fetch_req_t7;
         fetch_req_dd <= fetch_req_d;

         case fstate is

            when F_IDLE =>
               if fetch_req_dd /= fetch_ack_t then
                  fetch_ack_t <= fetch_req_dd;
                  -- bitmap: 0 Y7 Y6 Y2 Y1 Y0 Y5 Y4 Y3 X4..X0
                  ram_b_addr <= std_logic_vector(scr_page) & '0' & std_logic_vector(fetch_y(7 downto 6))
                                & std_logic_vector(fetch_y(2 downto 0)) & std_logic_vector(fetch_y(5 downto 3))
                                & std_logic_vector(fetch_col);
                  ram_b_req_t <= not ram_b_req_t;
                  wait_cnt <= (others => '0');
                  fstate <= F_BMP_WAIT;
               end if;

            when F_BMP_WAIT =>
               if wait_cnt = 5 then
                  bmp_next <= i_RAM_B_DI;
                  -- attribute: 0x1800 + (Y/8)*32 + X
                  ram_b_addr <= std_logic_vector(scr_page) & "0110" & std_logic_vector(fetch_y(7 downto 3))
                                & std_logic_vector(fetch_col);
                  ram_b_req_t <= not ram_b_req_t;
                  wait_cnt <= (others => '0');
                  fstate <= F_ATTR_WAIT;
               else
                  wait_cnt <= wait_cnt + 1;
               end if;

            when F_ATTR_WAIT =>
               if wait_cnt = 5 then
                  attr_next <= i_RAM_B_DI;
                  fstate <= F_IDLE;
               else
                  wait_cnt <= wait_cnt + 1;
               end if;

         end case;

      end if;
   end process;

   o_RAM_B_ADDR <= ram_b_addr;
   o_RAM_B_REQ_T <= ram_b_req_t;

   ------------------------------------------------------------
   -- CPU
   ------------------------------------------------------------

   -- one T-state = 8 / 4 / 2 CLK_28 cycles at 3.5 / 7 / 14 MHz, CEN_p and
   -- CEN_n half a T apart. A new speed takes effect at the end of the
   -- 8-cycle period, where all three patterns end on CEN_p.
   --
   -- At 14 MHz a memory read has 4 CLK_28 cycles from MREQ (middle of T1)
   -- to the T80 data latch (middle of T3); the SRAM data reaches i_RAM_A_DI
   -- in that last cycle and goes to the cpu directly (cpu_di below).
   -- An opcode is taken one cycle earlier (DInst at the end of T2), and so
   -- is the fourth byte of DD CB / FD CB instructions, which is an ordinary
   -- read cycle. So at 14 MHz every memory read gets one wait state
   -- (sampled at CEN_n in T2); writes, i/o and refresh run without.

   process (i_CLK_28)
   begin
      if rising_edge(i_CLK_28) then
         cpu_ph <= cpu_ph + 1;
         if cpu_ph = "111" then
            if mgr = '1' then                   -- the manager always runs at 7 MHz
               cpu_speed <= "01";
            elsif port_eff7(4) = '1' then       -- Pentagon 1024 / ZX-Evo: turbo off
               cpu_speed <= "00";
            else
               cpu_speed <= cpu_speed_req;
            end if;
         end if;
         case cpu_speed is
            when "00" =>
               if cpu_ph = "111" then cpu_cen_p <= '1'; else cpu_cen_p <= '0'; end if;
               if cpu_ph = "011" then cpu_cen_n <= '1'; else cpu_cen_n <= '0'; end if;
            when "01" =>
               if cpu_ph(1 downto 0) = "11" then cpu_cen_p <= '1'; else cpu_cen_p <= '0'; end if;
               if cpu_ph(1 downto 0) = "01" then cpu_cen_n <= '1'; else cpu_cen_n <= '0'; end if;
            when others =>
               cpu_cen_p <= cpu_ph(0);
               cpu_cen_n <= not cpu_ph(0);
         end case;
      end if;
   end process;

   process (i_CLK_28)
   begin
      if rising_edge(i_CLK_28) then
         if cpu_mreq_n = '1' then
            m1_waited <= '0';
         elsif cpu_cen_n = '1' and cpu_wait_n = '0' then
            m1_waited <= '1';
         end if;
      end if;
   end process;

   cpu_wait_n <= '0' when (cpu_speed = "10" and cpu_mreq_n = '0' and cpu_rd_n = '0' and m1_waited = '0')
                          or ext_wait_n = '0' or (i_BUS_WAIT_n = '0' and ext_act = '1') else '1';

   -- F8 (PS/2, or M1 + 8 on the membrane): 3.5 -> 7 -> 14 -> 3.5 MHz

   process (i_CLK_28)
   begin
      if rising_edge(i_CLK_28) then
         if i_RESET = '1' then
            cpu_speed_req <= cfg_speed_def;
         elsif cfg_wr = '1' and cfg_idx = X"0B" then      -- SCANDBLCTRL bits 7:6 (11 = 14 MHz too)
            if cfg_wd(7 downto 6) = "00" then cpu_speed_req <= "00";
            elsif cfg_wd(7 downto 6) = "01" then cpu_speed_req <= "01";
            else cpu_speed_req <= "10"; end if;
         elsif cfg_apply = '1' and rtc_cfg(7 downto 0) = X"4B" then
            cpu_speed_req <= rtc_cfg(25 downto 24);
         elsif i_SPKEY_FUNCTION(8) = '1' and fkey_d(8) = '0' then
            case cpu_speed_req is
               when "00"   => cpu_speed_req <= "01";
               when "01"   => cpu_speed_req <= "10";
               when others => cpu_speed_req <= "00";
            end case;
         end if;
      end if;
   end process;

   cpu_mod : entity work.T80pa
   generic map
   (
      Mode        => 0
   )
   port map
   (
      RESET_n     => not reset,
      CLK         => i_CLK_28,
      CEN_p       => cpu_cen_p,
      CEN_n       => cpu_cen_n,
      WAIT_n      => cpu_wait_n,
      INT_n       => int_n,
      NMI_n       => cpu_nmi_n,
      BUSRQ_n     => '1',
      M1_n        => cpu_m1_n,
      MREQ_n      => cpu_mreq_n,
      IORQ_n      => cpu_iorq_n,
      RD_n        => cpu_rd_n,
      WR_n        => cpu_wr_n,
      RFSH_n      => cpu_rfsh_n,
      HALT_n      => cpu_halt_n,
      BUSAK_n     => open,
      OUT0        => '0',
      A           => cpu_a,
      DI          => cpu_di,
      DO          => cpu_do,
      R800_mode   => '0',
      REG         => open,
      DIRSet      => '0',
      DIR         => (others => '0')
   );

   -- ULA interrupt: zxula_timing gives a one-pixel pulse (four CLK_28 cycles)

   process (i_CLK_28)
   begin
      if rising_edge(i_CLK_28) then
         int_ula_d <= int_ula;
         if reset = '1' then
            cpu_int_n <= '1';
            int_cnt <= 0;
         elsif int_ula = '1' and int_ula_d = '0' then
            cpu_int_n <= '0';
            case cpu_speed is                            -- 32 T at any speed
               when "00"   => int_cnt <= c_int_len - 1;
               when "01"   => int_cnt <= c_int_len / 2 - 1;
               when others => int_cnt <= c_int_len / 4 - 1;
            end case;
         elsif int_cnt /= 0 then
            int_cnt <= int_cnt - 1;
         else
            cpu_int_n <= '1';
         end if;
      end if;
   end process;

   -- data bus to the cpu: memory (latched from SRAM), i/o, #FF on INT ack

   cpu_di <= i_BUS_DI when cpu_mreq_n = '0' and ext_rom = '1' else
             i_RAM_A_DI when cpu_mreq_n = '0' and rd_pipe(2) = '1' else
             mem_di when cpu_mreq_n = '0' else
             io_di  when cpu_iorq_n = '0' and cpu_m1_n = '1' else
             (others => '1');

   ------------------------------------------------------------
   -- MEMORY MAP AND SRAM PORT A
   ------------------------------------------------------------

   -- #0000 ROM (#7FFD bit 4: 0 = 128, 1 = 48), #4000 bank 5, #8000 bank 2,
   -- #C000 bank #7FFD(2:0). pentagon.rom pages: 0 Service, 1 TR-DOS, 2 128, 3 48.

   -- DivMMC overrides #0000-#3FFF: #0000-#1FFF esxDOS ROM (or RAM bank 3
   -- with MAPRAM), #2000-#3FFF RAM bank #E3(3:0); 8K banks, two per 16K page

   process (cpu_a, port_7ffd, ram_bank, divmmc_rom_en, divmmc_ram_en, divmmc_bank, divmmc_rdonly, dos, mgr, mgr_win)
   begin
      mem_ro <= '0';
      mem_a13 <= cpu_a(13);
      case cpu_a(15 downto 14) is
         when "00" =>
            mem_ro <= '1';
            if mgr = '1' then
               mem_page <= c_mgr_page;
            elsif divmmc_rom_en = '1' then
               mem_page <= c_esx_page;
               mem_a13 <= '0';
            elsif divmmc_ram_en = '1' then
               mem_page <= c_div_page + unsigned(divmmc_bank(3 downto 1));
               mem_a13 <= divmmc_bank(0);
               mem_ro <= divmmc_rdonly;
            elsif dos = '1' then
               mem_page <= c_rom_page + 1;
            elsif port_7ffd(4) = '1' then
               mem_page <= c_rom_page + 3;
            else
               mem_page <= c_rom_page + 2;
            end if;
         when "01" =>   mem_page <= c_ram_page + 5;
         when "10" =>
            if mgr = '1' then
               mem_page <= c_mgr_ram;
            else
               mem_page <= c_ram_page + 2;
            end if;
         when others =>
            if mgr = '1' and mgr_win(7) = '1' then
               mem_page <= unsigned(mgr_win(6 downto 0));
            else
               mem_page <= c_ram_page + ram_bank;
            end if;
      end case;
   end process;

   -- Pentagon 512: #7FFD bits 7:6 are bank bits 4:3 (bit 5 stays the lock);
   -- #EFF7 bit 2 = 1 is the Pentagon 1024 "128K only" switch

   ram_bank <= unsigned(std_logic_vector'(port_7ffd(7 downto 6) & port_7ffd(2 downto 0))) when port_eff7(2) = '0' and mem128 = '0'
          else unsigned(std_logic_vector'("00" & port_7ffd(2 downto 0)));

   mem_rd <= '1' when cpu_mreq_n = '0' and cpu_rd_n = '0' else '0';
   mem_wr <= '1' when cpu_mreq_n = '0' and cpu_wr_n = '0' else '0';

   -- one single-cycle port A request per cpu memory cycle; read data is
   -- valid three edges after the request (ks1_top registers the address,
   -- then the data) and is held in mem_di for the cpu

   process (i_CLK_28)
   begin
      if rising_edge(i_CLK_28) then

         mem_rd_d <= mem_rd;
         mem_wr_d <= mem_wr;

         ram_a_req <= '0';
         rd_pipe <= rd_pipe(1 downto 0) & '0';
         req_m1 <= req_m1(1 downto 0) & '0';
         retn_seen <= '0';
         retn_mgr <= '0';

         if reset = '0' then
            if mem_rd = '1' and mem_rd_d = '0' then
               ram_a_req <= '1';
               ram_a_rd_n <= '0';
               ram_a_addr <= std_logic_vector(mem_page) & mem_a13 & cpu_a(12 downto 0);
               rd_pipe(0) <= '1';
               req_m1(0) <= not cpu_m1_n;
            elsif mem_wr = '1' and mem_wr_d = '0' and mem_ro = '0' then
               ram_a_req <= '1';
               ram_a_rd_n <= '1';
               ram_a_addr <= std_logic_vector(mem_page) & mem_a13 & cpu_a(12 downto 0);
               ram_a_do <= cpu_do;
            end if;
         end if;

         if rd_pipe(2) = '1' then
            mem_di <= i_RAM_A_DI;
         end if;

         -- RETN (ED 45/55/5D/65/6D/75/7D) in the opcode stream ends the
         -- DivMMC NMI mapping

         if reset = '1' then
            ed_prev <= '0';
         elsif req_m1(2) = '1' then
            if ed_prev = '1' then
               ed_prev <= '0';
               if i_RAM_A_DI(7 downto 6) = "01" and i_RAM_A_DI(2 downto 0) = "101" and i_RAM_A_DI(5 downto 3) /= "001" then
                  retn_seen <= not mgr;
                  retn_mgr <= mgr;
               end if;
            elsif i_RAM_A_DI = X"ED" then
               ed_prev <= '1';
            end if;
         end if;

      end if;
   end process;

   o_RAM_A_ADDR_21 <= '0';
   -- the GS cpu takes port A in the cycles the main cpu leaves free
   o_RAM_A_ADDR <= gs_addr when gs_req = '1' else ram_a_addr;
   o_RAM_A_REQ <= ram_a_req or gs_req;
   o_RAM_A_RD_n <= gs_rd_n when gs_req = '1' else ram_a_rd_n;
   o_RAM_A_DO <= gs_do when gs_req = '1' else ram_a_do;

   ------------------------------------------------------------
   -- I/O PORTS
   ------------------------------------------------------------

   io_rd <= '1' when cpu_iorq_n = '0' and cpu_m1_n = '1' and cpu_rd_n = '0' else '0';
   io_wr <= '1' when cpu_iorq_n = '0' and cpu_m1_n = '1' and cpu_wr_n = '0' else '0';

   sel_fe   <= not cpu_a(0) and not (ext_act and i_BUS_IORQULA_n);                                                  -- #FE
   sel_7ffd <= '1' when cpu_a(15) = '0' and cpu_a(1) = '0' and dis_7ffd = '0' else '0';   -- #7FFD
   sel_fffd <= '1' when cpu_a(15 downto 14) = "11" and cpu_a(1) = '0' and dis_ay = '0' else '0';  -- #FFFD
   sel_bffd <= '1' when cpu_a(15 downto 14) = "10" and cpu_a(1) = '0' and dis_ay = '0' else '0';  -- #BFFD
   sel_kemp <= '1' when cpu_a(7 downto 5) = "000" and cpu_a(0) = '1' and dosx = '0' and dis_kemp = '0' else '0';  -- #1F
   sel_kemp2 <= '1' when cpu_a(7 downto 0) = X"37" and dosx = '0' and dis_kemp = '0' else '0';  -- #37 Kempston 2
   sel_wd   <= '1' when cpu_a(4 downto 0) = "11111" and dos = '1' else '0';             -- WD #1F..#7F, Beta #FF
   sel_e3   <= '1' when cpu_a(7 downto 0) = X"E3" and disk_off = '0' else '0';             -- DivMMC control
   sel_e7   <= '1' when cpu_a(7 downto 0) = X"E7" and dis_sd = '0' and disk_off = '0' else '0';            -- SPI card select
   sel_eb   <= '1' when cpu_a(7 downto 0) = X"EB" and dis_sd = '0' and disk_off = '0' else '0';            -- SPI data
   sel_57   <= '1' when cpu_a(7 downto 0) = X"57" and ((dis_sd = '0' and dis_zc = '0') or mgr = '1') else '0';  -- Z-Controller data
   sel_77   <= '1' when cpu_a(7 downto 0) = X"77" and ((dis_sd = '0' and dis_zc = '0') or mgr = '1') else '0';  -- Z-Controller control
   sel_mouse <= '1' when cpu_a(7 downto 0) = X"DF" and dis_mouse = '0' else '0';       -- Kempston mouse (#xADF/#xBDF/#xFDF)
   sel_103b <= '1' when cpu_a = X"103B" else '0';                                       -- I2C SCL
   sel_113b <= '1' when cpu_a = X"113B" else '0';                                       -- I2C SDA
   sel_bf3b <= '1' when cpu_a = X"BF3B" and dis_ulap = '0' else '0';                   -- ULA+ register
   sel_ff3b <= '1' when cpu_a = X"FF3B" and dis_ulap = '0' else '0';                   -- ULA+ data
   sel_fc3b <= '1' when cpu_a = X"FC3B" else '0';                                       -- configuration index
   sel_fd3b <= '1' when cpu_a = X"FD3B" else '0';                                       -- configuration data
   sel_eff7 <= '1' when cpu_a = X"EFF7" else '0';                                       -- bit 7: Gluk CMOS on
   sel_dff7 <= '1' when cpu_a = X"DFF7" and port_eff7(7) = '1' else '0';                -- CMOS address
   sel_bff7 <= '1' when cpu_a = X"BFF7" and port_eff7(7) = '1' else '0';                -- CMOS data
   sel_gs   <= '1' when cpu_a(7 downto 4) = "1011" and cpu_a(2 downto 0) = "011" and gs_en = '1' and dis_gs = '0' else '0';  -- GS #B3/#BB
   sel_uart <= '1' when cpu_a(15 downto 11) = "00010" and (cpu_a(10) xor (cpu_a(9) and cpu_a(8))) = '1'
                    and cpu_a(7 downto 0) = X"3B" else '0';                               -- Pi UART #133B..#163B (as Next)

   sel_mgr  <= '1' when cpu_a(15 downto 11) = "00000" and cpu_a(7 downto 0) = X"EF" and mgr = '1' else '0';  -- manager #00EF..#07EF
   spi_sel  <= sel_eb or sel_57;

   o_KBD_ROW <= cpu_a(15 downto 8);
   o_KBD_CANCEL <= '0';

   -- manager ports (only while it runs): #01EF #7FFD, #02EF #EFF7, #03EF #FE
   -- (ear, mic, border), #04EF modes (bit 0 TR-DOS, 1 128K, 2 DOS ROM, 3 SD card 0
   -- selected by the program: #E7 or #77),
   -- #00EF = #4D ("M"); writing #04EF bit 1 sets 128K; #05EF (r/w) bit 7 = 1:
   -- SRAM page bits 6..0 at #C000 instead of the #7FFD bank (0 again on exit)

   io_di <= X"4D"                               when sel_mgr = '1' and cpu_a(10 downto 8) = "000" else
            port_7ffd                           when sel_mgr = '1' and cpu_a(10 downto 8) = "001" else
            port_eff7                           when sel_mgr = '1' and cpu_a(10 downto 8) = "010" else
            "000" & ear_out & mic_out & border  when sel_mgr = '1' and cpu_a(10 downto 8) = "011" else
            "0000" & not (port_e7(0) and zc_cs_n) & dos & mem128 & trdos_en when sel_mgr = '1' and cpu_a(10 downto 8) = "100" else
            mgr_win                             when sel_mgr = '1' and cpu_a(10 downto 8) = "101" else
            i_JOY_LEFT(7 downto 0) or i_JOY_RIGHT(7 downto 0) when sel_mgr = '1' and cpu_a(10 downto 8) = "110" else
            "1111111" & not mgr_bootc           when sel_mgr = '1' and cpu_a(10 downto 8) = "111" else
            (others => '1')                     when sel_mgr = '1' else
            fdc_do                              when sel_wd = '1' else
            cfg_idx                             when sel_fc3b = '1' else
            cfg_do                              when sel_fd3b = '1' else
            '1' & ear_in & '1' & i_KBD_COL      when sel_fe = '1' else
            psg_do                              when sel_fffd = '1' else
            kemp1                               when sel_kemp = '1' else   -- 8 bit: START A C B U D L R
            kemp2                               when sel_kemp2 = '1' else
            port_e3(7 downto 6) & "00" & port_e3(3 downto 0) when sel_e3 = '1' else
            spi_di                              when spi_sel = '1' else
            X"FC"                               when sel_77 = '1' else   -- card in, not write protected
            i_MOUSE_X                           when sel_mouse = '1' and cpu_a(11 downto 8) = X"B" else
            i_MOUSE_Y                           when sel_mouse = '1' and cpu_a(11 downto 8) = X"F" else
            i_MOUSE_WHEEL & '1' & (not i_MOUSE_BUTTON(2)) & (not i_MOUSE_BUTTON(0)) & (not i_MOUSE_BUTTON(1))
                                                when sel_mouse = '1' and cpu_a(11 downto 8) = X"A" else
            "1111111" & i2c_scl_in              when sel_103b = '1' else
            "1111111" & i2c_sda_in              when sel_113b = '1' else
            ulap_rd                             when sel_ff3b = '1' and ulap_reg(7 downto 6) = "00" else
            "0000000" & ulap_en                 when sel_ff3b = '1' and ulap_reg(7 downto 6) = "01" else
            cmos_do                             when sel_bff7 = '1' else
            gs_zx_do                            when sel_gs = '1' else
            uart_do                             when sel_uart = '1' else
            i_BUS_DI                            when ext_act = '1' else   -- a card on the expansion bus
            (others => '1');

   ulap_rd <= ulap_pal(to_integer(unsigned(ulap_reg(5 downto 0))));

   process (i_CLK_28)
   begin
      if rising_edge(i_CLK_28) then

         io_wr_d <= io_wr;
         io_rd_d <= io_rd;
         gs_zx_wr <= '0';
         gs_zx_rd <= '0';
         gs_33_wr <= '0';
         if io_rd = '1' and io_rd_d = '0' and sel_gs = '1' then
            gs_zx_rd <= '1';
         end if;
         -- UART: the read takes effect (Rx FIFO pop) at the end of the I/O cycle
         uart_rd <= '0';
         uart_wr <= '0';
         if io_rd = '1' and io_rd_d = '0' and sel_uart = '1' then
            uart_rd_pend <= '1';
            uart_reg <= cpu_a(9 downto 8);
         elsif io_rd = '0' and uart_rd_pend = '1' then
            uart_rd_pend <= '0';
            uart_rd <= '1';
         end if;
         if io_wr = '1' and io_wr_d = '0' and sel_uart = '1' then
            uart_wr <= '1';
            uart_reg <= cpu_a(9 downto 8);
         end if;
         -- WD1793: as the UART, a read (DRQ / INTRQ clear) ends with the I/O cycle
         fdc_rd <= '0';
         fdc_wr <= '0';
         if io_rd = '1' and io_rd_d = '0' and sel_wd = '1' then
            fdc_rd_pend <= '1';
            fdc_reg <= fdc_reg_rd;
         elsif io_rd = '0' and fdc_rd_pend = '1' then
            fdc_rd_pend <= '0';
            fdc_rd <= '1';
         end if;
         if io_wr = '1' and io_wr_d = '0' and sel_wd = '1' then
            fdc_wr <= '1';
            fdc_reg <= fdc_reg_rd;
         end if;
         ear_in <= i_AUDIO_EAR;
         mgr_m128_wr <= '0';
         if io_wr = '1' and io_wr_d = '0' and sel_mgr = '1' and cpu_a(10 downto 8) = "100" then
            mgr_m128_wr <= '1';
         end if;
         if mgr = '0' then
            mgr_win <= (others => '0');
         elsif io_wr = '1' and io_wr_d = '0' and sel_mgr = '1' and cpu_a(10 downto 8) = "101" then
            mgr_win <= cpu_do;
         end if;
         i2c_scl_in <= i_I2C_SCL_n;
         i2c_sda_in <= i_I2C_SDA_n;

         psg_addr_wr <= '0';
         psg_data_wr <= '0';
         ulap_we <= '0';
         cmos_wr <= '0';
         saa_wr <= '0';

         if reset = '1' then
            port_7ffd <= (others => '0');
            border <= (others => '0');
            ear_out <= '0';
            mic_out <= '0';
            port_e3 <= (others => '0');
            port_e7 <= (others => '1');
            zc_cs_n <= '1';
            i2c_scl <= '1';
            i2c_sda <= '1';
            ulap_reg <= (others => '0');
            ulap_en <= '0';
            dac_a <= X"80";
            dac_b <= X"80";
            dac_c <= X"80";
            dac_d <= X"80";
            port_eff7 <= (others => '0');
         elsif io_wr = '1' and io_wr_d = '0' then
            if sel_bf3b = '1' then
               ulap_reg <= cpu_do;
            end if;
            if sel_ff3b = '1' then
               if ulap_reg(7 downto 6) = "00" then
                  ulap_we <= '1';
                  ulap_wa <= to_integer(unsigned(ulap_reg(5 downto 0)));
                  ulap_wd <= cpu_do;
               elsif ulap_reg(7 downto 6) = "01" then
                  ulap_en <= cpu_do(0);
               end if;
            end if;
            -- Covox #FB = A + D; Soundrive 1.05: #1F A, #0F B (left), #4F C, #5F D (right);
            -- Profi Covox: #3F A (left), #5F D (right)
            if dosx = '0' and dis_covox = '0' then
            case cpu_a(7 downto 0) is
               when X"FB"  => dac_a <= unsigned(cpu_do); dac_d <= unsigned(cpu_do);
               when X"1F"  => dac_a <= unsigned(cpu_do);
               when X"3F"  => dac_a <= unsigned(cpu_do);
               when X"0F"  => dac_b <= unsigned(cpu_do);
               when X"4F"  => dac_c <= unsigned(cpu_do);
               when X"5F"  => dac_d <= unsigned(cpu_do);
               when others => null;
            end case;
            end if;
            if sel_gs = '1' then
               gs_zx_wr <= '1';
            end if;
            if cpu_a(7 downto 0) = X"33" then
               gs_33_wr <= '1';
            end if;
            if cpu_a(7 downto 0) = X"FF" and dosx = '0' and dis_saa = '0' then   -- SAA1099: #1FF address, #FF data
               saa_wr <= '1';
               saa_a0 <= cpu_a(8);
            end if;
            if sel_eff7 = '1' then
               port_eff7 <= cpu_do;
            end if;
            if sel_dff7 = '1' then
               cmos_addr <= cpu_do;
            end if;
            if sel_bff7 = '1' then
               cmos_wr <= '1';
            end if;
            if sel_77 = '1' then
               zc_cs_n <= cpu_do(1);                           -- bit 0 (card power) is ignored
            end if;
            if sel_103b = '1' then
               i2c_scl <= cpu_do(0);
            end if;
            if sel_113b = '1' then
               i2c_sda <= cpu_do(0);
            end if;
            if sel_e3 = '1' then
               port_e3(7) <= cpu_do(7);                        -- CONMEM
               port_e3(6) <= cpu_do(6) or port_e3(6);          -- MAPRAM, cleared by reset only
               port_e3(3 downto 0) <= cpu_do(3 downto 0);
            end if;
            if sel_e7 = '1' then
               -- esxDOS may write garbage above bit 1; one card at most
               case cpu_do(1 downto 0) is
                  when "10"   => port_e7 <= "10";             -- card 0
                  when "01"   => port_e7 <= "01";             -- card 1
                  when others => port_e7 <= "11";
               end case;
            end if;
            if sel_fe = '1' then
               border <= cpu_do(2 downto 0);
               mic_out <= cpu_do(3);
               ear_out <= cpu_do(4);
            end if;
            if sel_7ffd = '1' and port_7ffd(5) = '0' then
               port_7ffd <= cpu_do;
            end if;
            if sel_fffd = '1' then
               psg_addr_wr <= '1';
            end if;
            if sel_bffd = '1' then
               psg_data_wr <= '1';
            end if;
            psg_di <= cpu_do;
         end if;

      end if;
   end process;

   process (i_CLK_28)
   begin
      if rising_edge(i_CLK_28) then
         if ulap_we = '1' then
            ulap_pal(ulap_wa) <= ulap_wd;
         end if;
      end if;
   end process;

   ------------------------------------------------------------
   -- SAA1099 (#1FF address, #FF data), 8 MHz = 28 MHz * 2/7
   ------------------------------------------------------------

   process (i_CLK_28)
   begin
      if rising_edge(i_CLK_28) then
         if saa_acc >= 5 then
            saa_acc <= saa_acc - 5;
            saa_ce <= '1';
         else
            saa_acc <= saa_acc + 2;
            saa_ce <= '0';
         end if;
      end if;
   end process;

   saa : entity work.saa1099
   port map
   (
      i_CLK    => i_CLK_28,
      i_CE     => saa_ce,
      i_reset  => reset,
      i_wr     => saa_wr,
      i_a0     => saa_a0,
      i_di     => psg_di,
      o_L      => saa_l,
      o_R      => saa_r
   );

   ------------------------------------------------------------
   -- GENERAL SOUND (ZXM-GeneralSound): #B3 data, #BB command/status, #33 bit 4 off
   ------------------------------------------------------------

   gs_mod : entity work.gs
   generic map
   (
      g_rom_page  => g_gsrom_page,
      g_ram_page  => g_gsram_page,
      g_ram_bits  => g_gsram_bits
   )
   port map
   (
      i_CLK       => i_CLK_28,
      i_reset     => reset,
      i_zx_wr     => gs_zx_wr,
      i_zx_rd     => gs_zx_rd,
      i_zx_a3     => cpu_a(3),
      i_zx_di     => psg_di,
      o_zx_do     => gs_zx_do,
      i_zx_33_wr  => gs_33_wr,
      o_enabled   => gs_en,
      i_mem_free  => not ram_a_req,
      o_mem_req   => gs_req,
      o_mem_addr  => gs_addr,
      o_mem_rd_n  => gs_rd_n,
      o_mem_do    => gs_do,
      i_mem_di    => i_RAM_A_DI,
      o_L         => gs_l,
      o_R         => gs_r
   );

   ------------------------------------------------------------
   -- GLUK CMOS CLOCK (DS1307 over I2C)
   ------------------------------------------------------------

   cmos_access <= '1' when (io_rd = '1' or io_wr = '1') and (sel_dff7 = '1' or sel_bff7 = '1') else '0';

   rtc_mod : entity work.gluk_rtc
   port map
   (
      i_CLK          => i_CLK_28,
      i_reset        => reset,
      i_access       => cmos_access,
      i_a            => cmos_addr,
      i_wr           => cmos_wr,
      i_di           => psg_di,          -- cpu_do latched with the write strobe
      o_do           => cmos_do,
      i_cpu_scl      => i2c_scl,
      i_cpu_sda      => i2c_sda,
      i_scl          => i2c_scl_in,
      i_sda          => i2c_sda_in,
      o_scl          => rtc_scl,
      o_sda          => rtc_sda,
      i_cfg_we       => cfg_save,
      i_cfg          => cfg_store,
      o_cfg          => rtc_cfg,
      o_cfg_ready    => rtc_cfg_ready,
      o_cfg_busy     => rtc_cfg_busy
   );

   ------------------------------------------------------------
   -- CONFIGURATION REGISTERS (ZX-Uno style: #FC3B index, #FD3B data)
   ------------------------------------------------------------
   -- #00 MASTERCONF  read only: bit 7 = 1 (no boot mode), bit 1 = DivMMC on (esxDOS mode)
   -- #0B SCANDBLCTRL bits 7:6 cpu speed 00 3.5, 01 7, 10 (11) 14 MHz; 5:0 kept only
   -- #0E DEVOPTIONS  1 = off: 0 AY, 1 TurboSound (2nd AY), 2 #7FFD paging, 7 SD card
   --                 (DivMMC and Z-Controller); 6..3 kept only
   -- #0F DEVOPTS2    1 = off: 0 ULA+, 3 Covox / Soundrive; 7: 1 = the expansion bus on; others kept only
   -- #E0 mode        0 TR-DOS mode (takes effect at the next reset), 1 128K only,
   --                 2 TR-DOS mode at power-up (stored instead of bit 0),
   --                 4:3 cpu speed after a reset (stored; 00 3.5, 01 7, 10 14 MHz);
   --                 5 mode OFF (no DivMMC, no Beta 128: for external ones), 6 the same at power-up;
   --                 writing bit 7 = 1 resets the machine
   -- #E1 devices     1 = off: 0 General Sound, 1 SAA1099, 2 Kempston mouse,
   --                 3 Kempston joystick, 4 Z-Controller; 6 AY stereo ACB (0 ABC), 7 AY mono
   -- #E3 joysticks   bits 2:0 joystick 1 (left), 6:4 joystick 2: 0 Kempston 1 (#1F),
   --                 1 Kempston 2 (#37), 2 Sinclair 1, 3 Sinclair 2, 4 Cursor, 5 KeyJoy, 6 off
   -- #E4 KeyJoy addr bit 4 = joystick 2, 3:0 button (0 R 1 L 2 D 3 U 4 B 5 C 6 A 7 START 8 Y 9 Z 10 X 11 MODE)
   -- #E5 KeyJoy key  write only: half-row 5:3 (0 = #FE .. 7 = #7F), bit 2:0 (7 = no key);
   --                 buttons 5..11 of that table are keys for Kempston too (as on the Next)
   -- #E2 settings    write #53 ("S"): store #0E, #0F 0/3, #E0 (128K, mode and speed at start), #E1 in the
   --                 DS1307 (3A..3D); they are taken at power-up and the speed after
   --                 every reset. Read: bit 7 = taken at power-up, bit 0 = still storing
   -- #C6 UARTDATA    the ESP (WiFi) UART, 115200 8N1: write sends a byte; read takes
   --                 the next received one (a 2K FIFO)
   -- #C7 UARTSTAT    read: bit 7 a byte received, bit 6 still sending (as ZX-Uno)
   -- #FF COREID      a 16 byte string, read #FD3B again and again (writing #FC3B restarts)
   -- All registers are kept over resets (as the F6/F7 modes).

   cfg_store <= cfg_boot_off & cfg_dev2(7) & cfg_dev2(3) & cfg_dev2(0) & mem128 & cfg_boot_trd & cfg_speed_def & cfg_ks1 & cfg_dev & X"4B";

   dis_ay    <= cfg_dev(0);
   dis_ts    <= cfg_dev(1);
   dis_7ffd  <= cfg_dev(2);
   dis_sd    <= cfg_dev(7);
   dis_ulap  <= cfg_dev2(0);
   dis_covox <= cfg_dev2(3);
   dis_gs    <= cfg_ks1(0);
   dis_saa   <= cfg_ks1(1);
   dis_mouse <= cfg_ks1(2);
   dis_kemp  <= cfg_ks1(3);
   dis_zc    <= cfg_ks1(4);

   cfg_do <= "100000" & not trdos_en & '0'           when cfg_idx = X"00" else
             cpu_speed_req & cfg_scan                when cfg_idx = X"0B" else
             cfg_dev                                 when cfg_idx = X"0E" else
             cfg_dev2                                when cfg_idx = X"0F" else
             '0' & cfg_boot_off & disk_off & cfg_speed_def & cfg_boot_trd & mem128 & trdos_en when cfg_idx = X"E0" else
             cfg_ks1                                 when cfg_idx = X"E1" else
             cfg_joy                                 when cfg_idx = X"E3" else
             cfg_kja                                 when cfg_idx = X"E4" else
             cfg_loaded & "000000" & rtc_cfg_busy    when cfg_idx = X"E2" else
             esp_do                                  when cfg_idx = X"C6" else
             esp_do(0) & esp_do(1) & "000000"        when cfg_idx = X"C7" else
             coreid_char(to_integer(cfg_id_p))       when cfg_idx = X"FF" else
             (others => '1');

   process (i_CLK_28)
   begin
      if rising_edge(i_CLK_28) then
         cfg_wr <= '0';
         cfg_save <= '0';
         cfg_apply <= '0';
         if io_wr = '1' and io_wr_d = '0' and sel_fd3b = '1' then
            cfg_wr <= '1';
            cfg_wd <= cpu_do;
         end if;
         if cfg_wr = '1' then
            case cfg_idx is
               when X"0B" => cfg_scan <= cfg_wd(5 downto 0);
               when X"0E" => cfg_dev <= cfg_wd;
               when X"0F" => cfg_dev2 <= cfg_wd;
               when X"E1" => cfg_ks1 <= cfg_wd;
               when X"E0" => cfg_boot_trd <= cfg_wd(2);
                             cfg_boot_off <= cfg_wd(6);
                             if cfg_wd(4 downto 3) = "00" then cfg_speed_def <= "00";
                             elsif cfg_wd(4 downto 3) = "01" then cfg_speed_def <= "01";
                             else cfg_speed_def <= "10";
                             end if;
               when X"E3" => cfg_joy <= cfg_wd;
               when X"E4" => cfg_kja <= cfg_wd;
               when X"E5" => cfg_kjd <= cfg_wd;
               when X"E2" =>
                  if cfg_wd = X"53" then
                     cfg_save <= '1';
                  end if;
               when others => null;
            end case;
         end if;
         -- the index and the COREID position (it moves when a read of #FD3B ends)
         if i_RESET = '1' then
            cfg_idx <= (others => '0');
            cfg_id_p <= (others => '0');
            cfg_rd <= '0';
         elsif io_wr = '1' and io_wr_d = '0' and sel_fc3b = '1' then
            cfg_idx <= cpu_do;
            cfg_id_p <= (others => '0');
         elsif io_rd = '1' and io_rd_d = '0' and sel_fd3b = '1' and cfg_idx = X"FF" then
            cfg_rd <= '1';
         elsif io_rd = '0' and cfg_rd = '1' then
            cfg_rd <= '0';
            cfg_id_p <= cfg_id_p + 1;
         end if;
         -- the ESP UART: a byte sent on a write of #C6, the FIFO popped when a read ends
         esp_wr <= '0';
         esp_rd <= '0';
         if cfg_wr = '1' and cfg_idx = X"C6" then
            esp_wr <= '1';
         end if;
         if io_rd = '1' and io_rd_d = '0' and sel_fd3b = '1' and cfg_idx = X"C6" then
            esp_rd_pend <= '1';
         elsif io_rd = '0' and esp_rd_pend = '1' then
            esp_rd_pend <= '0';
            esp_rd <= '1';
         end if;
         -- the saved settings, once after power-up (an F7 / #E0 reset must not undo a change)
         if rtc_cfg_ready = '1' and cfg_applied = '0' then
            cfg_applied <= '1';
            cfg_apply <= '1';
            if rtc_cfg(7 downto 0) = X"4B" then
               cfg_loaded <= '1';
               cfg_dev <= rtc_cfg(15 downto 8);
               cfg_ks1 <= rtc_cfg(23 downto 16);
               cfg_dev2(0) <= rtc_cfg(28);
               cfg_dev2(3) <= rtc_cfg(29);
               cfg_dev2(7) <= rtc_cfg(30);
               cfg_boot_trd <= rtc_cfg(26);
               cfg_boot_off <= rtc_cfg(31);
               cfg_speed_def <= rtc_cfg(25 downto 24);
            end if;
         end if;
      end if;
   end process;

   ------------------------------------------------------------
   -- DIVMMC (Next divmmc.vhd)
   ------------------------------------------------------------

   -- entry points = Next defaults (NR #B8 = #83, #B9 = #01, #BA = #00,
   -- #BB = #CD): #0000 always; #0008, #0038, #04C6, #0562 and instant #3Dxx
   -- only with the 48K ROM paged in; #0066 after the NMI button; all others
   -- "delayed" (mapped after the opcode fetch); #1FF8-#1FFF unmaps

   a_00xx <= '1' when cpu_a(15 downto 8) = X"00" else '0';
   rst_ep <= '1' when a_00xx = '1' and cpu_a(7 downto 6) = "00" and cpu_a(2 downto 0) = "000" else '0';

   am_delayed_on   <= '1' when rst_ep = '1' and cpu_a(5 downto 3) = "000" else '0';
   am_rom3_delayed <= '1' when (rst_ep = '1' and (cpu_a(5 downto 3) = "001" or cpu_a(5 downto 3) = "111")) or
                               cpu_a = X"04C6" or cpu_a = X"0562" else '0';
   am_rom3_instant <= '1' when cpu_a(15 downto 8) = X"3D" and trdos_en = '0' else '0';
   am_delayed_off  <= '1' when cpu_a(15 downto 3) = "0001111111111" else '0';
   am_nmi_delayed  <= '1' when cpu_a = X"0066" else '0';

   -- latched while M1 is low and before MREQ, as in zxnext

   process (i_CLK_28)
   begin
      if falling_edge(i_CLK_28) then
         if cpu_m1_n = '1' or mgr = '1' then             -- no automap in the manager
            am_delayed_on_q <= '0';
            am_delayed_off_q <= '0';
            am_rom3_instant_q <= '0';
            am_rom3_delayed_q <= '0';
            am_nmi_delayed_q <= '0';
         elsif cpu_mreq_n = '1' then
            am_delayed_on_q <= am_delayed_on;
            am_delayed_off_q <= am_delayed_off;
            am_rom3_instant_q <= am_rom3_instant;
            am_rom3_delayed_q <= am_rom3_delayed;
            am_nmi_delayed_q <= am_nmi_delayed;
         end if;
      end if;
   end process;

   -- TR-DOS: DOS mode switches at the same point (the opcode fetch is already
   -- from the new ROM)

   rom3_active <= port_7ffd(4) and not dos;

   process (i_CLK_28)
   begin
      if falling_edge(i_CLK_28) then
         if reset = '1' or trdos_en = '0' or disk_off = '1' then
            dos <= '0';
         elsif cpu_m1_n = '0' and cpu_mreq_n = '1' and cpu_iorq_n = '1' then
            -- only from the 48K ROM itself: esxDOS runs code from DivMMC RAM at #2000-#3FFF
            if cpu_a(15 downto 8) = X"3D" and port_7ffd(4) = '1' and divmmc_rom_en = '0' and divmmc_ram_en = '0' and mgr = '0' then
               dos <= '1';
            elsif cpu_a(15 downto 14) /= "00" then
               dos <= '0';
            end if;
         end if;
      end if;
   end process;

   -- manager: on at the opcode fetch of #0066 after the M1 NMI (as DOS, the
   -- fetch itself is already from the manager ROM), off after its RETN

   process (i_CLK_28)
   begin
      if falling_edge(i_CLK_28) then
         if reset = '1' then
            mgr <= '0';
         elsif mgr = '1' then
            if retn_mgr = '1' then
               mgr <= '0';
            end if;
         elsif mgr_pend = '1' and cpu_m1_n = '0' and cpu_mreq_n = '1' and cpu_iorq_n = '1' and cpu_a = X"0066" then
            mgr <= '1';
         end if;
      end if;
   end process;

   fdc_reg_rd <= "100" when cpu_a(7) = '1' else '0' & cpu_a(6 downto 5);

   divmmc_mod : entity work.divmmc
   port map
   (
      i_CLK                => i_CLK_28,
      i_reset              => reset,

      i_cpu_a_15_13        => cpu_a(15 downto 13),
      i_cpu_mreq_n         => cpu_mreq_n,
      i_cpu_m1_n           => cpu_m1_n,

      i_en                 => '1',
      i_automap_reset      => trdos_en or disk_off,       -- TR-DOS mode: no automap at all (esxDOS and TR-DOS share entry points)
      i_automap_active     => '1',               -- #0000-#3FFF is always ROM here
      i_automap_rom3_active=> rom3_active,       -- 48K BASIC ROM paged in (not TR-DOS)
      i_retn_seen          => retn_seen,

      i_divmmc_button      => divmmc_button,
      i_divmmc_reg         => port_e3(7 downto 6) & "00" & port_e3(3 downto 0),

      i_automap_instant_on      => '0',
      i_automap_delayed_on      => am_delayed_on_q,
      i_automap_delayed_off     => am_delayed_off_q,
      i_automap_rom3_instant_on => am_rom3_instant_q,
      i_automap_rom3_delayed_on => am_rom3_delayed_q,
      i_automap_nmi_instant_on  => '0',
      i_automap_nmi_delayed_on  => am_nmi_delayed_q,

      o_divmmc_rom_en      => divmmc_rom_en,
      o_divmmc_ram_en      => divmmc_ram_en,
      o_divmmc_rdonly      => divmmc_rdonly,
      o_divmmc_ram_bank    => divmmc_bank,

      o_disable_nmi        => divmmc_nmi_hold,
      o_automap_held       => open
   );

   -- Drive button: NMI to the cpu (T80 detects the edge), held 128 T,
   -- ignored while DivMMC is mapped or an NMI is already pending

   process (i_CLK_28)
   begin
      if rising_edge(i_CLK_28) then
         nmi_btn_d <= i_SPKEY_BUTTONS(1);
         ext_nmi_d <= i_BUS_NMI_n;
         divmmc_button <= '0';
         -- M1 alone (pressed and released with no digit = no function key) calls the manager
         m1_btn_d <= i_SPKEY_BUTTONS(0);
         if i_SPKEY_BUTTONS(0) = '1' and i_SPKEY_FUNCTION /= "0000000000" then
            m1_used <= '1';
         elsif i_SPKEY_BUTTONS(0) = '0' and m1_btn_d = '0' then
            m1_used <= '0';
         end if;
         if mgr = '1' then
            mgr_pend <= '0';
         end if;
         if retn_mgr = '1' then
            mgr_bootc <= '0';
         end if;
         if reset = '1' then
            boot_fr <= 0;
         elsif int_ula = '1' and int_ula_d = '0' and boot_fr /= 7 then
            boot_fr <= boot_fr + 1;
         end if;
         if reset = '1' then
            cpu_nmi_n <= '1';
            nmi_cnt <= 0;
            mgr_pend <= '0';
         elsif i_SPKEY_BUTTONS(1) = '1' and nmi_btn_d = '0' and divmmc_nmi_hold = '0' and nmi_cnt = 0 and mgr = '0' then
            divmmc_button <= '1';
            cpu_nmi_n <= '0';
            nmi_cnt <= 1023;
         elsif ext_act = '1' and i_BUS_NMI_n = '0' and ext_nmi_d = '1' and nmi_cnt = 0 then
            cpu_nmi_n <= '0';
            nmi_cnt <= 1023;
         elsif i_SPKEY_BUTTONS(0) = '0' and m1_btn_d = '1' and m1_used = '0' and divmmc_nmi_hold = '0' and nmi_cnt = 0
               and mgr = '0' and mgr_pend = '0' then
            mgr_pend <= '1';
            mgr_bootc <= '0';                 -- a call by the user
            cpu_nmi_n <= '0';
            nmi_cnt <= 1023;
         elsif g_boot_call and mgr_boot = '1' and cfg_applied = '1' and boot_fr = 4 and divmmc_nmi_hold = '0' and nmi_cnt = 0
               and mgr = '0' and mgr_pend = '0' then
            mgr_boot <= '0';                  -- the power-up call (see mgr_boot)
            mgr_bootc <= '1';
            mgr_pend <= '1';
            cpu_nmi_n <= '0';
            nmi_cnt <= 1023;
         elsif nmi_cnt /= 0 then
            nmi_cnt <= nmi_cnt - 1;
         else
            cpu_nmi_n <= '1';
         end if;
      end if;
   end process;

   -- SPI master (Next) on i_CLK_CPU = 7 MHz (o_CPU_SPEED = "01"; the cpu
   -- itself runs from CLK_28 clock enables at 3.5 MHz and ignores CLK_CPU).
   -- A byte takes 16 CLK_CPU = 8 T. At 3.5 MHz it took 16 T plus the input
   -- register below, one cycle more than the 16 T between the two INIRs
   -- esxDOS uses per sector: the byte at the seam was lost.
   -- The port #EB strobes and data are registered into the CLK_CPU domain;
   -- an i/o cycle (about 6 CLK_CPU) is shorter than a transfer, so one
   -- access starts exactly one transfer.

   process (i_CLK_CPU)
   begin
      if rising_edge(i_CLK_CPU) then
         spi_rd_q <= io_rd and spi_sel;
         spi_wr_q <= io_wr and spi_sel;
         spi_do_q <= cpu_do;
      end if;
   end process;

   -- card 0 is selected by DivMMC (#E7) or by the Z-Controller (#77)

   spi_miso <= i_SPI_SD_MISO when port_e7 /= "11" or zc_cs_n = '0' else '1';

   spi_mod : entity work.spi_master
   port map
   (
      i_CLK          => i_CLK_CPU,
      i_reset        => '0',
      i_spi_rd       => spi_rd_q,
      i_spi_wr       => spi_wr_q,
      i_spi_mosi_dat => spi_do_q,
      o_spi_miso_dat => spi_di,
      o_spi_sck      => spi_sck,
      o_spi_mosi     => spi_mosi,
      i_spi_miso     => spi_miso,
      o_spi_wait_n   => open
   );

   ------------------------------------------------------------
   -- AY / TURBOSOUND (Next)
   ------------------------------------------------------------

   -- TurboSound FM / ZXM-SoundCard write #FFFD = 1111 S F T C to select the
   -- chip: C = 1 chip 0, C = 0 chip 1 (S = SAA clock, F = FM, T = status
   -- read; not used here). The Next turbosound only takes 1xx111cc, so
   -- #F0-#F7 (#F6/#F7 = chip with the SAA running) would be lost: map every
   -- 1111xxxx address write to #FF / #FE.

   ts_di <= "1111111" & psg_di(0) when psg_addr_wr = '1' and psg_di(7 downto 4) = "1111" else psg_di;

   psg_mod : entity work.turbosound
   port map
   (
      clock_i           => i_CLK_28,
      clock_en_i        => i_CLK_PSG_EN,
      reset_i           => reset,
      aymode_i          => '1',            -- AY-3-8910
      turbosound_en_i   => not dis_ts,     -- #FFFD #FF/#FE selects the chip
      psg_reg_addr_i    => psg_addr_wr,
      psg_reg_wr_i      => psg_data_wr,
      psg_d_i           => ts_di,
      psg_d_o_reg_i     => '0',
      psg_d_o           => psg_do,
      port_a_i          => ay_pa_i,              -- the AY-UART: Rx in bit 7
      port_a_o          => ay_pa_o,              -- Tx in bit 3 (when R7 bit 6 = 1)
      port_a_oe         => ay_pa_oe,
      mono_mode_i       => (others => cfg_ks1(7)),   -- #E1 bit 7: mono
      stereo_mode_i     => cfg_ks1(6),               -- #E1 bit 6: ACB (0 = ABC)
      pcm_ay_L_o        => psg_L,
      pcm_ay_R_o        => psg_R
   );

   -- 12 bits reach the jack: AY at half scale + beeper + MIC + tape in
   -- + covox/soundrive (two 8-bit channels per side, x4)

   beep <= "00" & ear_out & '0' & '0' & mic_out & ear_in & "000000";   -- 1024 / 128 / 64

   process (i_CLK_28)
   begin
      if rising_edge(i_CLK_28) then
       if mgr = '1' then                                   -- silence in the manager: the chips run on
         audio_L <= (others => '0');
         audio_R <= (others => '0');
       else
         audio_L <= unsigned(std_logic_vector'("00" & (psg_L(11 downto 1) and (10 downto 0 => not dis_ay)))) + beep
                    + (("00" & (dac_a and (7 downto 0 => not dis_covox)) & "00") + ("00" & (dac_b and (7 downto 0 => not dis_covox)) & "00")
                    + unsigned(std_logic_vector'("000" & (saa_l and (7 downto 0 => not dis_saa)) & "00"))
                    + ("00" & (gs_l and (9 downto 0 => not dis_gs)) & "0"));
         audio_R <= unsigned(std_logic_vector'("00" & (psg_R(11 downto 1) and (10 downto 0 => not dis_ay)))) + beep
                    + (("00" & (dac_c and (7 downto 0 => not dis_covox)) & "00") + ("00" & (dac_d and (7 downto 0 => not dis_covox)) & "00")
                    + unsigned(std_logic_vector'("000" & (saa_r and (7 downto 0 => not dis_saa)) & "00"))
                    + ("00" & (gs_r and (9 downto 0 => not dis_gs)) & "0"));
       end if;
      end if;
   end process;

   o_AUDIO_L <= std_logic_vector(audio_L);
   o_AUDIO_R <= std_logic_vector(audio_R);
   o_AUDIO_EAR <= ear_out;
   o_AUDIO_MIC <= mic_out;
   o_AUDIO_HDMI_AUDIO_EN <= '1';
   o_AUDIO_SPEAKER_EN <= '1';
   o_AUDIO_SPEAKER_EXCL <= '0';
   o_AUDIO_PI_FE_EAR <= '0';
   o_AUDIO_ISSUE2_FE_MIC <= '0';

   ------------------------------------------------------------
   -- FUNCTION KEYS AND RESETS
   ------------------------------------------------------------

   process (i_CLK_28)
   begin
      if rising_edge(i_CLK_28) then
         fkey_d <= i_SPKEY_FUNCTION;
         if i_RESET = '1' then
            reset_hard <= '0';
            reset_soft <= '0';
         else
            reset_hard <= i_SPKEY_FUNCTION(1) and not fkey_d(1);   -- F1: back to the Next core
            reset_soft <= (i_SPKEY_FUNCTION(4) and not fkey_d(4))   -- F4: reset
                       or (i_SPKEY_FUNCTION(7) and not fkey_d(7))   -- F7: other mode, then reset
                       or (cfg_wr and cfg_wd(7) and bool2sl(cfg_idx = X"E0"))   -- #E0 bit 7: reset
                       or (cfg_apply and bool2sl(rtc_cfg(7 downto 0) = X"4B") and ((rtc_cfg(26) xor trdos_en) or (rtc_cfg(31) xor disk_off)));  -- saved mode
         end if;
         if cfg_wr = '1' and cfg_idx = X"E0" then
            trdos_en <= cfg_wd(0);
            disk_off <= cfg_wd(5);
         elsif cfg_apply = '1' and rtc_cfg(7 downto 0) = X"4B" then
            trdos_en <= rtc_cfg(26);
            disk_off <= rtc_cfg(31);
         end if;
         -- the mode is not reset (power-up: esxDOS), so the F7 reset starts in the new one
         if i_SPKEY_FUNCTION(7) = '1' and fkey_d(7) = '0' then
            trdos_en <= not trdos_en and not disk_off;   -- from OFF: esxDOS
            disk_off <= '0';
         end if;
         -- F6: 128K only (#7FFD bits 7:6 ignored, as #EFF7 bit 2) for 128K programs
         -- that write garbage there; no reset, takes effect at once
         if i_SPKEY_FUNCTION(6) = '1' and fkey_d(6) = '0' then
            mem128 <= not mem128;
         elsif mgr_m128_wr = '1' then
            mem128 <= cpu_do(1);
         elsif cfg_wr = '1' and cfg_idx = X"E0" then
            mem128 <= cfg_wd(1);
         elsif cfg_apply = '1' and rtc_cfg(7 downto 0) = X"4B" then
            mem128 <= rtc_cfg(27);
         end if;
      end if;
   end process;

   o_RESET_HARD <= reset_hard;
   o_RESET_SOFT <= reset_soft;
   o_RESET_PERIPHERAL <= '0';

   o_FLASH_BOOT <= '0';
   o_CORE_ID <= (others => '0');

   ------------------------------------------------------------
   -- CONSTANT OUTPUTS
   ------------------------------------------------------------

   -- CLK_CPU = 2x the cpu clock (7 / 14 / 28 MHz), used by the SPI master
   -- only: a byte is 16 CLK_CPU = 8 T at any speed (SCK 3.5 / 7 / 14 MHz)
   o_CPU_SPEED <= "01" when cpu_speed = "00" else "10" when cpu_speed = "01" else "11";
   o_CPU_CONTEND <= '0';
   o_CPU_CLK_LSB <= hc_ula(0);

   -- joysticks (#E3): 0 Kempston 1 (#1F), 1 Kempston 2 (#37), 2 Sinclair 1, 3 Sinclair 2,
   -- 4 Cursor, 5 KeyJoy 1, 6 KeyJoy 2 (keys from the map written through #E4 / #E5,
   -- the manager puts the chosen set into the port's half), 7 off.
   -- While the manager runs the sticks press almost no keys (MD pad type: only
   -- Y Z X MODE from the map): the manager reads them itself on #06EF.
   -- Keys come from the Next membrane_stick (types as nextreg #05); Kempston
   -- as an MD pad there: all 8 bits on the port, no keys.
   kemp1 <= (i_JOY_LEFT(7 downto 0) and (7 downto 0 => bool2sl(cfg_joy(2 downto 0) = "000")))
         or (i_JOY_RIGHT(7 downto 0) and (7 downto 0 => bool2sl(cfg_joy(6 downto 4) = "000")));
   kemp2 <= (i_JOY_LEFT(7 downto 0) and (7 downto 0 => bool2sl(cfg_joy(2 downto 0) = "001")))
         or (i_JOY_RIGHT(7 downto 0) and (7 downto 0 => bool2sl(cfg_joy(6 downto 4) = "001")));
   o_JOY_LEFT_TYPE <= "101" when mgr = '1' else joy_kind(cfg_joy(2 downto 0));
   o_JOY_RIGHT_TYPE <= "101" when mgr = '1' else joy_kind(cfg_joy(6 downto 4));

   process (i_CLK_28)
   begin
      if rising_edge(i_CLK_28) then
         kj_we <= cfg_wr and bool2sl(cfg_idx = X"E5");
      end if;
   end process;
   o_KEYMAP_ADDR <= "0000" & cfg_kja(4 downto 0);     -- bit 4 joystick 2, 3:0 button R L D U B C A START Y Z X MODE
   o_KEYMAP_DATA <= "00" & cfg_kjd(5 downto 0);       -- key: half-row 5:3 (0 = #FE .. 7 = #7F), bit 2:0 (7 = none)
   o_KEYMAP_WE <= '0';
   o_JOYMAP_WE <= kj_we;

   o_JOY_IO_MODE_EN <= '0';
   o_JOY_IO_MODE_PIN_7 <= '1';

   o_PS2_MODE <= '0';
   o_MOUSE_CONTROL <= "000";

   o_I2C_SCL_n <= i2c_scl and rtc_scl;
   o_I2C_SDA_n <= i2c_sda and rtc_sda;

   o_SPI_SS_FLASH_n <= '1';
   o_SPI_SS_SD1_n <= port_e7(1);
   o_SPI_SS_SD0_n <= port_e7(0) and zc_cs_n;
   o_SPI_SCK <= spi_sck;
   o_SPI_MOSI <= spi_mosi;

   ay_uart_on: if g_ay_uart generate
      ay_pa_i <= esp_rx & "1111111";
      o_UART0_TX <= esp_tx and (ay_pa_o(3) or not ay_pa_oe);   -- both idle high
   end generate;
   ay_uart_off: if not g_ay_uart generate
      ay_pa_i <= (others => '1');
      o_UART0_TX <= esp_tx;
   end generate;
   o_UART0_RTR_n <= '0';

   o_VIDEO_50_60 <= '0';
   o_VIDEO_SCANLINES <= "00";
   o_VIDEO_SCANDOUBLE <= '1';
   o_VIDEO_MODE <= std_logic_vector(g_video_def);
   o_MACHINE_TIMING <= "100";      -- Pentagon (hdmi_pll frame rate)
   o_HDMI_RESET <= '0';

   ------------------------------------------------------------
   -- EXPANSION BUS
   ------------------------------------------------------------
   -- The cards see every cycle of the program, none of the manager. A port of
   -- the core answers itself, all others are read from the bus; ROMCS replaces
   -- #0000-#3FFF. No bus masters (BUSRQ) and no interrupt vectors yet.
   -- In turbo only the cycles of the cards are stretched, to ~3.5 MHz length.

   dosx <= dos or ext_dos;

   expbus_on: if g_expbus generate

      process (i_CLK_28)
      begin
         if rising_edge(i_CLK_28) then
            if cpu_mreq_n = '1' and cpu_iorq_n = '1' then
               ext_en <= cfg_dev2(7);
               ext_cnt <= (others => '0');
            elsif ext_cnt(4) = '0' then
               ext_cnt <= ext_cnt + 1;
            end if;
            if cpu_m1_n = '0' and cpu_mreq_n = '0' and cpu_rd_n = '0' then
               ext_dos <= ext_rom;
            end if;
         end if;
      end process;

      ext_act <= ext_en and not mgr;
      ext_rom <= ext_act and i_BUS_ROMCS_n and not cpu_a(15) and not cpu_a(14);

      io_int <= sel_mgr or sel_wd or sel_fc3b or sel_fd3b or sel_fe or sel_fffd or sel_kemp or sel_kemp2 or sel_e3
                or spi_sel or sel_77 or sel_mouse or sel_103b or sel_113b or sel_ff3b or sel_bff7 or sel_gs or sel_uart;

      ext_wait_n <= '0' when ext_act = '1' and cpu_speed /= "00" and ext_cnt(4) = '0'
                             and ((cpu_iorq_n = '0' and cpu_m1_n = '1' and io_int = '0')
                                  or (cpu_mreq_n = '0' and cpu_rd_n = '0' and ext_rom = '1')) else '1';

      int_n <= cpu_int_n and (i_BUS_INT_n or not ext_act);

      o_BUS_ADDR   <= cpu_a;
      o_BUS_DO     <= cpu_do;
      o_BUS_MREQ_n <= cpu_mreq_n or not ext_act;
      o_BUS_IORQ_n <= cpu_iorq_n or not ext_act;
      o_BUS_RD_n   <= cpu_rd_n or not ext_act;
      o_BUS_WR_n   <= cpu_wr_n or not ext_act;
      o_BUS_M1_n   <= cpu_m1_n or not ext_act;
      o_BUS_RFSH_n <= cpu_rfsh_n or not ext_act;
      o_BUS_HALT_n <= cpu_halt_n or not ext_act;
      o_BUS_INT_n  <= cpu_int_n;
      o_BUS_EN     <= ext_en;

   end generate;

   expbus_off: if not g_expbus generate
      ext_dos <= '0';
      ext_act <= '0';
      ext_rom <= '0';
      ext_wait_n <= '1';
      int_n <= cpu_int_n;
      o_BUS_ADDR <= (others => '0');
      o_BUS_DO <= (others => '0');
      o_BUS_MREQ_n <= '1';
      o_BUS_IORQ_n <= '1';
      o_BUS_RD_n <= '1';
      o_BUS_WR_n <= '1';
      o_BUS_M1_n <= '1';
      o_BUS_INT_n <= '1';
      o_BUS_HALT_n <= '1';
      o_BUS_RFSH_n <= '1';
      o_BUS_EN <= '0';
   end generate;

   o_BUS_BUSAK_n <= '1';
   o_BUS_IEO <= '1';
   o_BUS_P3_MTR_n <= '1';
   o_BUS_P3_DRD_n <= '1';
   o_BUS_P3_DWR_n <= '1';
   o_BUS_CLKEN <= '0';
   o_BUS_NMI_DEBOUNCE_DISABLE <= '0';

   o_ESP_GPIO_0 <= '1';
   o_ESP_GPIO_0_EN <= '0';

   -- the same UART for the ESP: data "00" (read pops), status / Tx "11"
   esp_reg <= "11" when esp_wr = '1' or cfg_idx = X"C7" else "00";

   process (i_CLK_28)
   begin
      if rising_edge(i_CLK_28) then
         esp_rx <= i_UART0_RX;
      end if;
   end process;

   esp_uart_mod : entity work.pi_uart
   port map (
      i_CLK    => i_CLK_28,
      i_reset  => reset,
      i_rd     => esp_rd,
      i_wr     => esp_wr,
      i_reg    => esp_reg,
      i_di     => cfg_wd,
      o_do     => esp_do,
      i_rx     => esp_rx,
      o_tx     => esp_tx
   );

   pi_uart_mod : entity work.pi_uart
   port map (
      i_CLK    => i_CLK_28,
      i_reset  => reset,
      i_rd     => uart_rd,
      i_wr     => uart_wr,
      i_reg    => uart_reg,
      i_di     => cpu_do,
      o_do     => uart_do,
      i_rx     => i_GPIO(14),
      o_tx     => uart_tx
   );

   -- WD1793 and its track buffer for the Pi (SPI0: GPIO 7 CE1, 9 MISO, 10 MOSI, 11 SCLK)

   fdc_mod : entity work.fdc_wd
   port map (
      i_CLK       => i_CLK_28,
      i_reset     => reset,
      i_wr        => fdc_wr,
      i_rd        => fdc_rd,
      i_reg       => fdc_reg,
      i_di        => cpu_do,
      i_reg_rd    => fdc_reg_rd,
      o_do        => fdc_do,
      i_pi_req    => pis_req,
      i_pi_we     => pis_we,
      i_pi_addr   => pis_addr,
      i_pi_wd     => pis_wd,
      o_pi_rd     => pis_rd,
      o_pi_ack    => pis_ack,
      i_pi_inval  => pis_inval,
      i_pi_load   => pis_load,
      i_pi_drive  => pis_drive,
      i_pi_cyl    => pis_cyl,
      i_pi_len    => pis_len,
      i_pi_len1   => pis_len1,
      i_pi_len1_set => pis_len1_set,
      i_pi_disks  => pis_disks,
      i_pi_wp     => pis_wp,
      i_pi_clean  => pis_clean,
      o_need      => fdc_need,
      o_drive     => fdc_drive,
      o_cyl       => fdc_cyl,
      o_buf_valid => fdc_valid,
      o_buf_drive => fdc_buf_drive,
      o_buf_cyl   => fdc_buf_cyl,
      o_dirty     => fdc_dirty,
      o_busy      => fdc_busy
   );

   pi_spi_mod : entity work.pi_spi
   port map (
      i_CLK       => i_CLK_28,
      i_reset     => '0',                     -- disks stay inserted over a reset
      i_cs_n      => i_GPIO(7),
      i_sclk      => i_GPIO(11),
      i_mosi      => i_GPIO(10),
      o_miso      => pis_miso,
      o_miso_en   => pis_miso_en,
      o_req       => pis_req,
      o_we        => pis_we,
      o_addr      => pis_addr,
      o_wd        => pis_wd,
      i_rd        => pis_rd,
      i_ack       => pis_ack,
      o_inval     => pis_inval,
      o_load      => pis_load,
      o_drive     => pis_drive,
      o_cyl       => pis_cyl,
      o_len       => pis_len,
      o_len1      => pis_len1,
      o_len1_set  => pis_len1_set,
      o_disks     => pis_disks,
      o_wp        => pis_wp,
      o_clean     => pis_clean,
      i_need      => fdc_need,
      i_valid     => fdc_valid,
      i_dirty     => fdc_dirty,
      i_busy      => fdc_busy,
      i_drive     => fdc_drive,
      i_cyl       => fdc_cyl,
      i_buf_drive => fdc_buf_drive,
      i_buf_cyl   => fdc_buf_cyl
   );

   o_GPIO <= (15 => uart_tx, 9 => pis_miso, others => '0');
   o_GPIO_EN <= (15 => '1', 9 => pis_miso_en, others => '0');

   o_XDNA_LOAD <= '0';
   o_XDNA_SHIFT <= '0';
   o_XADC_RESET <= '0';
   o_XADC_DEN <= '0';
   o_XADC_DADDR <= (others => '0');
   o_XADC_DWE <= '0';
   o_XADC_DI <= (others => '0');
   o_XADC_CONVST <= '0';
   o_XADC_CONTROL <= '0';

end architecture;
