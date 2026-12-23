--
-- fdc_wd + pi_spi on tracks of real disk images (tools/make_fdc_img_test.py):
-- runs script.txt (WD1793 commands, track loads by the "Pi") and compares
-- status, byte counts and data with what the image files say.
-- tools/sim_fdc_img.sh.
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_fdc_img is
   generic (g_dir : string := "build/fdc-img");
end entity;

architecture sim of tb_fdc_img is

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

   type bytes_t is array (0 to 16383) of std_logic_vector(7 downto 0);
   type buf_t is array (0 to 2047) of std_logic_vector(7 downto 0);

begin

   clk <= not clk after T / 2 when not done;

   fdc : entity work.fdc_wd port map (
      i_CLK => clk, i_reset => '0',
      i_wr => wr, i_rd => rd, i_reg => reg, i_di => di, i_reg_rd => reg_rd, o_do => do,
      i_pi_req => req, i_pi_we => we, i_pi_addr => addr, i_pi_wd => wdat, o_pi_rd => rdat, o_pi_ack => ack,
      i_pi_inval => inval, i_pi_load => load, i_pi_drive => pdrive, i_pi_cyl => pcyl, i_pi_len => plen,
      i_pi_len1 => plen1, i_pi_len1_set => plen1_set,
      i_pi_disks => disks, i_pi_wp => wp, i_pi_clean => clean,
      o_need => need, o_drive => odrive, o_cyl => ocyl, o_buf_valid => valid,
      o_buf_drive => bdrive, o_buf_cyl => bcyl, o_dirty => dirty, o_busy => busy);

   spi : entity work.pi_spi port map (
      i_CLK => clk, i_reset => '0',
      i_cs_n => cs_n, i_sclk => sclk, i_mosi => mosi, o_miso => miso, o_miso_en => miso_en,
      o_req => req, o_we => we, o_addr => addr, o_wd => wdat, i_rd => rdat, i_ack => ack,
      o_inval => inval, o_load => load, o_drive => pdrive, o_cyl => pcyl, o_len => plen,
      o_len1 => plen1, o_len1_set => plen1_set,
      o_disks => disks, o_wp => wp, o_clean => clean,
      i_need => need, i_valid => valid, i_dirty => dirty, i_busy => busy,
      i_drive => odrive, i_cyl => ocyl, i_buf_drive => bdrive, i_buf_cyl => bcyl);

   process
      variable exp : bytes_t := (others => (others => '0'));
      variable buf : buf_t;
      variable errors, checks : natural := 0;
      variable v, st : std_logic_vector(7 downto 0);
      file fs, fn : text;
      variable l, ln : line;
      variable op, a1, a2, a3, a4, n : integer;

      procedure fail (msg : string) is
      begin
         report "FAIL: " & msg severity error;
         errors := errors + 1;
      end procedure;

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

      -- the Pi: words of trk<n>.hex into the buffer, then "cylinder cyl loaded"
      procedure pi_load (n, cyl : natural) is
         file f : text;
         variable fl : line;
         variable w : std_logic_vector(11 downto 0);
         variable l0, l1 : std_logic_vector(15 downto 0);
         variable r : std_logic_vector(7 downto 0);
         type words_t is array (0 to 8191) of std_logic_vector(8 downto 0);
         variable trk : words_t;
         variable nw, a : natural;
      begin
         file_open(f, g_dir & "/trk" & integer'image(n) & ".hex", read_mode);
         readline(f, fl); hread(fl, l0);
         readline(f, fl); hread(fl, l1);
         spi_begin; spi_byte(X"05", r); spi_end;
         -- as trdosd.py: the bytes with 08, then each mark with a short 02
         for side in 0 to 1 loop
            if side = 0 then nw := to_integer(unsigned(l0)); else nw := to_integer(unsigned(l1)); end if;
            for i in 0 to nw - 1 loop
               readline(f, fl); hread(fl, w);
               trk(i) := w(8 downto 0);
            end loop;
            spi_begin;
            spi_byte(X"08", r);
            spi_byte(std_logic_vector(to_unsigned(side * 32, 8)), r);
            spi_byte(X"00", r);
            for i in 0 to nw - 1 loop
               spi_byte(trk(i)(7 downto 0), r);
            end loop;
            spi_end;
            for i in 0 to nw - 1 loop
               if trk(i)(8) = '1' then
                  a := side * 8192 + i;
                  spi_begin;
                  spi_byte(X"02", r);
                  spi_byte(std_logic_vector(to_unsigned(a / 256, 8)), r);
                  spi_byte(std_logic_vector(to_unsigned(a mod 256, 8)), r);
                  spi_byte(X"01", r);
                  spi_byte(trk(i)(7 downto 0), r);
                  spi_end;
               end if;
            end loop;
         end loop;
         file_close(f);
         spi_begin;
         spi_byte(X"04", r); spi_byte(X"00", r);
         spi_byte(std_logic_vector(to_unsigned(cyl, 8)), r);
         spi_byte(l0(15 downto 8), r); spi_byte(l0(7 downto 0), r);
         spi_byte(l1(15 downto 8), r); spi_byte(l1(7 downto 0), r);
         spi_end;
      end procedure;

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

      procedure cpu_cmd (c : std_logic_vector(7 downto 0); nrd : out natural; s : out std_logic_vector(7 downto 0)) is
         variable f : std_logic_vector(7 downto 0);
         variable k : natural := 0;
         variable t0 : time;
      begin
         cpu_out(0, c);
         t0 := now;
         loop
            cpu_in(4, f);
            if f(6) = '1' then
               cpu_in(3, v);
               if k <= buf'high then buf(k) := v; end if;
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

   begin
      -- expected data
      file_open(fs, g_dir & "/exp.hex", read_mode);
      n := 0;
      while not endfile(fs) loop
         readline(fs, l);
         hread(l, exp(n));
         n := n + 1;
      end loop;
      file_close(fs);

      wait for 1 us;
      spi_begin; spi_byte(X"07", v); spi_byte(X"01", v); spi_end;     -- disk in A
      cpu_out(4, X"3C");

      file_open(fs, g_dir & "/script.txt", read_mode);
      file_open(fn, g_dir & "/names.txt", read_mode);
      loop
         readline(fs, l);
         read(l, op);
         case op is
            when 0 =>
               exit;
            when 1 =>
               read(l, a1); read(l, a2);
               pi_load(a1, a2);
            when 2 =>
               read(l, a1);
               cpu_out(4, std_logic_vector(to_unsigned(a1, 8)));
            when 3 =>
               read(l, a1); read(l, a2);
               cpu_out(a1, std_logic_vector(to_unsigned(a2, 8)));
            when 5 =>
               read(l, a1);
               cpu_out(0, std_logic_vector(to_unsigned(a1, 8)));
               wait_intrq;
            when others =>                                          -- 4: command
               read(l, a1); read(l, a2); read(l, a3); read(l, a4);
               readline(fn, ln);
               cpu_cmd(std_logic_vector(to_unsigned(a1, 8)), n, st);
               checks := checks + 1;
               if st /= std_logic_vector(to_unsigned(a2, 8)) or n /= a3 then
                  fail(ln.all & ": got status " & to_hstring(st) & ", " & integer'image(n) & " bytes");
               else
                  if a4 >= 0 then
                     for i in 0 to a3 - 1 loop
                        if buf(i) /= exp(a4 + i) then
                           fail(ln.all & ": data differs at byte " & integer'image(i));
                           exit;
                        end if;
                     end loop;
                  end if;
                  report "OK " & ln.all;
               end if;
         end case;
      end loop;

      if errors = 0 then
         report "IMAGE TEST PASSED: " & integer'image(checks) & " checks" severity note;
      else
         report "IMAGE TEST: " & integer'image(errors) & " errors of " & integer'image(checks) severity error;
      end if;
      done <= true;
      wait;
   end process;

end architecture;
