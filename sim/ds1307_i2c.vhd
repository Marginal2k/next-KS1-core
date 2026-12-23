--
-- DS1307 model on an open drain I2C bus, for simulation only.
--
-- * device address #D0/#D1, 64 bytes, register pointer wraps at 64
-- * the time does not run; g_init sets registers 0..7
-- * every byte written is reported
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ds1307_i2c is
   generic
   (
      -- sec min hour dow date month year control
      g_init : std_logic_vector(63 downto 0) := X"5859230303122600"
   );
   port
   (
      scl   : in  std_logic;
      sda   : in  std_logic;
      sda_o : out std_logic       -- '0' pulls the line low
   );
end entity;

architecture sim of ds1307_i2c is
begin

   process
      type mem_t is array (0 to 63) of natural range 0 to 255;
      variable mem   : mem_t;
      type st_t is (IDLE, DEV, REG, WR, RD);
      variable st    : st_t := IDLE;
      variable bitn  : natural := 0;
      variable sh    : natural range 0 to 255 := 0;
      variable ptr   : natural range 0 to 63 := 0;
      variable ack   : boolean := false;
      variable scl_d : std_logic := '1';
      variable sda_d : std_logic := '1';

      function hex2 (v : natural) return string is
         constant d : string(1 to 16) := "0123456789ABCDEF";
      begin
         return d(v / 16 + 1) & d(v mod 16 + 1);
      end function;
   begin
      for i in 0 to 7 loop
         mem(i) := to_integer(unsigned(g_init(63 - 8 * i downto 56 - 8 * i)));
      end loop;
      for i in 8 to 63 loop
         mem(i) := i;                          -- RAM: its own address
      end loop;
      mem(62) := 16#5A#; mem(63) := 16#58#;    -- "ZX" as the Next leaves it
      sda_o <= '1';

      loop
         wait on scl, sda;
         -- the bus lines are resolved through 'and'; compare with the last levels
         if scl = '1' and scl_d = '1' and sda /= sda_d then
            if sda = '0' then                  -- START / repeated START
               st := DEV; bitn := 0; ack := false;
            else                               -- STOP
               st := IDLE;
            end if;
            sda_o <= '1';

         elsif scl = '1' and scl_d = '0' then  -- rising SCL
            if st = DEV or st = REG or st = WR then
               if bitn < 8 then
                  if sda = '1' then sh := (sh * 2 + 1) mod 256; else sh := (sh * 2) mod 256; end if;
                  bitn := bitn + 1;
               end if;
            elsif st = RD and bitn = 9 then
               if sda = '1' then st := IDLE; end if;   -- NACK: done
            end if;

         elsif scl = '0' and scl_d = '1' then  -- falling SCL
            if (st = DEV or st = REG or st = WR) and bitn = 8 and not ack then
               ack := true;
               case st is
                  when DEV =>
                     if sh / 2 = 16#68# then
                        sda_o <= '0';
                        if sh mod 2 = 1 then st := RD; bitn := 0; else st := REG; end if;
                     else
                        st := IDLE; ack := false;
                     end if;
                  when REG =>
                     ptr := sh mod 64;
                     sda_o <= '0';
                     st := WR;
                  when others =>
                     mem(ptr) := sh;
                     report "ds1307: write " & hex2(ptr) & " = " & hex2(sh);
                     ptr := (ptr + 1) mod 64;
                     sda_o <= '0';
               end case;
            elsif ack then                     -- end of our ACK clock
               ack := false;
               bitn := 0;
               sda_o <= '1';
               if st = RD then                 -- first byte out
                  sh := mem(ptr); ptr := (ptr + 1) mod 64;
                  if sh >= 128 then sda_o <= '1'; else sda_o <= '0'; end if;
                  sh := (sh * 2) mod 256;
                  bitn := 1;
               end if;
            elsif st = RD then
               if bitn < 8 then
                  if sh >= 128 then sda_o <= '1'; else sda_o <= '0'; end if;
                  sh := (sh * 2) mod 256;
                  bitn := bitn + 1;
               elsif bitn = 8 then             -- master's ACK clock
                  sda_o <= '1';
                  bitn := 9;
               else                            -- ACK seen: next byte
                  sh := mem(ptr); ptr := (ptr + 1) mod 64;
                  if sh >= 128 then sda_o <= '1'; else sda_o <= '0'; end if;
                  sh := (sh * 2) mod 256;
                  bitn := 1;
               end if;
            end if;
         end if;

         scl_d := scl;
         sda_d := sda;
      end loop;
   end process;

end architecture;
