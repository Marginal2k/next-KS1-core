--
-- SD card model, SPI mode, for simulation only.
--
-- * SDHC: CMD58 reports CCS = 1, so block commands take a block number
-- * the card image (raw, MBR + FAT) is read from g_image into memory at
--   time 0; writes (CMD24) change only that copy
-- * commands: CMD0, CMD8, CMD9, CMD10, CMD12, CMD16, CMD17, CMD18, CMD24,
--   CMD55, ACMD41, CMD58, CMD59; others answer R1 = #04 (illegal command)
-- * SPI mode 0: MOSI sampled on rising SCK, MISO changes after falling SCK
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sd_card_spi is
   generic
   (
      g_image     : string;
      g_max_bytes : natural := 16 * 1024 * 1024;
      g_verbose   : boolean := true;
      g_trace     : boolean := false     -- every byte: received / sent
   );
   port
   (
      cs_n  : in  std_logic;
      sck   : in  std_logic;
      mosi  : in  std_logic;
      miso  : out std_logic
   );
end entity;

architecture sim of sd_card_spi is

   type img_t is array (natural range <>) of natural range 0 to 255;
   shared variable img : img_t(0 to g_max_bytes - 1);
   shared variable img_len : natural := 0;

   type q_t is array (0 to 1023) of natural range 0 to 255;

   function hex (v : natural; n : natural) return string is
      constant d : string(1 to 16) := "0123456789ABCDEF";
      variable r : string(1 to n);
      variable x : natural := v;
   begin
      for i in n downto 1 loop
         r(i) := d(x mod 16 + 1);
         x := x / 16;
      end loop;
      return r;
   end function;

begin

   process
      type char_file_t is file of character;
      file f : char_file_t;
      variable st : file_open_status;
      variable c  : character;

      variable rx_sh   : natural range 0 to 255 := 0;
      variable rx_bits : natural range 0 to 8 := 0;
      variable tx_sh   : natural range 0 to 255 := 255;
      variable tx_bits : natural range 0 to 8 := 0;
      variable tx_cur  : natural range 0 to 255 := 255;   -- byte being sent

      variable cmd     : q_t;
      variable cmd_n   : natural := 0;
      variable q       : q_t;
      variable q_head  : natural := 0;
      variable q_tail  : natural := 0;
      variable app     : boolean := false;
      variable idle    : boolean := true;

      -- multi-block read / write state
      variable rd_multi  : boolean := false;
      variable rd_block  : natural := 0;
      variable wr_state  : natural := 0;    -- 0 none, 1 wait token, 2 data, 3 crc
      variable wr_block  : natural := 0;
      variable wr_cnt    : natural := 0;

      variable b       : natural range 0 to 255;
      variable arg     : natural;

      procedure push (v : natural) is
      begin
         q(q_tail) := v;
         q_tail := (q_tail + 1) mod q'length;
      end procedure;

      procedure push_block (blk : natural) is
         variable base : natural;
      begin
         base := blk * 512;
         push(16#FF#);
         push(16#FE#);
         for i in 0 to 511 loop
            if base + i < img_len then push(img(base + i)); else push(0); end if;
         end loop;
         push(16#FF#); push(16#FF#);     -- CRC (ignored by the host)
      end procedure;

      procedure command is
         variable idx : natural;
      begin
         idx := cmd(0) mod 64;
         arg := ((cmd(1) * 256 + cmd(2)) * 256 + cmd(3)) * 256 + cmd(4);
         if g_verbose then
            if app then
               report "sd: ACMD" & integer'image(idx) & " arg " & hex(arg, 8);
            else
               report "sd: CMD" & integer'image(idx) & " arg " & hex(arg, 8);
            end if;
         end if;
         push(16#FF#);                    -- Ncr = 1 byte
         if app then
            app := false;
            if idx = 41 then
               idle := false;
               push(0);
            else
               push(16#04#);
            end if;
            return;
         end if;
         case idx is
            when 0 =>
               idle := true; rd_multi := false;
               push(16#01#);
            when 8 =>
               if idle then push(16#01#); else push(0); end if;
               push(0); push(0); push(cmd(3)); push(cmd(4));
            when 9 | 10 =>               -- CSD / CID: CSD v2, C_SIZE for 16 MB
               push(0); push(16#FF#); push(16#FE#);
               if idx = 9 then
                  push(16#40#); push(16#0E#); push(16#00#); push(16#32#);
                  push(16#5B#); push(16#59#); push(16#00#); push(16#00#);
                  push(16#00#); push(16#1F#); push(16#7F#); push(16#80#);
                  push(16#0A#); push(16#40#); push(16#00#); push(16#01#);
               else
                  for i in 0 to 15 loop push(16#30# + i); end loop;
               end if;
               push(16#FF#); push(16#FF#);
            when 12 =>
               rd_multi := false;
               q_head := q_tail;          -- abort any queued data
               push(16#FF#); push(0);
            when 16 | 59 =>
               if idle then push(16#01#); else push(0); end if;
            when 17 =>
               push(0);
               push_block(arg);
            when 18 =>
               push(0);
               rd_multi := true;
               rd_block := arg;
               push_block(rd_block);
               rd_block := rd_block + 1;
            when 24 =>
               push(0);
               wr_state := 1;
               wr_block := arg;
            when 55 =>
               app := true;
               if idle then push(16#01#); else push(0); end if;
            when 58 =>
               if idle then push(16#01#); else push(0); end if;
               push(16#C0#); push(16#FF#); push(16#80#); push(16#00#);
            when others =>
               push(16#04#);
         end case;
      end procedure;

      procedure byte_in (v : natural) is
      begin
         if wr_state = 1 then
            if v = 16#FE# then wr_state := 2; wr_cnt := 0; end if;
            return;
         elsif wr_state = 2 then
            if wr_block * 512 + wr_cnt < g_max_bytes then
               img(wr_block * 512 + wr_cnt) := v;
            end if;
            wr_cnt := wr_cnt + 1;
            if wr_cnt = 512 then wr_state := 3; wr_cnt := 0; end if;
            return;
         elsif wr_state = 3 then
            wr_cnt := wr_cnt + 1;
            if wr_cnt = 2 then
               wr_state := 0;
               report "sd: wrote block " & integer'image(wr_block) & ": "
                  & hex(img(wr_block * 512), 2) & hex(img(wr_block * 512 + 1), 2) & hex(img(wr_block * 512 + 2), 2)
                  & hex(img(wr_block * 512 + 3), 2) & " " & hex(img(wr_block * 512 + 4), 2) & " "
                  & hex(img(wr_block * 512 + 5), 2) & " " & hex(img(wr_block * 512 + 6), 2)
                  & hex(img(wr_block * 512 + 7), 2) & ".." & hex(img(wr_block * 512 + 29), 2)
                  & " " & hex(img(wr_block * 512 + 30), 2) & " " & hex(img(wr_block * 512 + 31), 2);
               push(16#05#);              -- data accepted
               push(0); push(0);          -- busy
            end if;
            return;
         end if;

         if cmd_n = 0 then
            if v / 64 = 1 then            -- 01xxxxxx starts a command
               cmd(0) := v; cmd_n := 1;
            end if;
         else
            cmd(cmd_n) := v;
            cmd_n := cmd_n + 1;
            if cmd_n = 6 then
               cmd_n := 0;
               if cmd(0) mod 64 /= 12 then
                  q_head := q_tail;       -- a new command drops pending output
               end if;
               command;
            end if;
         end if;
      end procedure;

   begin
      file_open(st, f, g_image, read_mode);
      assert st = open_ok report "sd: cannot open " & g_image severity failure;
      while not endfile(f) and img_len < g_max_bytes loop
         read(f, c);
         img(img_len) := character'pos(c);
         img_len := img_len + 1;
      end loop;
      file_close(f);
      report "sd: image " & g_image & ", " & integer'image(img_len) & " bytes";

      miso <= '1';
      loop
         wait until rising_edge(sck) or falling_edge(sck) or rising_edge(cs_n);

         if cs_n = '1' then
            rx_bits := 0; tx_bits := 0; cmd_n := 0; tx_cur := 255;
            miso <= '1';

         elsif rising_edge(sck) then
            if mosi = '1' then rx_sh := (rx_sh * 2 + 1) mod 256; else rx_sh := (rx_sh * 2) mod 256; end if;
            rx_bits := rx_bits + 1;
            if rx_bits = 8 then
               rx_bits := 0;
               b := rx_sh;
               if g_trace then
                  report "sd: byte rx " & hex(b, 2) & " tx " & hex(tx_cur, 2);
               end if;
               byte_in(b);
            end if;

         elsif falling_edge(sck) then
            -- the master samples MISO at the falling SCK edge, so bit 7 of a
            -- byte must be out after the last falling edge of the previous
            -- byte (8th rising edge seen: rx_bits = 0); before that, shift
            if rx_bits = 0 then
               if q_head /= q_tail then
                  tx_sh := q(q_head);
                  q_head := (q_head + 1) mod q'length;
               elsif rd_multi then
                  push_block(rd_block);
                  rd_block := rd_block + 1;
                  tx_sh := q(q_head);
                  q_head := (q_head + 1) mod q'length;
               else
                  tx_sh := 255;
               end if;
               tx_cur := tx_sh;
            end if;
            if tx_sh >= 128 then miso <= '1' after 5 ns; else miso <= '0' after 5 ns; end if;
            tx_sh := (tx_sh * 2 + 1) mod 256;
         end if;
      end loop;
   end process;

end architecture;
