--
-- next-KS1-core : stage-0 "machine" for the KS1 board shell
--
-- Purpose: prove the whole chain (ISE build -> core.bit -> Next "Cores"
-- menu -> flash slot -> boot -> SRAM resource loading -> video/audio/keys
-- -> return to the Next core) before any real machine is ported.
--
-- What it does:
--   * Pentagon video timing (zxula_timing from the Next core, 71680 T/frame)
--   * shows a 6912-byte ZX screen that the Next firmware has loaded into
--     SRAM with  "resource=screen.scr,<g_screen_page>"  in core.cfg
--     (without it you see whatever is in SRAM: noise = SRAM path works)
--   * border blue; red while any key is held (membrane or PS/2)
--   * ~430 Hz tone on jack/HDMI/speaker while any key is held
--   * F1 = hard reset = reboot into the ZX Spectrum Next core (slot 1)
--   * F4 = soft reset (no visible effect, wiring test only)
--
-- The entity below MUST keep exactly the port list of entity zxnext
-- (ref/ZX_Spectrum_Next_FPGA/cores/zxnext/src/zxnext.vhd); only extra
-- generics with defaults may be added. tools/check_machine_ports.py
-- verifies this.
--
-- License: GPLv3 (links against GPLv3 Next modules).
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
      g_timing             : std_logic_vector(2 downto 0) := "100";   -- 1XX = pentagon, 010 = 128K, 011 = +3, else 48K
      g_screen_page        : natural range 0 to 127 := 10             -- 16K SRAM page holding the test screen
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

architecture testpattern of machine is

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
   signal wait_cnt         : unsigned(1 downto 0) := (others => '0');
   signal ram_b_addr       : std_logic_vector(20 downto 0) := (others => '0');
   signal ram_b_req_t      : std_logic := '0';
   signal bmp_next         : std_logic_vector(7 downto 0) := (others => '0');
   signal attr_next        : std_logic_vector(7 downto 0) := (others => '0');

   constant c_page         : std_logic_vector(6 downto 0) := std_logic_vector(to_unsigned(g_screen_page, 7));

   -- keys, resets, audio (CLK_28)

   signal any_key          : std_logic;
   signal fkey_d           : std_logic_vector(10 downto 1) := (others => '0');
   signal reset_hard       : std_logic := '0';
   signal reset_soft       : std_logic := '0';
   signal tone_cnt         : unsigned(15 downto 0) := (others => '0');
   signal tone             : std_logic := '0';

begin

   ------------------------------------------------------------
   -- VIDEO TIMING (Next zxula_timing, Pentagon by default)
   ------------------------------------------------------------

   timing_mod : entity work.zxula_timing
   port map
   (
      i_CLK_28           => i_CLK_28,
      i_50_60            => '0',
      i_timing           => g_timing,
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
      i_inten_ula_n      => '1',
      i_inten_line       => '0',
      i_int_line         => (others => '0'),
      o_int_ula          => open,
      o_int_line         => open
   );

   ------------------------------------------------------------
   -- PIXEL STAGE (CLK_7)
   ------------------------------------------------------------

   -- at the start of every 8-pixel cell load the bytes fetched during the
   -- previous cell and ask for the bytes of the next cell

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

         pix_v := sh_v(7) xor (at_v(7) and flash_cnt(4));
         paper_v := (phc(8) = '0') and (vc_ula(8) = '0') and (vc_ula(7 downto 6) /= "11");

         if paper_v then
            if pix_v = '1' then
               rgb_7 <= zx_rgb(at_v(2 downto 0), at_v(6));
            else
               rgb_7 <= zx_rgb(at_v(5 downto 3), at_v(6));
            end if;
         elsif any_key = '1' then
            rgb_7 <= zx_rgb("010", '0');   -- red border while a key is held
         else
            rgb_7 <= zx_rgb("001", '0');   -- blue border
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

   -- Port B latency (ks1_top): request seen at edge 1, data registered at
   -- edge 2, so it is valid when wait_cnt reaches 3. Two fetches take
   -- ~10 CLK_28 cycles; one cell lasts 32.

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
                  ram_b_addr <= c_page & '0' & std_logic_vector(fetch_y(7 downto 6)) & std_logic_vector(fetch_y(2 downto 0))
                                & std_logic_vector(fetch_y(5 downto 3)) & std_logic_vector(fetch_col);
                  ram_b_req_t <= not ram_b_req_t;
                  wait_cnt <= (others => '0');
                  fstate <= F_BMP_WAIT;
               end if;

            when F_BMP_WAIT =>
               if wait_cnt = 3 then
                  bmp_next <= i_RAM_B_DI;
                  -- attribute: 0x1800 + (Y/8)*32 + X
                  ram_b_addr <= c_page & "0110" & std_logic_vector(fetch_y(7 downto 3)) & std_logic_vector(fetch_col);
                  ram_b_req_t <= not ram_b_req_t;
                  wait_cnt <= (others => '0');
                  fstate <= F_ATTR_WAIT;
               else
                  wait_cnt <= wait_cnt + 1;
               end if;

            when F_ATTR_WAIT =>
               if wait_cnt = 3 then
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

   -- port A unused in stage 0

   o_RAM_A_ADDR_21 <= '0';
   o_RAM_A_ADDR <= (others => '0');
   o_RAM_A_REQ <= '0';
   o_RAM_A_RD_n <= '1';
   o_RAM_A_DO <= (others => '0');

   ------------------------------------------------------------
   -- KEYS, RESETS, AUDIO (CLK_28)
   ------------------------------------------------------------

   o_KBD_ROW <= (others => '0');   -- select all rows: any key shows up
   o_KBD_CANCEL <= '0';

   any_key <= '1' when i_KBD_COL /= "11111" or i_KBD_EXTENDED_KEYS /= X"0000" else '0';

   process (i_CLK_28)
   begin
      if rising_edge(i_CLK_28) then
         fkey_d <= i_SPKEY_FUNCTION;
         if i_RESET = '1' then
            reset_hard <= '0';
            reset_soft <= '0';
         else
            reset_hard <= i_SPKEY_FUNCTION(1) and not fkey_d(1);   -- F1
            reset_soft <= i_SPKEY_FUNCTION(4) and not fkey_d(4);   -- F4
         end if;
         tone_cnt <= tone_cnt + 1;
         tone <= tone_cnt(15) and any_key;   -- 28 MHz / 65536 = ~430 Hz
      end if;
   end process;

   o_RESET_HARD <= reset_hard;   -- ks1_top: hard reset => flashboot into the Next core (slot 1)
   o_RESET_SOFT <= reset_soft;
   o_RESET_PERIPHERAL <= '0';

   o_FLASH_BOOT <= '0';
   o_CORE_ID <= (others => '0');

   o_AUDIO_HDMI_AUDIO_EN <= '1';
   o_AUDIO_SPEAKER_EN <= '1';
   o_AUDIO_SPEAKER_EXCL <= '0';
   o_AUDIO_PI_FE_EAR <= '0';
   o_AUDIO_ISSUE2_FE_MIC <= '0';
   o_AUDIO_MIC <= '0';
   o_AUDIO_EAR <= tone;
   o_AUDIO_L <= ("00" & tone & "0000000000");
   o_AUDIO_R <= ("00" & tone & "0000000000");

   ------------------------------------------------------------
   -- CONSTANT OUTPUTS
   ------------------------------------------------------------

   o_CPU_SPEED <= "00";
   o_CPU_CONTEND <= '0';
   o_CPU_CLK_LSB <= hc_ula(0);

   o_KEYMAP_ADDR <= (others => '0');
   o_KEYMAP_DATA <= (others => '0');
   o_KEYMAP_WE <= '0';
   o_JOYMAP_WE <= '0';

   o_JOY_IO_MODE_EN <= '0';
   o_JOY_IO_MODE_PIN_7 <= '1';
   o_JOY_LEFT_TYPE <= "000";
   o_JOY_RIGHT_TYPE <= "000";

   o_PS2_MODE <= '0';              -- PS/2 port = keyboard
   o_MOUSE_CONTROL <= "000";

   o_I2C_SCL_n <= '1';
   o_I2C_SDA_n <= '1';

   o_SPI_SS_FLASH_n <= '1';
   o_SPI_SS_SD1_n <= '1';
   o_SPI_SS_SD0_n <= '1';
   o_SPI_SCK <= '0';
   o_SPI_MOSI <= '1';

   o_UART0_TX <= '1';
   o_UART0_RTR_n <= '0';

   o_VIDEO_50_60 <= '0';
   o_VIDEO_SCANLINES <= "00";
   o_VIDEO_SCANDOUBLE <= '1';
   o_VIDEO_MODE <= std_logic_vector(g_video_def);
   o_MACHINE_TIMING <= g_timing;
   o_HDMI_RESET <= '0';

   o_BUS_ADDR <= (others => '0');
   o_BUS_DO <= (others => '0');
   o_BUS_MREQ_n <= '1';
   o_BUS_IORQ_n <= '1';
   o_BUS_RD_n <= '1';
   o_BUS_WR_n <= '1';
   o_BUS_M1_n <= '1';
   o_BUS_INT_n <= '1';
   o_BUS_BUSAK_n <= '1';
   o_BUS_HALT_n <= '1';
   o_BUS_RFSH_n <= '1';
   o_BUS_IEO <= '1';
   o_BUS_P3_MTR_n <= '1';
   o_BUS_P3_DRD_n <= '1';
   o_BUS_P3_DWR_n <= '1';
   o_BUS_EN <= '0';                -- expansion bus off
   o_BUS_CLKEN <= '0';
   o_BUS_NMI_DEBOUNCE_DISABLE <= '0';

   o_ESP_GPIO_0 <= '1';
   o_ESP_GPIO_0_EN <= '0';

   o_GPIO <= (others => '0');
   o_GPIO_EN <= (others => '0');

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
