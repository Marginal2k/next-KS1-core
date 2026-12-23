--
-- The image manager ROM (tools/mgr/mgr.asm) alone on a T80, with
-- the ports machine_pentagon gives it, the Z-Controller SPI (Next spi_master,
-- registered SCK / MOSI / MISO as on the board) and the SD card model with a
-- FAT32 image (tools/make_fat32_image.py). Much faster than the whole machine.
-- The cpu runs at 7 MHz (the core runs the manager at 7 MHz), SPI SCK 7 MHz.
--
-- * page 0 (#0000) mgr.rom, #4000..#BFFF RAM, #C000 RAM or the #05EF window:
--   page 3 = 48K ROM (font, from pentagon.rom), 19 20 22 23 = list pages
-- * NMI after reset; keys pressed from the script below
-- * screen (#4000, 6912 bytes) dumped to g_dir/scrN.scr at the dump times;
--   the text the manager writes to the Pi UART (#133B) is reported at the end
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_mgr is
   generic
   (
      g_mgr_file : string := "build/mgr.rom";
      g_font_file : string := "build/font6.bin";
      g_rom_file : string := "rom/pentagon.rom";
      g_sd_image : string := "build/sim-mgr/card.img";
      g_dir      : string := "build/sim-mgr";
      g_end_ms   : natural := 2900;
      g_script   : natural := 0;          -- 0 = the whole test, 1 = into GAMES only, 2 = settings, 3 = menu / KeyJoy / settings, 4 = README shots, 5 = ks1.cfg, 6 = the menu's drives, 7 = the clock, 8 = settings scrolling, 9 = WiFi (ESP model)
      -- M1 fetches of these addresses are reported with the time (labels from build/mgr.sym)
      g_p0, g_p1, g_p2, g_p3, g_p4, g_p5, g_p6, g_p7 : natural := 0
   );
end entity;

architecture sim of tb_mgr is

   constant c_period : time := 71 ns;        -- 14 MHz: T80 with both CEN = 1 runs at 7 MHz, as the manager in the core

   signal clk     : std_logic := '0';
   signal reset_n : std_logic := '0';
   signal nmi_n   : std_logic := '1';
   signal m1_n, mreq_n, iorq_n, rd_n, wr_n : std_logic;
   signal a       : std_logic_vector(15 downto 0);
   signal di, do  : std_logic_vector(7 downto 0);

   signal win     : std_logic_vector(7 downto 0) := (others => '0');
   signal zc_cs_n : std_logic := '1';
   signal spi_rd, spi_wr : std_logic := '0';
   signal spi_dout : std_logic_vector(7 downto 0) := (others => '1');
   signal spi_di  : std_logic_vector(7 downto 0);
   signal sck, mosi, sck_q, mosi_q, miso, miso_q : std_logic := '1';
   signal io_d    : std_logic := '1';
   signal cidx    : natural range 0 to 255 := 0;
   -- the Pi: after each CR sent, the answer of trdosd (STX text ETX)
   -- (a short one: the key scripts count on its time; a 7 line answer with a line
   -- longer than a row was checked by hand for the scrolling of rows 17..21)
   constant c_answer : string := character'val(2) & "A: OK" & character'val(13) & character'val(10) & character'val(3);
   signal rx_n    : natural := 0;            -- answer bytes still to come
   signal rx_b    : std_logic_vector(7 downto 0) := X"FF";

   -- the ESP on the ZX-Uno UART (#C6 data, #C7 status): answers to the AT
   -- commands of tools/mgr/wifi.asm, at once, no echo
   constant CRLF : string := character'val(13) & character'val(10);
   constant Q : character := '"';
   function esp_answer (c : string; joined : boolean) return string is
      function pre (p : string) return boolean is
      begin
         return c'length >= p'length and c(c'left to c'left + p'length - 1) = p;
      end function;
   begin
      if c = "ATE0" or c = "AT" or pre("AT+CWMODE_CUR=") or pre("AT+CWLAPOPT=") then
         return CRLF & "OK" & CRLF;
      elsif c = "AT+CWJAP?" then
         if joined then
            return "+CWJAP:" & Q & "HomeNet_5" & Q & "," & Q & "e4:8d:8c:11:22:33" & Q & ",6,-61" & CRLF & CRLF & "OK" & CRLF;
         end if;
         return "No AP" & CRLF & CRLF & "OK" & CRLF;
      elsif c = "AT+CIFSR" then
         return "+CIFSR:STAIP," & Q & "192.168.1.45" & Q & CRLF & "+CIFSR:STAMAC," & Q & "5c:cf:7f:12:34:56" & Q & CRLF & CRLF & "OK" & CRLF;
      elsif c = "AT+CWLAP" then
         return "+CWLAP:(3," & Q & "HomeNet_5" & Q & ",-48)" & CRLF & "+CWLAP:(4," & Q & "TP-LINK_7A21" & Q & ",-71)" & CRLF &
                "+CWLAP:(0," & Q & "Cafe Free" & Q & ",-67)" & CRLF & "+CWLAP:(3," & Q & "Keenetic-0815" & Q & ",-84)" & CRLF & CRLF & "OK" & CRLF;
      elsif pre("AT+CWJAP_DEF=") then
         if c = "AT+CWJAP_DEF=" & Q & "TP-LINK_7A21" & Q & "," & Q & "kS1!" & Q then
            return "WIFI DISCONNECT" & CRLF & "WIFI CONNECTED" & CRLF & "WIFI GOT IP" & CRLF & CRLF & "OK" & CRLF;
         end if;
         return "+CWJAP:1" & CRLF & CRLF & "FAIL" & CRLF;
      elsif c = "AT+CWQAP" then
         return CRLF & "OK" & CRLF & "WIFI DISCONNECT" & CRLF;
      elsif c = "AT+GMR" then
         return "AT version:1.2.0.0(Jul  1 2016 20:04:45)" & CRLF & "SDK version:1.5.4.1(39cb9a32)" & CRLF &
                "compile time:Aug 10 2016 14:29:16" & CRLF & "OK" & CRLF;
      end if;
      return CRLF & "ERROR" & CRLF;
   end function;
   signal esp_joined : boolean := true;

   type cregs_t is array (0 to 255) of std_logic_vector(7 downto 0);
   signal cregs   : cregs_t := (16#E3# => X"30", others => (others => '0'));   -- #E3 as the core after power-up

   -- Gluk CMOS (#EFF7 bit 7, #DFF7 address, #BFF7 data): 09.12.26 14:35:00, BCD
   signal eff7    : std_logic_vector(7 downto 0) := (others => '0');
   signal cmos_a  : natural range 0 to 255 := 0;
   type cmos_t is array (0 to 63) of std_logic_vector(7 downto 0);
   signal cmos    : cmos_t := (16#00# => X"00", 16#02# => X"35", 16#04# => X"14", 16#06# => X"04",
                               16#07# => X"09", 16#08# => X"12", 16#09# => X"26", 16#0A# => X"26",
                               16#0B# => X"02", 16#0D# => X"80", others => (others => '0'));

   type kb_t is array (0 to 7) of std_logic_vector(4 downto 0);
   signal kb      : kb_t := (others => (others => '0'));     -- 1 = pressed

   type mem_t is array (natural range <>) of natural range 0 to 255;
   shared variable mem : mem_t(0 to 65536 + 8 * 16384 - 1) := (others => 0);
   signal boot_call : std_logic := '0';      -- #07EF bit 0 = 0: the power-up call

   -- key script: from ms, for ms, row (0 = #FE .. 7 = #7F), bit
   type key_t is record t, d, row, bit_n : natural; end record;
   type keys_t is array (natural range <>) of key_t;
   constant ENT : natural := 6;
   constant c_keys : keys_t := (
      (100, 40, 6, 0),       -- ENTER: the browser (item 0)
      (350, 40, 4, 0),       -- 0 (joystick fire): into GAMES
      (700, 30, 1, 0),       -- A A A: down to "Game 02"
      (760, 30, 1, 0),
      (820, 30, 1, 0),
      (880, 30, 5, 0),       -- P: page down
      (960, 30, 5, 1),       -- O: page up
      (1150, 40, 6, 0),      -- ENTER: take it (drive A)
      (1800, 40, 6, 0),      -- ENTER: past "Any key"
      (1900, 40, 7, 0),      -- SPACE: the browser again
      (2250, 60, 7, 1),      -- SS + C: the same image into drive C
      (2260, 40, 0, 3)
   );
   constant c_keys1 : keys_t := (
      (150, 40, 6, 0),       -- ENTER: the browser
      (450, 40, 6, 0),       -- ENTER: into GAMES
      (900, 30, 5, 0),       -- P P: pages down (the scroll bar)
      (1150, 30, 5, 0)
   );
   constant c_keys2 : keys_t := (
      (150, 40, 1, 1),       -- S: settings
      (250, 30, 1, 0),       -- A A A: to "AY"
      (300, 30, 1, 0),
      (350, 30, 1, 0),
      (400, 40, 6, 0),       -- ENTER: AY off
      (500, 40, 1, 1),       -- S: save
      (600, 40, 0, 4),       -- V: Covox off (hot key)
      (800, 40, 1, 3),       -- F: defaults
      (1100, 40, 7, 4)       -- B: back to the main menu
   );
   -- 3: the main menu, KeyJoy, settings (screens before each key: kN.scr)
   constant c_keys3 : keys_t := (
      (100, 40, 3, 0),       -- 1: Joy 1 -> Kempston 2
      (160, 40, 6, 2),       -- K: KeyJoy page
      (260, 40, 6, 0),       -- ENTER: set the key of Right
      (340, 40, 0, 2),       -- X: Right = X
      (420, 40, 3, 1),       -- 2: KeyJoy set 2
      (500, 40, 7, 4),       -- B: back
      (580, 40, 0, 3),       -- C: CPU 7 MHz
      (660, 40, 1, 1),       -- S: settings
      (780, 40, 5, 4),       -- Y: AY off
      (860, 40, 1, 1),       -- S: save
      (940, 40, 7, 4)        -- B: back
   );
   constant c_keys10 : keys_t := (   -- the mode in the menu: TR-DOS, OFF, esxDOS
      (200, 60, 5, 1),       -- O
      (330, 60, 5, 1),       -- O
      (460, 60, 5, 1)        -- O
   );
   constant c_keys11 : keys_t := (   -- Settings: the mode at power-up, then the expansion bus
      (200, 40, 1, 1),       -- S: settings
      (360, 60, 6, 0),       -- ENTER: TR-DOS
      (490, 60, 6, 0),       -- ENTER: OFF
      (620, 60, 0, 2)        -- X: the expansion bus on
   );
   constant c_keys4 : keys_t := (    -- README screenshots (SHOWCASE=1 card) and joystick rules
      (200, 40, 7, 0),       -- SPACE: the browser
      (500, 40, 6, 0),       -- ENTER: into GAMES
      (800, 30, 1, 0),       -- A A A
      (860, 30, 1, 0),
      (920, 30, 1, 0),
      (1000, 40, 6, 0),      -- ENTER: drive A
      (1450, 40, 6, 0),      -- ENTER: past "Any key"
      (1600, 40, 0, 3),      -- C: 7 MHz
      (1720, 40, 3, 1),      -- 2: Joy 2 Sinclair 2 -> Cursor
      (1840, 40, 3, 0),      -- 1: Joy 1 Kempston 1 -> Kempston 2
      (1960, 40, 3, 0),      -- 1: -> KeyJoy 1 (Sinclair 1, 2 and Cursor clash with Cursor)
      (2080, 40, 6, 2),      -- K: KeyJoy, set 1
      (2240, 40, 3, 1),      -- 2: set 2
      (2340, 40, 7, 4),      -- B: back
      (2460, 40, 1, 1)       -- S: settings
   );
   constant c_keys5 : keys_t := (    -- ks1.cfg (Dark, our font): power-up call, then M1: KeyJoy page, S
      (200, 40, 6, 2),       -- K: KeyJoy (set 1 from the file)
      (400, 40, 1, 1),       -- S: save ks1.cfg
      (600, 40, 7, 4),       -- B: back
      (800, 40, 1, 1),       -- S: settings
      (1000, 40, 6, 4),      -- H: theme Classic
      (1200, 40, 7, 3),      -- N: font Rebound
      (1400, 40, 1, 1),      -- S: save (DS1307 and ks1.cfg)
      (1700, 40, 7, 4),      -- B: back
      (1900, 40, 7, 0)       -- SPACE: the browser
   );
   constant c_keys7 : keys_t := (    -- the clock: the title, Settings, its page (keys apart: the title looks between)
      (300, 40, 1, 1),       -- S: settings (the Clock item)
      (500, 40, 6, 2),       -- K: the clock page
      (700, 30, 5, 0),       -- P P: day 11
      (1000, 30, 5, 0),
      (1300, 30, 1, 0),      -- A A: year
      (1360, 30, 1, 0),
      (1600, 30, 5, 0),      -- P: 2027
      (1900, 30, 1, 0),      -- A: hours
      (2200, 30, 5, 1),      -- O: 13
      (2500, 40, 6, 0),      -- ENTER: set
      (2750, 40, 7, 4),      -- B: Settings
      (2950, 40, 7, 4)       -- B: the menu
   );
   constant c_keys9 : keys_t := (    -- WiFi: the page, networks, a password "kS1!", joining, diagnostics
      (300, 40, 2, 1),       -- W: the WiFi page
      (600, 40, 7, 3),       -- N: networks
      (900, 30, 1, 0),       -- A: TP-LINK_7A21
      (1150, 40, 6, 0),      -- ENTER: its password
      (1400, 30, 6, 2),      -- K: k
      (1600, 80, 0, 0),      -- CS + S: S
      (1620, 30, 1, 1),
      (1850, 30, 3, 0),      -- 1
      (2050, 80, 7, 1),      -- SS + 1: !
      (2070, 30, 3, 0),
      (2300, 40, 6, 0),      -- ENTER: join
      (2600, 40, 7, 0),      -- SPACE: any key, the page again
      (2900, 40, 1, 4),      -- G: diagnostics
      (3200, 40, 7, 4),      -- B: the page
      (3450, 40, 7, 4)       -- B: the menu
   );
   constant c_keys8 : keys_t := (    -- Settings: the list scrolls, O / P groups
      (200, 40, 1, 1),       -- S: settings
      (450, 30, 1, 0),       -- A x 13: down to SD Z-Controller, the list scrolls
      (560, 30, 1, 0),
      (670, 30, 1, 0),
      (780, 30, 1, 0),
      (890, 30, 1, 0),
      (1000, 30, 1, 0),
      (1110, 30, 1, 0),
      (1220, 30, 1, 0),
      (1330, 30, 1, 0),
      (1440, 30, 1, 0),
      (1550, 30, 1, 0),
      (1660, 30, 1, 0),
      (1770, 30, 1, 0),
      (1980, 30, 5, 0),       -- P: the next group (Manager)
      (2230, 30, 5, 1),       -- O: the first item of the group before (SD card)
      (2480, 30, 5, 1),       -- O: Video and input
      (2730, 30, 2, 0)        -- Q: up
   );
   constant c_keys6 : keys_t := (    -- the drives of the main menu: ENTER, SS + C, DEL
      (200, 40, 6, 0),       -- ENTER: the browser for drive A (the cursor starts there)
      (500, 30, 1, 0),       -- A A: Mortal Kombat.fdi
      (560, 30, 1, 0),
      (700, 40, 6, 0),       -- ENTER: into drive A
      (1150, 40, 6, 0),      -- ENTER: past "Any key"
      (1300, 60, 7, 1),      -- SS + C: the browser for drive C
      (1310, 40, 0, 3),
      (1600, 30, 1, 0),      -- A: POP.udi (the browser keeps its place)
      (1800, 40, 6, 0),      -- ENTER: into drive C
      (2250, 40, 6, 0),      -- ENTER: past "Any key"
      (2600, 60, 0, 0),      -- CS + 0 = DEL: drive C (the cursor stays there) empty
      (2610, 40, 4, 0),
      (3050, 40, 6, 0)       -- ENTER: past "Any key"
   );
   type dumps_t is array (natural range <>) of natural;
   constant c_dumps : dumps_t := (0 => 120);
   type prof_t is array (0 to 7) of natural;
   constant c_prof : prof_t := (g_p0, g_p1, g_p2, g_p3, g_p4, g_p5, g_p6, g_p7);

   function win_slot (w : std_logic_vector(7 downto 0)) return natural is
   begin
      case to_integer(unsigned(w(6 downto 0))) is
         when 3  => return 0;
         when 19 => return 1;
         when 20 => return 2;
         when 22 => return 3;
         when 23 => return 4;
         when 24 => return 6;                -- ks1.cfg (resource)
         when 25 => return 7;                -- font6.bin (resource)
         when others => return 5;
      end case;
   end function;

   function maddr (ad : std_logic_vector(15 downto 0); w : std_logic_vector(7 downto 0)) return natural is
      variable n : natural := to_integer(unsigned(ad));
   begin
      if n >= 16#C000# and w(7) = '1' then
         return 65536 + win_slot(w) * 16384 + n - 16#C000#;
      end if;
      return n;
   end function;

   function now_ms return natural is
   begin
      return now / 1 ms;
   end function;

begin

   clk <= not clk after c_period / 2;

   cpu : entity work.T80pa
   generic map (Mode => 0)
   port map
   (
      RESET_n => reset_n, CLK => clk, CEN_p => '1', CEN_n => '1', WAIT_n => '1',
      INT_n => '1', NMI_n => nmi_n, BUSRQ_n => '1', M1_n => m1_n, MREQ_n => mreq_n,
      IORQ_n => iorq_n, RD_n => rd_n, WR_n => wr_n, RFSH_n => open, HALT_n => open,
      BUSAK_n => open, OUT0 => '0', A => a, DI => di, DO => do, R800_mode => '0',
      REG => open, DIRSet => '0', DIR => (others => '0')
   );

   spi : entity work.spi_master
   port map
   (
      i_CLK => clk, i_reset => not reset_n, i_spi_rd => spi_rd, i_spi_wr => spi_wr,
      i_spi_mosi_dat => spi_dout, o_spi_miso_dat => spi_di, o_spi_sck => sck,
      o_spi_mosi => mosi, i_spi_miso => miso_q, o_spi_wait_n => open
   );

   card : entity work.sd_card_spi
   generic map (g_image => g_sd_image, g_verbose => false)
   port map (cs_n => zc_cs_n, sck => sck_q, mosi => mosi_q, miso => miso);

   process (clk)
   begin
      if rising_edge(clk) then
         sck_q <= sck;
         mosi_q <= mosi;
         miso_q <= miso;
      end if;
   end process;

   -- memory, ports
   process (clk)
      variable n : natural;
      variable lo : std_logic_vector(7 downto 0);
      variable r : std_logic_vector(7 downto 0);
      variable act : std_logic;
      variable ecmd : string(1 to 200);
      variable ecl  : natural := 0;
      variable eout : string(1 to 1000);
      variable eon, eop : natural := 0;    -- answer length, bytes taken
      procedure esp_put (s : string) is
      begin
         if eop >= eon then eon := 0; eop := 0; end if;
         eout(eon + 1 to eon + s'length) := s;
         eon := eon + s'length;
      end procedure;
   begin
      if rising_edge(clk) then
         spi_rd <= '0';
         spi_wr <= '0';
         lo := a(7 downto 0);
         if mreq_n = '0' and m1_n = '0' and rd_n = '0' and io_d = '1' then
            for k in c_prof'range loop
               if c_prof(k) /= 0 and to_integer(unsigned(a)) = c_prof(k) then
                  report "at " & integer'image(c_prof(k)) & ": " & time'image(now);
               end if;
            end loop;
         end if;
         if mreq_n = '0' then
            n := maddr(a, win);
            if wr_n = '0' and n >= 16#4000# then
               mem(n) := to_integer(unsigned(do));
            end if;
            di <= std_logic_vector(to_unsigned(mem(n), 8));
         elsif iorq_n = '0' and m1_n = '1' then
            act := io_d;                     -- first cycle of the access
            if rd_n = '0' then
               r := X"FF";
               if lo = X"EF" and a(15 downto 11) = "00000" then
                  case a(10 downto 8) is
                     when "000" => r := X"4D";
                     when "011" => r := X"07";
                     when "100" => r := X"00";
                     when "101" => r := win;
                     when "111" => r := "1111111" & not boot_call;
                     when others => r := X"00";
                  end case;
               elsif lo = X"FE" then
                  r := "111" & "11111";
                  for k in 0 to 7 loop
                     if a(8 + k) = '0' then
                        r(4 downto 0) := r(4 downto 0) and not kb(k);
                     end if;
                  end loop;
               elsif lo = X"57" then
                  r := spi_di;
                  if act = '1' then spi_rd <= '1'; end if;
               elsif a = X"133B" then
                  r := X"00";                -- transmitter free; bit 0: a byte from the Pi
                  if rx_n /= 0 then r := X"01"; end if;
               elsif a = X"143B" then
                  -- the byte is taken in the first cycle and held to the end of the
                  -- access: the CPU samples the bus late
                  if act = '1' then
                     r := X"FF";
                     if rx_n /= 0 then
                        r := std_logic_vector(to_unsigned(character'pos(c_answer(c_answer'length - rx_n + 1)), 8));
                        rx_n <= rx_n - 1;
                     end if;
                     rx_b <= r;
                  else
                     r := rx_b;
                  end if;
               elsif a = X"BFF7" and eff7(7) = '1' then
                  r := X"FF";
                  if cmos_a < 64 then r := cmos(cmos_a); end if;
               elsif a = X"FC3B" then
                  r := std_logic_vector(to_unsigned(cidx, 8));
               elsif a = X"FD3B" and cidx = 16#C7# then
                  r := X"00";
                  if eop < eon then r := X"80"; end if;
               elsif a = X"FD3B" and cidx = 16#C6# then
                  if act = '1' then
                     r := X"FF";
                     if eop < eon then
                        eop := eop + 1;
                        r := std_logic_vector(to_unsigned(character'pos(eout(eop)), 8));
                     end if;
                     rx_b <= r;
                  else
                     r := rx_b;
                  end if;
               elsif a = X"FD3B" then
                  r := cregs(cidx);
                  if cidx = 16#E2# then r := X"80"; end if;   -- loaded at power-up, not busy
               end if;
               di <= r;
            elsif wr_n = '0' and act = '1' then
               if lo = X"EF" and a(15 downto 8) = X"05" then
                  win <= do;
               elsif lo = X"77" then
                  zc_cs_n <= do(1);
               elsif lo = X"57" then
                  spi_dout <= do;
                  spi_wr <= '1';
               elsif a = X"133B" then
                  report "UART: " & character'val(to_integer(unsigned(do)));
                  if do = X"0D" then rx_n <= c_answer'length; end if;
               elsif a = X"EFF7" then
                  eff7 <= do;
               elsif a = X"DFF7" and eff7(7) = '1' then
                  cmos_a <= to_integer(unsigned(do));
               elsif a = X"BFF7" and eff7(7) = '1' then
                  report "CMOS " & to_hstring(std_logic_vector(to_unsigned(cmos_a, 8))) & " := " & to_hstring(do);
                  if cmos_a < 64 then cmos(cmos_a) <= do; end if;
               elsif a = X"FC3B" then
                  cidx <= to_integer(unsigned(do));
               elsif a = X"FD3B" and cidx = 16#C6# then
                  if do = X"0A" then
                     report "ESP: " & ecmd(1 to ecl);
                     esp_put(esp_answer(ecmd(1 to ecl), esp_joined));
                     if ecmd(1 to ecl) = "AT+CWQAP" then esp_joined <= false; end if;
                     if ecl > 13 and ecmd(1 to 13) = "AT+CWJAP_DEF=" then esp_joined <= true; end if;
                     ecl := 0;
                  elsif do /= X"0D" and ecl < 200 then
                     ecl := ecl + 1;
                     ecmd(ecl) := character'val(to_integer(unsigned(do)));
                  end if;
               elsif a = X"FD3B" then
                  report "CFG " & to_hstring(std_logic_vector(to_unsigned(cidx, 8))) & " := " & to_hstring(do);
                  if cidx /= 16#E2# then cregs(cidx) <= do; end if;
               end if;
            end if;
         end if;
         io_d <= iorq_n or (rd_n and wr_n);
      end if;
   end process;

   -- load, reset, NMI, keys, dumps
   process
      type char_file_t is file of character;
      file f : char_file_t;
      variable st : file_open_status;
      variable c  : character;
      variable i  : natural;
      variable t  : natural;
      variable dn : natural := 0;
      variable line_s : string(1 to 100);

      procedure dump (name : string) is
      begin
         file_open(st, f, g_dir & "/" & name & ".scr", write_mode);
         for j in 16#4000# to 16#5AFF# loop
            write(f, character'val(mem(j)));
         end loop;
         file_close(f);
         report "screen dumped: " & name & " at " & integer'image(now_ms) & " ms";
      end procedure;

      -- the script: a screen dump 1 ms before each key (kN.scr), key down / up
      procedure keys (ks : keys_t; tm : natural) is
      begin
         for k in ks'range loop
            if tm + 1 = ks(k).t then
               dump("k" & integer'image(k));
            elsif tm = ks(k).t then
               kb(ks(k).row)(ks(k).bit_n) <= '1';
               report "key down row " & integer'image(ks(k).row) & " bit " & integer'image(ks(k).bit_n);
            elsif tm = ks(k).t + ks(k).d then
               kb(ks(k).row)(ks(k).bit_n) <= '0';
            end if;
         end loop;
      end procedure;

   begin
      file_open(st, f, g_mgr_file, read_mode);
      assert st = open_ok report "cannot open " & g_mgr_file severity failure;
      i := 0;
      while not endfile(f) and i < 16384 loop
         read(f, c); mem(i) := character'pos(c); i := i + 1;
      end loop;
      file_close(f);
      file_open(st, f, g_rom_file, read_mode);
      assert st = open_ok report "cannot open " & g_rom_file severity failure;
      i := 0;
      while not endfile(f) and i < 65536 loop
         read(f, c);
         if i >= 3 * 16384 then mem(65536 + i - 3 * 16384) := character'pos(c); end if;
         i := i + 1;
      end loop;
      file_close(f);
      file_open(st, f, g_font_file, read_mode);  -- font6.bin in SRAM page 25
      if st = open_ok then
         i := 0;
         while not endfile(f) and i < 16384 loop
            read(f, c); mem(65536 + 7 * 16384 + i) := character'pos(c); i := i + 1;
         end loop;
         file_close(f);
      end if;
      for k in 16#4000# to 16#5AFF# loop     -- a "program" screen: a pattern
         mem(k) := k mod 251;
      end loop;

      if g_script = 5 then                   -- ks1.cfg in SRAM page 24, as the firmware loads it
         mem(65536 + 6 * 16384 + 0) := character'pos('K');
         mem(65536 + 6 * 16384 + 1) := character'pos('S');
         mem(65536 + 6 * 16384 + 2) := character'pos('1');
         mem(65536 + 6 * 16384 + 3) := character'pos('C');
         mem(65536 + 6 * 16384 + 4) := 1;
         mem(65536 + 6 * 16384 + 5) := 16#52#;   -- Joy 1 Sinclair 1, Joy 2 KeyJoy 1
         for k in 0 to 23 loop
            mem(65536 + 6 * 16384 + 6 + k) := 8 + k;
         end loop;
         mem(65536 + 6 * 16384 + 30) := 1;      -- Dark
         mem(65536 + 6 * 16384 + 31) := 1;      -- our font
         boot_call <= '1';
      end if;
      wait for 2 us;
      reset_n <= '1';
      wait for 20 us;
      nmi_n <= '0';
      wait for 2 us;
      nmi_n <= '1';
      if g_script = 5 then                   -- then M1 as the user presses it
         wait for 5 ms;
         report "boot call done; M1";
         boot_call <= '0';
         nmi_n <= '0';
         wait for 2 us;
         nmi_n <= '1';
      end if;

      loop
         wait for 1 ms;
         t := now_ms;
         if g_script = 0 then
            keys(c_keys, t);
         elsif g_script = 2 then
            keys(c_keys2, t);
         elsif g_script = 3 then
            keys(c_keys3, t);
         elsif g_script = 4 then
            keys(c_keys4, t);
         elsif g_script = 5 then
            keys(c_keys5, t);
         elsif g_script = 8 then
            keys(c_keys8, t);
         elsif g_script = 7 then
            keys(c_keys7, t);
         elsif g_script = 9 then
            keys(c_keys9, t);
         elsif g_script = 10 then
            keys(c_keys10, t);
         elsif g_script = 11 then
            keys(c_keys11, t);
         elsif g_script = 6 then
            keys(c_keys6, t);
         else
            keys(c_keys1, t);
         end if;
         for k in c_dumps'range loop
            if t = c_dumps(k) then
               dump("scr" & integer'image(k));
            end if;
         end loop;
         if t >= g_end_ms then
            dump("end");
            exit;
         end if;
      end loop;

      i := 0;                                -- the disk line
      while i < 100 and mem(16#B080# + i) /= 0 loop
         line_s(i + 1) := character'val(mem(16#B080# + i));
         i := i + 1;
      end loop;
      report "LINE = """ & line_s(1 to i) & """";
      report "SIMULATION DONE";
      std.env.stop;
      wait;
   end process;

end architecture;
