--
-- Gluk CMOS clock (MC146818 at #EFF7 / #DFF7 / #BFF7) backed by the DS1307
-- of the ZX Next over I2C.
--
-- * registers 00..3F as seen by the cpu:
--     00 sec, 02 min, 04 hour, 06 day of week, 07 date, 08 month, 09 year
--       shadow copies of DS1307 0..6, BCD inside; read and written in binary
--       when bit 2 of register B is set (as on the MC146818)
--     01, 03, 05 (alarms), 0A (bits 6:0), 0B: kept here only
--     0A bit 7 = UIP while the shadow time is being refreshed
--     0C = 00 (no interrupts), 0D = 80 (battery good)
--     0E..3F: CMOS memory, kept in DS1307 RAM 08..39 (50 bytes); DS1307
--       3E..3F are left alone (the Next RTC.SYS keeps its "ZX" mark there)
-- * DS1307 3A..3D: the core's own settings (i_cfg / o_cfg, byte 0 = 3A):
--   read with the rest after reset (o_cfg_ready), written by i_cfg_we
--   (o_cfg_busy until all four are written)
--   registers 40..FF read as FF
-- * 24 hour mode only (register B resets to 02)
-- * after reset all 64 bytes of the DS1307 are read once; while the cpu is
--   using these ports (the last access less than ~2 s ago) the time is read
--   again every ~0.25 s, and every byte the cpu writes goes to the DS1307
--   right away
-- * the I2C bus is shared with the Next bit-bang ports #103B/#113B; a
--   transfer starts only while the cpu has both lines released
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity gluk_rtc is
   generic
   (
      g_clk_khz      : natural := 28000
   );
   port
   (
      i_CLK          : in  std_logic;
      i_reset        : in  std_logic;

      -- cpu side (i_access: any access to #DFF7 / #BFF7 this cycle)
      i_access       : in  std_logic;
      i_a            : in  std_logic_vector(7 downto 0);
      i_wr           : in  std_logic;                       -- one cycle
      i_di           : in  std_logic_vector(7 downto 0);
      o_do           : out std_logic_vector(7 downto 0);

      -- i2c: open drain outputs ('0' pulls low), line state in
      i_cpu_scl      : in  std_logic;                       -- what the cpu drives
      i_cpu_sda      : in  std_logic;
      i_scl          : in  std_logic;
      i_sda          : in  std_logic;
      o_scl          : out std_logic;
      o_sda          : out std_logic;

      -- settings in DS1307 3A..3D
      i_cfg_we       : in  std_logic := '0';                -- one cycle: store i_cfg
      i_cfg          : in  std_logic_vector(31 downto 0) := (others => '0');
      o_cfg          : out std_logic_vector(31 downto 0);
      o_cfg_ready    : out std_logic;                       -- o_cfg read from the DS1307
      o_cfg_busy     : out std_logic
   );
end entity;

architecture rtl of gluk_rtc is

   type ram_t is array (0 to 63) of std_logic_vector(7 downto 0);
   signal regs          : ram_t := (others => (others => '0'));   -- 00..3F, time kept BCD (distributed ram)
   signal reg_a         : std_logic_vector(6 downto 0) := "0100110";
   signal reg_b         : std_logic_vector(7 downto 0) := X"02";
   signal ram_we        : std_logic;
   signal ram_wa        : natural range 0 to 63;
   signal ram_wd        : std_logic_vector(7 downto 0);
   signal seq_we        : std_logic := '0';                    -- sequencer store request
   signal seq_wa        : natural range 0 to 63 := 0;
   signal seq_wd        : std_logic_vector(7 downto 0) := (others => '0');
   signal cpu_wd        : std_logic_vector(7 downto 0);
   signal cpu_we        : std_logic;
   signal dirty         : std_logic_vector(63 downto 0) := (others => '0');   -- by DS1307 address
   signal uip           : std_logic := '0';
   type cfg_t is array (0 to 3) of std_logic_vector(7 downto 0);
   signal cfg_r         : cfg_t := (others => (others => '0'));

   -- quarter of an I2C bit: ~80 kHz bus
   constant c_quarter   : natural := g_clk_khz / 320;
   signal q_cnt         : natural range 0 to c_quarter := 0;
   signal q_tick        : std_logic := '0';

   -- byte engine
   type eng_t is (E_IDLE, E_START, E_STOP, E_BITS);
   signal eng           : eng_t := E_IDLE;
   signal eng_ph        : unsigned(1 downto 0) := (others => '0');
   signal eng_bit       : natural range 0 to 8 := 0;
   signal eng_sh        : std_logic_vector(8 downto 0) := (others => '1');   -- 8 data + ack, msb first
   signal eng_rd        : std_logic_vector(8 downto 0) := (others => '1');
   signal scl_o         : std_logic := '1';
   signal sda_o         : std_logic := '1';

   -- sequencer
   type seq_t is (S_IDLE, S_START, S_DEVW, S_ADDR, S_RESTART, S_DEVR, S_READ, S_WDATA, S_STOP, S_GAP);
   signal seq           : seq_t := S_IDLE;
   signal seq_read      : std_logic := '0';                    -- read burst or single write
   signal seq_addr      : unsigned(5 downto 0) := (others => '0');
   signal seq_last      : unsigned(5 downto 0) := (others => '0');
   signal seq_data      : std_logic_vector(7 downto 0) := (others => '0');
   signal init_done     : std_logic := '0';

   signal active_cnt    : unsigned(4 downto 0) := (others => '0');   -- 1/16 s steps
   signal tick_cnt      : natural range 0 to g_clk_khz * 1000 / 16 := 0;
   signal tick16        : std_logic := '0';
   signal poll_cnt      : unsigned(1 downto 0) := (others => '0');
   signal poll_req      : std_logic := '0';
   signal idle_cnt      : unsigned(3 downto 0) := (others => '0');   -- quarters with the cpu lines released

   function bcd2bin (v : std_logic_vector(7 downto 0)) return std_logic_vector is
      variable t, u : natural;
   begin
      t := to_integer(unsigned(v(7 downto 4)));
      u := to_integer(unsigned(v(3 downto 0)));
      return std_logic_vector(to_unsigned((t * 10 + u) mod 256, 8));
   end function;

   function bin2bcd (v : std_logic_vector(7 downto 0)) return std_logic_vector is
      variable n : natural;
   begin
      n := to_integer(unsigned(v(6 downto 0))) mod 100;
      return std_logic_vector(to_unsigned(n / 10, 4)) & std_logic_vector(to_unsigned(n mod 10, 4));
   end function;

   -- cpu register -> DS1307 address (64 = none)
   function reg2ds (a : natural) return natural is
   begin
      case a is
         when 16#00# => return 0;
         when 16#02# => return 1;
         when 16#04# => return 2;
         when 16#06# => return 3;
         when 16#07# => return 4;
         when 16#08# => return 5;
         when 16#09# => return 6;
         when 16#0E# to 16#3F# => return a - 16#0E# + 8;
         when others => return 64;
      end case;
   end function;

   -- DS1307 address -> cpu register (64 = none)
   function ds2reg (d : natural) return natural is
   begin
      case d is
         when 0 => return 16#00#;
         when 1 => return 16#02#;
         when 2 => return 16#04#;
         when 3 => return 16#06#;
         when 4 => return 16#07#;
         when 5 => return 16#08#;
         when 6 => return 16#09#;
         when 8 to 57 => return d - 8 + 16#0E#;
         when others => return 64;
      end case;
   end function;

   function is_time (a : natural) return boolean is
   begin
      return a = 0 or a = 2 or a = 4 or a = 6 or a = 7 or a = 8 or a = 9;
   end function;

   function lowest (v : std_logic_vector(63 downto 0)) return natural is
   begin
      for i in 0 to 63 loop
         if v(i) = '1' then return i; end if;
      end loop;
      return 64;
   end function;

begin

   -- cpu read

   process (i_a, regs, uip, reg_a, reg_b)
      variable a : natural range 0 to 63;
   begin
      a := to_integer(unsigned(i_a(5 downto 0)));
      if i_a(7 downto 6) /= "00" then
         o_do <= X"FF";
      elsif a = 16#0A# then
         o_do <= uip & reg_a;
      elsif a = 16#0B# then
         o_do <= reg_b;
      elsif a = 16#0C# then
         o_do <= X"00";
      elsif a = 16#0D# then
         o_do <= X"80";
      elsif is_time(a) and reg_b(2) = '1' then
         o_do <= bcd2bin(regs(a));
      else
         o_do <= regs(a);
      end if;
   end process;

   -- one write port: the cpu wins, a sequencer store waits a cycle

   cpu_wd <= bin2bcd(i_di) when is_time(to_integer(unsigned(i_a(5 downto 0)))) and reg_b(2) = '1' else i_di;
   cpu_we <= '1' when i_wr = '1' and i_a(7 downto 6) = "00" else '0';

   o_cfg <= cfg_r(3) & cfg_r(2) & cfg_r(1) & cfg_r(0);
   o_cfg_ready <= init_done;
   o_cfg_busy <= dirty(58) or dirty(59) or dirty(60) or dirty(61);

   ram_we <= cpu_we or seq_we;
   ram_wa <= to_integer(unsigned(i_a(5 downto 0))) when cpu_we = '1' else seq_wa;
   ram_wd <= cpu_wd when cpu_we = '1' else seq_wd;

   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         if ram_we = '1' then
            regs(ram_wa) <= ram_wd;
         end if;
      end if;
   end process;

   o_scl <= scl_o;
   o_sda <= sda_o;

   process (i_CLK)
      variable a, d : natural;
      variable v    : std_logic_vector(7 downto 0);
   begin
      if rising_edge(i_CLK) then

         -- timers

         q_tick <= '0';
         if q_cnt = 0 then
            q_cnt <= c_quarter - 1;
            q_tick <= '1';
         else
            q_cnt <= q_cnt - 1;
         end if;

         tick16 <= '0';
         if tick_cnt = 0 then
            tick_cnt <= g_clk_khz * 1000 / 16 - 1;
            tick16 <= '1';
         else
            tick_cnt <= tick_cnt - 1;
         end if;

         if i_access = '1' then
            active_cnt <= (others => '1');
         elsif tick16 = '1' and active_cnt /= 0 then
            active_cnt <= active_cnt - 1;
         end if;

         if tick16 = '1' then
            poll_cnt <= poll_cnt + 1;
            if poll_cnt = "11" and active_cnt /= 0 then
               poll_req <= '1';
            end if;
         end if;

         if q_tick = '1' then
            if i_cpu_scl = '1' and i_cpu_sda = '1' then
               if idle_cnt /= "1111" then idle_cnt <= idle_cnt + 1; end if;
            else
               idle_cnt <= (others => '0');
            end if;
         end if;

         -- cpu writes (the ram is written by the process above)

         if cpu_we = '0' then
            seq_we <= '0';                             -- a pending store went in this cycle
         end if;

         if i_reset = '1' then
            reg_a <= "0100110";
            reg_b <= X"02";
         elsif cpu_we = '1' then
            a := to_integer(unsigned(i_a(5 downto 0)));
            if a = 16#0A# then
               reg_a <= i_di(6 downto 0);
            elsif a = 16#0B# then
               reg_b <= i_di(7 downto 2) & '1' & i_di(0);   -- 24 hour mode only
            end if;
            d := reg2ds(a);
            if d /= 64 then
               dirty(d) <= '1';
            end if;
         end if;

         -- byte engine: START, STOP or 9 bits (8 + ack) per command

         if q_tick = '1' then
            case eng is
               when E_IDLE =>
                  null;
               when E_START =>                         -- (repeated) start: SDA falls while SCL is high
                  case eng_ph is
                     when "00" => sda_o <= '1';
                     when "01" => scl_o <= '1';
                     when "10" => sda_o <= '0';
                     when others => scl_o <= '0'; eng <= E_IDLE;
                  end case;
                  eng_ph <= eng_ph + 1;
               when E_STOP =>                          -- SDA rises while SCL is high
                  case eng_ph is
                     when "00" => sda_o <= '0';
                     when "01" => scl_o <= '1';
                     when "10" => sda_o <= '1';
                     when others => eng <= E_IDLE;
                  end case;
                  eng_ph <= eng_ph + 1;
               when E_BITS =>
                  case eng_ph is
                     when "00" => sda_o <= eng_sh(8 - eng_bit);   -- SCL is low
                     when "01" => scl_o <= '1';
                     when "10" => eng_rd(8 - eng_bit) <= i_sda;
                     when others =>
                        scl_o <= '0';
                        if eng_bit = 8 then
                           eng <= E_IDLE;
                        else
                           eng_bit <= eng_bit + 1;
                        end if;
                  end case;
                  eng_ph <= eng_ph + 1;
            end case;
         end if;

         -- sequencer

         if i_reset = '1' then
            seq <= S_IDLE;
            eng <= E_IDLE;
            scl_o <= '1';
            sda_o <= '1';
            uip <= '0';
            init_done <= '0';
            poll_req <= '0';
            dirty <= (others => '0');
         elsif eng = E_IDLE and q_tick = '0' then
            case seq is

               when S_IDLE =>
                  if idle_cnt = "1111" and i_scl = '1' and i_sda = '1' then
                     d := lowest(dirty);
                     if init_done = '0' then
                        seq_read <= '1';
                        seq_addr <= (others => '0');
                        seq_last <= (others => '1');
                        seq <= S_START;
                     elsif d /= 64 then
                        dirty(d) <= '0';
                        seq_read <= '0';
                        seq_addr <= to_unsigned(d, 6);
                        if d >= 58 and d <= 61 then
                           v := cfg_r(d - 58);
                        else
                           a := ds2reg(d);
                           v := regs(a);
                        end if;
                        if d = 0 then v(7) := '0'; end if;          -- clock running
                        if d = 2 then v(7 downto 6) := "00"; end if; -- 24 hour mode
                        seq_data <= v;
                        seq <= S_START;
                     elsif poll_req = '1' and reg_b(7) = '0' then
                        poll_req <= '0';
                        seq_read <= '1';
                        seq_addr <= (others => '0');
                        seq_last <= to_unsigned(6, 6);
                        uip <= '1';
                        seq <= S_START;
                     end if;
                  end if;

               when S_START =>
                  eng <= E_START; eng_ph <= "00";
                  seq <= S_DEVW;

               when S_DEVW =>
                  eng <= E_BITS; eng_ph <= "00"; eng_bit <= 0;
                  eng_sh <= X"D0" & '1';
                  seq <= S_ADDR;

               when S_ADDR =>
                  eng <= E_BITS; eng_ph <= "00"; eng_bit <= 0;
                  eng_sh <= "00" & std_logic_vector(seq_addr) & '1';
                  if seq_read = '1' then seq <= S_RESTART; else seq <= S_WDATA; end if;

               when S_WDATA =>
                  eng <= E_BITS; eng_ph <= "00"; eng_bit <= 0;
                  eng_sh <= seq_data & '1';
                  seq <= S_STOP;

               when S_RESTART =>
                  eng <= E_START; eng_ph <= "00";
                  seq <= S_DEVR;

               when S_DEVR =>
                  eng <= E_BITS; eng_ph <= "00"; eng_bit <= 0;
                  eng_sh <= X"D1" & '1';
                  seq_data <= (others => '0');
                  seq <= S_READ;
                  seq_addr <= seq_addr - 1;            -- S_READ stores the previous byte first

               when S_READ =>
                  -- store the byte the last command read (none after S_DEVR)
                  if seq_data = X"01" then
                     a := ds2reg(to_integer(seq_addr));
                     d := to_integer(seq_addr);
                     v := eng_rd(8 downto 1);
                     if a /= 64 and dirty(d) = '0' then
                        if d = 0 then v(7) := '0'; end if;
                        if d = 2 then v(7 downto 6) := "00"; end if;
                        seq_we <= '1';
                        seq_wa <= a;
                        seq_wd <= v;
                     elsif d >= 58 and d <= 61 and dirty(d) = '0' then
                        cfg_r(d - 58) <= v;
                     end if;
                  end if;
                  if seq_data = X"01" and seq_addr = seq_last then
                     seq <= S_STOP;
                  else
                     seq_data <= X"01";
                     seq_addr <= seq_addr + 1;
                     eng <= E_BITS; eng_ph <= "00"; eng_bit <= 0;
                     if seq_addr + 1 = seq_last then
                        eng_sh <= X"FF" & '1';         -- last byte: NACK
                     else
                        eng_sh <= X"FF" & '0';         -- ACK
                     end if;
                  end if;

               when S_STOP =>
                  eng <= E_STOP; eng_ph <= "00";
                  init_done <= '1';
                  seq <= S_GAP;

               when S_GAP =>
                  uip <= '0';
                  scl_o <= '1';
                  sda_o <= '1';
                  seq <= S_IDLE;

            end case;
         end if;

         -- settings to store: after the sequencer, so that a dirty bit set here wins
         if i_cfg_we = '1' and i_reset = '0' then
            for k in 0 to 3 loop
               cfg_r(k) <= i_cfg(8 * k + 7 downto 8 * k);
            end loop;
            dirty(61 downto 58) <= "1111";
         end if;

      end if;
   end process;

end architecture;
