--
-- WD1793 (Beta Disk) working on raw tracks
--
-- The track buffer holds both sides of one cylinder of one drive as the byte
-- stream on the disk (gaps, sync, marks, IDs, data, CRC bytes): 8K words per
-- side, word = mark flag & byte (mark = A1 written with a missing clock). The
-- disk turns under the head at one byte per 32 us (250 kbit/s MFM, 300 rpm,
-- 6250 bytes per track), so sector sizes, interleave, missing sectors, CRC
-- errors, deleted marks, read/write track all behave as on a real drive. The
-- Raspberry Pi (pi_spi.vhd) fills the buffer from disk images and saves it back
-- when the CPU wrote to it. While the head is on a cylinder the buffer does not
-- hold (o_need) the disk turns but no byte passes: like a slow drive.
--
-- CPU ports (DOS mode only, see machine_pentagon.vhd):
--   #1F command / status, #3F track, #5F sector, #7F data
--   #FF write: bits 1..0 drive, 2 = 0 reset, 3 head load, 4 = 0 side 1
--       read : bit 7 INTRQ, bit 6 DRQ
--
-- Pi protocol for the buffer: before filling it, i_pi_inval; after, i_pi_load
-- with drive / cylinder / length. To save it: i_pi_clean first, then read it;
-- if o_dirty is set again meanwhile, save again.
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity fdc_wd is
   port (
      i_CLK          : in  std_logic;                      -- 28 MHz
      i_reset        : in  std_logic;

      -- CPU
      i_wr           : in  std_logic;                      -- one clock
      i_rd           : in  std_logic;                      -- end of a read, one clock
      i_reg          : in  std_logic_vector(2 downto 0);   -- of i_wr / i_rd: 0..3 = A6..A5, 4 = #FF
      i_di           : in  std_logic_vector(7 downto 0);
      i_reg_rd       : in  std_logic_vector(2 downto 0);   -- register shown on o_do
      o_do           : out std_logic_vector(7 downto 0);

      -- Pi side
      i_pi_req       : in  std_logic;                      -- buffer access, held until o_pi_ack
      i_pi_we        : in  std_logic;
      i_pi_addr      : in  std_logic_vector(13 downto 0);  -- bit 13 = side
      i_pi_wd        : in  std_logic_vector(8 downto 0);
      o_pi_rd        : out std_logic_vector(8 downto 0);   -- valid with o_pi_ack
      o_pi_ack       : out std_logic;
      i_pi_inval     : in  std_logic;
      i_pi_load      : in  std_logic;
      i_pi_drive     : in  std_logic_vector(1 downto 0);
      i_pi_cyl       : in  std_logic_vector(7 downto 0);
      i_pi_len       : in  std_logic_vector(12 downto 0);  -- track length (both sides) with i_pi_load
      i_pi_len1      : in  std_logic_vector(12 downto 0);  -- side 1 length, with i_pi_len1_set
      i_pi_len1_set  : in  std_logic;
      i_pi_disks     : in  std_logic_vector(3 downto 0);   -- disk inserted
      i_pi_wp        : in  std_logic_vector(3 downto 0);   -- write protected
      i_pi_clean     : in  std_logic;

      o_need         : out std_logic;
      o_drive        : out std_logic_vector(1 downto 0);   -- where the head is
      o_cyl          : out std_logic_vector(7 downto 0);
      o_buf_valid    : out std_logic;
      o_buf_drive    : out std_logic_vector(1 downto 0);
      o_buf_cyl      : out std_logic_vector(7 downto 0);
      o_dirty        : out std_logic;
      o_busy         : out std_logic
   );
end entity;

architecture rtl of fdc_wd is

   type ram_t is array (0 to 16383) of std_logic_vector(8 downto 0);
   signal ram        : ram_t;
   signal ram_a      : std_logic_vector(13 downto 0) := (others => '0');
   signal ram_we     : std_logic := '0';
   signal ram_d      : std_logic_vector(8 downto 0) := (others => '0');
   signal ram_q      : std_logic_vector(8 downto 0);
   signal ack1, ack2 : std_logic := '0';

   -- rotation: tick 0 read the byte under the head, tick 2 it is in ram_q
   -- (bev), tick 3 the controller's byte is written in its place
   signal tick       : unsigned(9 downto 0) := (others => '0');
   signal pos        : unsigned(12 downto 0) := (others => '0');
   signal len0, len1 : unsigned(12 downto 0) := to_unsigned(6250, 13);
   signal len        : unsigned(12 downto 0);
   signal bev        : std_logic;
   signal eng_wr     : std_logic := '0';
   signal eng_wd     : std_logic_vector(8 downto 0) := (others => '0');
   signal index      : std_logic;
   signal index_d    : std_logic := '0';
   signal ms_cnt     : unsigned(14 downto 0) := (others => '0');
   signal ms_tick    : std_logic := '0';

   -- drives and buffer
   type cyl_t is array (0 to 3) of unsigned(7 downto 0);
   signal cyl        : cyl_t := (others => (others => '0'));
   signal drive      : unsigned(1 downto 0) := "00";
   signal side       : std_logic := '0';
   signal hcyl       : unsigned(7 downto 0);
   signal buf_valid  : std_logic := '0';
   signal buf_drive  : unsigned(1 downto 0) := "00";
   signal buf_cyl    : unsigned(7 downto 0) := (others => '0');
   signal dirty      : std_logic := '0';
   signal need       : std_logic;
   signal present    : std_logic;
   signal wprot      : std_logic;
   signal tr00       : std_logic;

   -- registers
   signal cmd        : std_logic_vector(7 downto 0) := X"00";
   signal tr         : unsigned(7 downto 0) := (others => '0');
   signal sr         : unsigned(7 downto 0) := X"01";
   signal dr         : std_logic_vector(7 downto 0) := X"00";
   signal busy       : std_logic := '0';
   signal drq        : std_logic := '0';
   signal intrq      : std_logic := '0';
   signal type1      : std_logic := '1';
   signal s_rnf      : std_logic := '0';      -- bit 4: seek error / record not found
   signal s_crc      : std_logic := '0';
   signal s_lost     : std_logic := '0';
   signal s_rtype    : std_logic := '0';      -- bit 5 (type II/III): deleted mark
   signal s_wp       : std_logic := '0';
   signal status     : std_logic_vector(7 downto 0);

   type state_t is (S_IDLE, S_DELAY, S_STEP, S_VERIFY, S_FIND, S_RADDR, S_DAM, S_READ,
                    S_WGAP, S_WRITE, S_RTRACK, S_WTRACK, S_TAIL, S_DONE);
   signal st         : state_t := S_IDLE;
   signal st_next    : state_t := S_IDLE;
   signal dly        : unsigned(5 downto 0) := (others => '0');
   signal steps      : std_logic := '0';      -- step commands: one step to do
   signal step_dir   : std_logic := '1';      -- 1 = in (cylinder + 1)
   signal idx_cnt    : unsigned(2 downto 0) := (others => '0');
   signal a1_cnt     : unsigned(1 downto 0) := (others => '0');
   signal crc        : std_logic_vector(15 downto 0) := (others => '1');
   signal cnt        : unsigned(10 downto 0) := (others => '0');
   signal fld_len    : unsigned(10 downto 0) := (others => '0');
   signal in_id      : std_logic := '0';
   signal id_c, id_h, id_r, id_n : std_logic_vector(7 downto 0) := (others => '0');
   signal wph        : unsigned(2 downto 0) := (others => '0');
   signal crc2       : std_logic := '0';      -- write track: low CRC byte next
   signal last_f5    : std_logic := '0';
   signal started    : std_logic := '0';

   function crc_upd (c : std_logic_vector(15 downto 0); d : std_logic_vector(7 downto 0))
      return std_logic_vector is
      variable r : std_logic_vector(15 downto 0) := c;
   begin
      for i in 7 downto 0 loop
         if (r(15) xor d(i)) = '1' then
            r := (r(14 downto 0) & '0') xor X"1021";
         else
            r := r(14 downto 0) & '0';
         end if;
      end loop;
      return r;
   end function;

   constant c_crc_a1 : std_logic_vector(15 downto 0) := X"CDB4";   -- after A1 A1 A1

   function sec_len (n : std_logic_vector(7 downto 0)) return unsigned is
   begin
      case n(1 downto 0) is
         when "00"   => return to_unsigned(128, 11);
         when "01"   => return to_unsigned(256, 11);
         when "10"   => return to_unsigned(512, 11);
         when others => return to_unsigned(1024, 11);
      end case;
   end function;

begin

   hcyl    <= cyl(to_integer(drive));
   present <= i_pi_disks(to_integer(drive));
   wprot   <= i_pi_wp(to_integer(drive));
   tr00    <= '1' when hcyl = 0 else '0';
   need    <= '1' when present = '1' and (buf_valid = '0' or buf_cyl /= hcyl or buf_drive /= drive) else '0';
   index   <= '1' when present = '1' and pos < 64 else '0';           -- 2 ms
   bev     <= '1' when tick = 2 else '0';
   len     <= len1 when side = '1' else len0;

   o_need      <= need;
   o_drive     <= std_logic_vector(drive);
   o_cyl       <= std_logic_vector(hcyl);
   o_buf_valid <= buf_valid;
   o_buf_drive <= std_logic_vector(buf_drive);
   o_buf_cyl   <= std_logic_vector(buf_cyl);
   o_dirty     <= dirty;
   o_busy      <= busy;
   o_pi_rd     <= ram_q;
   o_pi_ack    <= ack2;

   status <= (not present) & s_wp & '1' & s_rnf & s_crc & tr00 & index & busy when type1 = '1' else
             (not present) & s_wp & s_rtype & s_rnf & s_crc & s_lost & drq & busy;

   with i_reg_rd select o_do <=
      status                 when "000",
      std_logic_vector(tr)   when "001",
      std_logic_vector(sr)   when "010",
      dr                     when "011",
      intrq & drq & "111111" when others;

   ---------------------------------------------------------------------------
   -- buffer and rotation
   ---------------------------------------------------------------------------

   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         if ram_we = '1' then
            ram(to_integer(unsigned(ram_a))) <= ram_d;
         end if;
         ram_q <= ram(to_integer(unsigned(ram_a)));
      end if;
   end process;

   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         ram_we <= '0';
         ack1 <= '0';
         ack2 <= ack1;
         if tick = 0 then
            ram_a <= side & std_logic_vector(pos);
         elsif tick = 3 and eng_wr = '1' then
            ram_a <= side & std_logic_vector(pos);
            ram_d <= eng_wd;
            ram_we <= '1';
         elsif i_pi_req = '1' and ack1 = '0' and ack2 = '0' then
            ram_a <= i_pi_addr;
            ram_d <= i_pi_wd;
            ram_we <= i_pi_we;
            ack1 <= '1';
         end if;

         ms_tick <= '0';
         if ms_cnt = 27999 then
            ms_cnt <= (others => '0');
            ms_tick <= '1';
         else
            ms_cnt <= ms_cnt + 1;
         end if;

         if tick = 895 then                       -- 32 us at 28 MHz
            tick <= (others => '0');
            if pos + 1 >= len then
               pos <= (others => '0');
            else
               pos <= pos + 1;
            end if;
         else
            tick <= tick + 1;
         end if;
      end if;
   end process;

   ---------------------------------------------------------------------------
   -- controller
   ---------------------------------------------------------------------------

   process (i_CLK)
      variable b  : std_logic_vector(7 downto 0);
      variable m  : std_logic;
      variable c  : std_logic_vector(15 downto 0);
      variable nb : std_logic_vector(7 downto 0);
      variable a1 : boolean;
   begin
      if rising_edge(i_CLK) then
         index_d <= index;
         eng_wr <= '0';

         if i_pi_inval = '1' then
            buf_valid <= '0';
         end if;
         if i_pi_load = '1' then
            buf_valid <= '1';
            buf_drive <= unsigned(i_pi_drive);
            buf_cyl <= unsigned(i_pi_cyl);
            if unsigned(i_pi_len) < 128 then
               len0 <= to_unsigned(6250, 13);
               len1 <= to_unsigned(6250, 13);
            else
               len0 <= unsigned(i_pi_len);
               len1 <= unsigned(i_pi_len);
            end if;
            dirty <= '0';
         end if;
         if i_pi_len1_set = '1' and unsigned(i_pi_len1) >= 128 then
            len1 <= unsigned(i_pi_len1);
         end if;
         if i_pi_clean = '1' then
            dirty <= '0';
         end if;

         ---------------------------------------------------------------- CPU
         if i_wr = '1' then
            case i_reg is
               when "000" =>
                  if i_di(7 downto 4) = "1101" then                 -- force interrupt
                     if busy = '0' then type1 <= '1'; end if;
                     busy <= '0';
                     drq <= '0';
                     st <= S_IDLE;
                     intrq <= i_di(3);
                  elsif busy = '0' then
                     cmd <= i_di;
                     busy <= '1';
                     intrq <= '0';
                     drq <= '0';
                     s_rnf <= '0'; s_crc <= '0'; s_lost <= '0'; s_rtype <= '0'; s_wp <= '0';
                     idx_cnt <= (others => '0');
                     in_id <= '0';
                     started <= '0';
                     crc2 <= '0';
                     last_f5 <= '0';
                     dly <= (others => '0');
                     if i_di(7) = '0' then                         -- type I
                        type1 <= '1';
                        s_wp <= wprot;
                        if i_di(6 downto 5) = "00" then             -- restore / seek
                           if i_di(4) = '0' then tr <= X"FF"; dr <= X"00"; end if;
                        else                                        -- step / step in / step out
                           steps <= '1';
                           if i_di(6 downto 5) = "10" then step_dir <= '1';
                           elsif i_di(6 downto 5) = "11" then step_dir <= '0'; end if;
                        end if;
                        st <= S_STEP;
                     else
                        type1 <= '0';
                        if present = '0' then
                           st <= S_DONE;
                        elsif wprot = '1' and (i_di(7 downto 5) = "101" or i_di(7 downto 4) = "1111") then
                           s_wp <= '1';
                           st <= S_DONE;
                        else
                           if i_di(2) = '1' then dly <= to_unsigned(15, 6); end if;   -- E: 15 ms
                           case i_di(7 downto 4) is
                              when "1110" => st_next <= S_RTRACK;
                              when "1111" => st_next <= S_WTRACK; drq <= '1';
                              when others => st_next <= S_FIND;      -- read/write sector, read address
                           end case;
                           st <= S_DELAY;
                        end if;
                     end if;
                  end if;
               when "001" => if busy = '0' then tr <= unsigned(i_di); end if;
               when "010" => if busy = '0' then sr <= unsigned(i_di); end if;
               when "011" => dr <= i_di; drq <= '0';
               when others =>                                       -- #FF
                  drive <= unsigned(i_di(1 downto 0));
                  side <= not i_di(4);
                  if i_di(2) = '0' then                             -- WD reset
                     busy <= '0'; drq <= '0'; intrq <= '0';
                     st <= S_IDLE;
                     type1 <= '1';
                     s_rnf <= '0'; s_crc <= '0'; s_wp <= '0';
                     sr <= X"01";
                  end if;
            end case;
         end if;

         if i_rd = '1' then
            if i_reg = "000" then intrq <= '0'; end if;
            if i_reg = "011" then drq <= '0'; end if;
         end if;

         ---------------------------------------------------------------- 1 ms steps
         if ms_tick = '1' then
            if st = S_DELAY then
               if dly = 0 then st <= st_next; else dly <= dly - 1; end if;
            elsif st = S_STEP then
               if dly /= 0 then
                  dly <= dly - 1;
               elsif (cmd(6 downto 5) = "00" and (tr = unsigned(dr) or (cmd(4) = '0' and tr00 = '1')))
                     or (cmd(6 downto 5) /= "00" and steps = '0') then
                  -- arrived
                  if cmd(6 downto 4) = "000" then tr <= (others => '0'); end if;
                  if cmd(2) = '1' then                              -- verify after 15 ms
                     dly <= to_unsigned(15, 6);
                     st_next <= S_VERIFY;
                     st <= S_DELAY;
                  else
                     st <= S_DONE;
                  end if;
               else
                  -- one step
                  if cmd(6 downto 5) = "00" then
                     if cmd(4) = '0' or tr > unsigned(dr) then
                        step_dir <= '0'; tr <= tr - 1;
                        if hcyl /= 0 then cyl(to_integer(drive)) <= hcyl - 1; end if;
                     else
                        step_dir <= '1'; tr <= tr + 1;
                        if hcyl /= 86 then cyl(to_integer(drive)) <= hcyl + 1; end if;
                     end if;
                  else
                     steps <= '0';
                     if cmd(4) = '1' then
                        if step_dir = '1' then tr <= tr + 1; else tr <= tr - 1; end if;
                     end if;
                     if step_dir = '1' then
                        if hcyl /= 86 then cyl(to_integer(drive)) <= hcyl + 1; end if;
                     else
                        if hcyl /= 0 then cyl(to_integer(drive)) <= hcyl - 1; end if;
                     end if;
                  end if;
                  case cmd(1 downto 0) is                           -- 6 / 12 / 20 / 30 ms
                     when "00"   => dly <= to_unsigned(5, 6);
                     when "01"   => dly <= to_unsigned(11, 6);
                     when "10"   => dly <= to_unsigned(19, 6);
                     when others => dly <= to_unsigned(29, 6);
                  end case;
               end if;
            end if;
         end if;

         ---------------------------------------------------------------- index
         if index = '1' and index_d = '0' and need = '0' then
            case st is
               when S_VERIFY | S_FIND | S_RADDR | S_DAM =>
                  if idx_cnt = 5 then
                     s_rnf <= '1';
                     st <= S_DONE;
                  else
                     idx_cnt <= idx_cnt + 1;
                  end if;
               when S_RTRACK | S_WTRACK =>
                  if started = '0' then
                     started <= '1';
                     if st = S_WTRACK and drq = '1' then
                        s_lost <= '1';
                        st <= S_DONE;
                     end if;
                  else
                     st <= S_DONE;
                  end if;
               when others => null;
            end case;
         end if;

         ---------------------------------------------------------------- bytes
         if bev = '1' and need = '0' and present = '1' then
            b := ram_q(7 downto 0);
            m := ram_q(8);
            c := crc_upd(crc, b);
            -- sync = the missing clock (the mark), whatever byte a capture shows there:
            -- flux-captured UDIs have garbled first sync bytes that sectors overlapping
            -- them must still read as on the image (copy protections check them)
            a1 := m = '1';
            if a1 then
               if a1_cnt /= 3 then a1_cnt <= a1_cnt + 1; end if;
            else
               a1_cnt <= (others => '0');
            end if;

            case st is
               when S_VERIFY | S_FIND =>
                  if in_id = '1' then
                     crc <= c;
                     cnt <= cnt + 1;
                     case to_integer(cnt) is
                        when 0 => id_c <= b;
                        when 1 => id_h <= b;
                        when 2 => id_r <= b;
                        when 3 => id_n <= b;
                        when 5 =>
                           in_id <= '0';
                           if st = S_VERIFY then
                              if id_c = std_logic_vector(tr) then
                                 if c = X"0000" then
                                    s_crc <= '0';
                                    st <= S_DONE;
                                 else
                                    s_crc <= '1';
                                 end if;
                              end if;
                           elsif id_c = std_logic_vector(tr) and id_r = std_logic_vector(sr) and
                                 (cmd(1) = '0' or id_h(0) = cmd(3)) then
                              if c /= X"0000" then
                                 s_crc <= '1';
                              else
                                 s_crc <= '0';
                                 cnt <= (others => '0');
                                 fld_len <= sec_len(id_n);
                                 if cmd(5) = '0' then st <= S_DAM; else st <= S_WGAP; end if;
                              end if;
                           end if;
                        when others => null;
                     end case;
                  elsif a1_cnt = 3 and not a1 and b = X"FE" then
                     crc <= crc_upd(c_crc_a1, b);
                     cnt <= (others => '0');
                     if st = S_FIND and cmd(7 downto 4) = "1100" then
                        st <= S_RADDR;
                     else
                        in_id <= '1';
                     end if;
                  end if;

               when S_RADDR =>                                     -- C H R N CRC CRC
                  crc <= c;
                  if drq = '1' then s_lost <= '1'; end if;
                  dr <= b;
                  drq <= '1';
                  if cnt = 0 then sr <= unsigned(b); end if;
                  cnt <= cnt + 1;
                  if cnt = 5 then                                  -- INTRQ one byte later: the CPU
                     if c /= X"0000" then s_crc <= '1'; end if;    -- takes the last byte first
                     st <= S_TAIL;
                  end if;

               when S_TAIL =>
                  st <= S_DONE;

               when S_DAM =>                                       -- data mark within 43 bytes
                  cnt <= cnt + 1;
                  if a1_cnt = 3 and not a1 and (b = X"FB" or b = X"F8") then
                     crc <= crc_upd(c_crc_a1, b);
                     s_rtype <= not b(1);
                     cnt <= (others => '0');
                     st <= S_READ;
                  elsif cnt = 43 then
                     st <= S_FIND;
                  end if;

               when S_READ =>
                  crc <= c;
                  if cnt < fld_len then
                     if drq = '1' then s_lost <= '1'; end if;
                     dr <= b;
                     drq <= '1';
                  end if;
                  cnt <= cnt + 1;
                  if cnt = fld_len + 1 then
                     if c /= X"0000" then
                        s_crc <= '1';
                        st <= S_DONE;
                     elsif cmd(4) = '1' then                       -- multiple sectors
                        sr <= sr + 1;
                        idx_cnt <= (others => '0');
                        st <= S_FIND;
                     else
                        st <= S_DONE;
                     end if;
                  end if;

               when S_WGAP =>                                      -- DRQ at byte 2, data by byte 11, write at 22
                  cnt <= cnt + 1;
                  if cnt = 1 then
                     drq <= '1';
                  elsif cnt = 10 and drq = '1' then
                     s_lost <= '1';
                     st <= S_DONE;
                  elsif cnt = 21 then
                     wph <= (others => '0');
                     cnt <= (others => '0');
                     st <= S_WRITE;
                  end if;

               when S_WRITE =>                                     -- 12 x 00, A1 A1 A1, FB/F8, data, CRC, FF
                  eng_wr <= '1';
                  cnt <= cnt + 1;
                  case wph is
                     when "000" =>
                        eng_wd <= '0' & X"00";
                        if cnt = 11 then wph <= "001"; cnt <= (others => '0'); end if;
                     when "001" =>
                        eng_wd <= '1' & X"A1";
                        if cnt = 2 then wph <= "010"; end if;
                     when "010" =>
                        if cmd(0) = '1' then nb := X"F8"; else nb := X"FB"; end if;
                        eng_wd <= '0' & nb;
                        crc <= crc_upd(c_crc_a1, nb);
                        wph <= "011";
                        cnt <= (others => '0');
                     when "011" =>
                        if drq = '1' then s_lost <= '1'; nb := X"00"; else nb := dr; end if;
                        eng_wd <= '0' & nb;
                        crc <= crc_upd(crc, nb);
                        if cnt + 1 = fld_len then
                           wph <= "100";
                        else
                           drq <= '1';
                        end if;
                     when "100" =>
                        eng_wd <= '0' & crc(15 downto 8);
                        wph <= "101";
                     when "101" =>
                        eng_wd <= '0' & crc(7 downto 0);
                        wph <= "110";
                     when others =>
                        eng_wd <= '0' & X"FF";
                        if cmd(4) = '1' then
                           sr <= sr + 1;
                           idx_cnt <= (others => '0');
                           st <= S_FIND;
                        else
                           st <= S_DONE;
                        end if;
                  end case;

               when S_RTRACK =>
                  if started = '1' then
                     if drq = '1' then s_lost <= '1'; end if;
                     dr <= b;
                     drq <= '1';
                  end if;

               when S_WTRACK =>                                    -- F5 = A1 mark, F6 = C2, F7 = CRC
                  if started = '1' then
                     eng_wr <= '1';
                     if crc2 = '1' then
                        eng_wd <= '0' & crc(7 downto 0);
                        crc2 <= '0';
                        last_f5 <= '0';
                        drq <= '1';
                     else
                        if drq = '1' then s_lost <= '1'; nb := X"00"; else nb := dr; end if;
                        drq <= '1';
                        last_f5 <= '0';
                        case nb is
                           when X"F5" =>
                              eng_wd <= '1' & X"A1";
                              if last_f5 = '1' then crc <= crc_upd(crc, X"A1");
                              else crc <= crc_upd(X"FFFF", X"A1"); end if;
                              last_f5 <= '1';
                           when X"F6" =>
                              eng_wd <= '0' & X"C2";
                           when X"F7" =>
                              eng_wd <= '0' & crc(15 downto 8);
                              crc2 <= '1';
                              drq <= '0';
                           when others =>
                              eng_wd <= '0' & nb;
                              crc <= crc_upd(crc, nb);
                        end case;
                     end if;
                  end if;

               when others => null;
            end case;
         end if;

         if eng_wr = '1' then
            dirty <= '1';
         end if;

         if st = S_DONE then
            busy <= '0';
            drq <= '0';
            intrq <= '1';
            st <= S_IDLE;
         end if;

         if i_reset = '1' then
            st <= S_IDLE;
            busy <= '0'; drq <= '0'; intrq <= '0';
            type1 <= '1';
            tr <= (others => '0'); sr <= X"01";
            drive <= "00"; side <= '0';
            s_rnf <= '0'; s_crc <= '0'; s_lost <= '0'; s_rtype <= '0'; s_wp <= '0';
         end if;
      end if;
   end process;

end architecture;
