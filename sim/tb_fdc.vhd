--
-- fdc_wd + pi_spi test: the testbench is the Pi (SPI master, 4 MHz) and the
-- CPU (WD1793 registers). Data from tools/make_fdc_test.py, run by
-- tools/sim_fdc.sh.
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_fdc is
   generic (g_dir : string := "build/sim-fdc");
end entity;

architecture sim of tb_fdc is

   constant T : time := 35.714 ns;
   signal clk : std_logic := '0';
   signal done : boolean := false;

   signal wr, rd : std_logic := '0';
   signal reg, reg_rd : std_logic_vector(2 downto 0) := "000";
   signal di, do : std_logic_vector(7 downto 0);

   signal cs_n : std_logic := '1';
   signal sclk, mosi : std_logic := '0';
   signal miso, miso_en : std_logic;

   signal req, we, ack, inval, load, clean : std_logic;
   signal addr : std_logic_vector(13 downto 0);
   signal wdat, rdat : std_logic_vector(8 downto 0);
   signal pdrive, odrive, bdrive : std_logic_vector(1 downto 0);
   signal pcyl, ocyl, bcyl : std_logic_vector(7 downto 0);
   signal plen, plen1 : std_logic_vector(12 downto 0);
   signal plen1_set : std_logic;
   signal disks, wp : std_logic_vector(3 downto 0);
   signal need, valid, dirty, busy : std_logic;

   type words_t is array (0 to 12499) of std_logic_vector(8 downto 0);
   type bytes_t is array (0 to 4095) of std_logic_vector(7 downto 0);
   type buf_t is array (0 to 2047) of std_logic_vector(7 downto 0);

   impure function load_words (name : string) return words_t is
      file f : text open read_mode is name;
      variable l : line;
      variable v : std_logic_vector(11 downto 0);
      variable r : words_t := (others => (others => '0'));
   begin
      for i in r'range loop
         exit when endfile(f);
         readline(f, l);
         hread(l, v);
         r(i) := v(8 downto 0);
      end loop;
      return r;
   end function;

   impure function load_bytes (name : string) return bytes_t is
      file f : text open read_mode is name;
      variable l : line;
      variable v : std_logic_vector(7 downto 0);
      variable r : bytes_t := (others => (others => '0'));
   begin
      for i in r'range loop
         exit when endfile(f);
         readline(f, l);
         hread(l, v);
         r(i) := v;
      end loop;
      return r;
   end function;

begin

   clk <= not clk after T / 2 when not done;

   fdc : entity work.fdc_wd port map (
      i_CLK => clk, i_reset => '0',
      i_wr => wr, i_rd => rd, i_reg => reg, i_di => di, i_reg_rd => reg_rd, o_do => do,
      i_pi_req => req, i_pi_we => we, i_pi_addr => addr, i_pi_wd => wdat, o_pi_rd => rdat, o_pi_ack => ack,
      i_pi_inval => inval, i_pi_load => load, i_pi_drive => pdrive, i_pi_cyl => pcyl, i_pi_len => plen, i_pi_len1 => plen1, i_pi_len1_set => plen1_set,
      i_pi_disks => disks, i_pi_wp => wp, i_pi_clean => clean,
      o_need => need, o_drive => odrive, o_cyl => ocyl, o_buf_valid => valid,
      o_buf_drive => bdrive, o_buf_cyl => bcyl, o_dirty => dirty, o_busy => busy);

   spi : entity work.pi_spi port map (
      i_CLK => clk, i_reset => '0',
      i_cs_n => cs_n, i_sclk => sclk, i_mosi => mosi, o_miso => miso, o_miso_en => miso_en,
      o_req => req, o_we => we, o_addr => addr, o_wd => wdat, i_rd => rdat, i_ack => ack,
      o_inval => inval, o_load => load, o_drive => pdrive, o_cyl => pcyl, o_len => plen, o_len1 => plen1, o_len1_set => plen1_set,
      o_disks => disks, o_wp => wp, o_clean => clean,
      i_need => need, i_valid => valid, i_dirty => dirty, i_busy => busy,
      i_drive => odrive, i_cyl => ocyl, i_buf_drive => bdrive, i_buf_cyl => bcyl);

   process
      variable trk0, trk1, saved : words_t;
      variable exp : bytes_t;
      variable buf : buf_t;
      variable errors : natural := 0;
      variable v, st : std_logic_vector(7 downto 0);
      variable n : natural;
      variable eoff : natural;
      file fo : text;
      variable l : line;

      procedure fail (msg : string) is
      begin
         report "FAIL: " & msg severity error;
         errors := errors + 1;
      end procedure;

      -- SPI, mode 0, 4 MHz
      procedure spi_byte (tx : std_logic_vector(7 downto 0); rx : out std_logic_vector(7 downto 0)) is
         variable r : std_logic_vector(7 downto 0);
      begin
         for i in 7 downto 0 loop
            mosi <= tx(i);
            wait for 125 ns;
            sclk <= '1';
            r(i) := miso;
            wait for 125 ns;
            sclk <= '0';
         end loop;
         rx := r;
      end procedure;
      procedure spi_begin is
      begin
         cs_n <= '0';
         wait for 200 ns;
      end procedure;
      procedure spi_end is
      begin
         wait for 200 ns;
         cs_n <= '1';
         wait for 500 ns;
      end procedure;
      procedure spi_cmd (c : std_logic_vector(7 downto 0)) is
         variable r : std_logic_vector(7 downto 0);
      begin
         spi_begin; spi_byte(c, r); spi_end;
      end procedure;

      procedure pi_write (side : natural; w : words_t; base : natural) is
         variable r : std_logic_vector(7 downto 0);
      begin
         spi_begin;
         spi_byte(X"02", r);
         spi_byte(std_logic_vector(to_unsigned(side * 32, 8)), r);
         spi_byte(X"00", r);
         for i in 0 to 6249 loop
            spi_byte("0000000" & w(base + i)(8), r);
            spi_byte(w(base + i)(7 downto 0), r);
         end loop;
         spi_end;
      end procedure;

      procedure pi_load (cyl : natural; w : words_t) is
         variable r : std_logic_vector(7 downto 0);
      begin
         spi_cmd(X"05");
         pi_write(0, w, 0);
         pi_write(1, w, 6250);
         spi_begin;
         spi_byte(X"04", r); spi_byte(X"00", r);
         spi_byte(std_logic_vector(to_unsigned(cyl, 8)), r);
         spi_byte(X"18", r); spi_byte(X"6A", r);           -- 6250
         spi_end;
      end procedure;

      procedure pi_status (s : out std_logic_vector(47 downto 0)) is
         variable r : std_logic_vector(7 downto 0);
      begin
         spi_begin;
         spi_byte(X"01", r);
         for i in 5 downto 0 loop
            spi_byte(X"00", r);
            s(i * 8 + 7 downto i * 8) := r;
         end loop;
         spi_end;
      end procedure;

      -- CPU
      procedure cpu_out (r : natural; d : std_logic_vector(7 downto 0)) is
      begin
         wait until rising_edge(clk);
         reg <= std_logic_vector(to_unsigned(r, 3));
         di <= d;
         wr <= '1';
         wait until rising_edge(clk);
         wr <= '0';
         wait for 300 ns;
      end procedure;
      procedure cpu_in (r : natural; d : out std_logic_vector(7 downto 0)) is
      begin
         wait until rising_edge(clk);
         reg_rd <= std_logic_vector(to_unsigned(r, 3));
         wait for 200 ns;
         d := do;
         wait until rising_edge(clk);
         reg <= std_logic_vector(to_unsigned(r, 3));
         rd <= '1';
         wait until rising_edge(clk);
         rd <= '0';
         wait for 200 ns;
      end procedure;

      -- run a type II/III command, transfer bytes through buf, return the status
      procedure cpu_cmd (c : std_logic_vector(7 downto 0); nwr : natural;
                         nrd : out natural; s : out std_logic_vector(7 downto 0)) is
         variable f : std_logic_vector(7 downto 0);
         variable k : natural := 0;
         variable t0 : time;
      begin
         cpu_out(0, c);
         t0 := now;
         loop
            cpu_in(4, f);
            if f(6) = '1' then
               if c(5) = '1' and c(7) = '1' then           -- write
                  cpu_out(3, buf(k));
               else
                  cpu_in(3, buf(k));
               end if;
               k := k + 1;
            end if;
            exit when f(7) = '1';
            if now - t0 > 1500 ms then
               fail("command timeout");
               exit;
            end if;
         end loop;
         cpu_in(0, s);
         nrd := k;
      end procedure;

      procedure wait_intrq is
         variable f : std_logic_vector(7 downto 0);
      begin
         loop
            cpu_in(4, f);
            exit when f(7) = '1';
            wait for 10 us;
         end loop;
      end procedure;

      procedure check_buf (what : string; off, len : natural) is
      begin
         for i in 0 to len - 1 loop
            if buf(i) /= exp(off + i) then
               fail(what & ": byte " & integer'image(i));
               exit;
            end if;
         end loop;
      end procedure;

      procedure check_st (what : string; s, want : std_logic_vector(7 downto 0)) is
      begin
         if s /= want then
            fail(what & ": status " & to_hstring(s) & ", want " & to_hstring(want));
         else
            report what & ": OK, status " & to_hstring(s);
         end if;
      end procedure;

      variable stat : std_logic_vector(47 downto 0);
   begin
      trk0 := load_words(g_dir & "/trk0.hex");
      trk1 := load_words(g_dir & "/trk1.hex");
      exp := load_bytes(g_dir & "/exp.hex");
      wait for 1 us;

      -- disk in drive A, nothing loaded yet
      cpu_out(4, X"3C");
      spi_begin; spi_byte(X"07", v); spi_byte(X"01", v); spi_end;
      pi_status(stat);
      if stat(47 downto 40) /= X"A1" or stat(7 downto 0) /= X"5A" then
         fail("pi status " & to_hstring(stat));
      end if;
      pi_load(0, trk0);
      pi_status(stat);
      if stat(47 downto 40) /= X"A2" then fail("after load " & to_hstring(stat)); end if;

      -- restore
      cpu_out(0, X"08");
      wait_intrq;
      cpu_in(0, st);
      check_st("restore", st and X"F5", X"24");          -- head loaded, track 0

      -- read sector 9
      cpu_out(2, X"09");
      cpu_cmd(X"80", 0, n, st);
      check_st("read sector 9", st, X"00");
      if n /= 256 then fail("read sector 9: " & integer'image(n) & " bytes"); end if;
      check_buf("read sector 9", 0, 256);

      -- read address
      cpu_cmd(X"C0", 0, n, st);
      check_st("read address", st, X"00");
      if n /= 6 or buf(0) /= X"00" or buf(1) /= X"00" or buf(3) /= X"01" then
         fail("read address " & integer'image(n) & " " & to_hstring(buf(0)) & to_hstring(buf(2)) & to_hstring(buf(3)));
      end if;

      -- write sector 3, read it back
      for i in 0 to 255 loop
         buf(i) := std_logic_vector(to_unsigned((i * 7 + 3) mod 256, 8));
      end loop;
      cpu_out(2, X"03");
      cpu_cmd(X"A0", 256, n, st);
      check_st("write sector 3", st, X"00");
      if dirty /= '1' then fail("not dirty after the write"); end if;
      buf := (others => X"00");
      cpu_cmd(X"80", 0, n, st);
      check_st("read sector 3", st, X"00");
      for i in 0 to 255 loop
         if buf(i) /= std_logic_vector(to_unsigned((i * 7 + 3) mod 256, 8)) then
            fail("sector 3 read back: byte " & integer'image(i));
            exit;
         end if;
      end loop;

      -- the Pi saves the side 0 track
      spi_cmd(X"06");
      spi_begin;
      spi_byte(X"03", v); spi_byte(X"00", v); spi_byte(X"00", v); spi_byte(X"00", v);
      for i in 0 to 6249 loop
         spi_byte(X"00", v); saved(i)(8) := v(0);
         spi_byte(X"00", v); saved(i)(7 downto 0) := v;
      end loop;
      spi_end;
      if dirty /= '0' then fail("still dirty after clean"); end if;
      file_open(fo, g_dir & "/out.hex", write_mode);
      for i in 0 to 6249 loop
         hwrite(l, "000" & saved(i));
         writeline(fo, l);
      end loop;
      file_close(fo);

      -- seek to cylinder 1: the Pi sees it and loads the track
      cpu_out(3, X"01");
      cpu_out(0, X"18");
      wait_intrq;
      pi_status(stat);
      if stat(47 downto 40) /= X"A3" or stat(31 downto 24) /= X"01" then
         fail("after seek " & to_hstring(stat));
      end if;
      pi_load(1, trk1);

      cpu_out(2, X"01");
      cpu_cmd(X"80", 0, n, st);
      check_st("cyl 1 side 0 sector 1", st, X"00");
      check_buf("cyl 1 side 0 sector 1", 256 + 1024 + 256 + 128, 256);

      -- side 1: 1024 byte sector, deleted, bad CRC, 128 byte sector, ID without data, missing
      cpu_out(4, X"2C");
      cpu_out(2, X"01");
      cpu_cmd(X"80", 0, n, st);
      check_st("1024 byte sector", st, X"00");
      if n /= 1024 then fail("1024 byte sector: " & integer'image(n)); end if;
      check_buf("1024 byte sector", 256, 1024);

      cpu_out(2, X"02");
      cpu_cmd(X"80", 0, n, st);
      check_st("deleted data", st, X"20");
      check_buf("deleted data", 256 + 1024, 256);

      cpu_out(2, X"03");
      cpu_cmd(X"80", 0, n, st);
      check_st("bad data CRC", st, X"08");

      cpu_out(2, X"04");
      cpu_cmd(X"80", 0, n, st);
      check_st("128 byte sector", st, X"00");
      if n /= 128 then fail("128 byte sector: " & integer'image(n)); end if;
      check_buf("128 byte sector", 256 + 1024 + 256, 128);

      cpu_out(2, X"05");
      cpu_cmd(X"80", 0, n, st);
      check_st("missing sector", st, X"10");

      -- write protect
      spi_begin; spi_byte(X"07", v); spi_byte(X"11", v); spi_end;
      cpu_cmd(X"A0", 0, n, st);
      check_st("write protected", st, X"40");

      -- no disk
      cpu_out(4, X"3D");                                   -- drive B
      cpu_cmd(X"80", 0, n, st);
      check_st("no disk", st, X"80");

      if errors = 0 then
         report "FDC TEST PASSED" severity note;
      else
         report "FDC TEST: " & integer'image(errors) & " errors" severity error;
      end if;
      done <= true;
      wait;
   end process;

end architecture;
