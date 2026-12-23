--
-- SPI slave for the Raspberry Pi on SPI0 CE1 (GPIO 7), mode 0, MSB first.
-- SCLK up to ~4 MHz (the pins are sampled with the 28 MHz clock). It gives the
-- Pi the WD1793 track buffer (fdc_wd.vhd). A transfer = CE1 low, command byte,
-- arguments, CE1 high:
--
--   01                 status: the next bytes read are
--                      flags (bit 0 need, 1 buffer valid, 2 dirty, 3 busy, 7..5 = 101),
--                      head drive (1..0) | buffer drive (5..4), head cylinder,
--                      buffer cylinder, disks (3..0) | write protect (7..4), #5A
--   02 AH AL {M D}...  write buffer words from address AH:AL (bit 13 = side),
--                      M bit 0 = mark (A1 with a missing clock), D = byte
--   03 AH AL xx {M D}..read buffer words (one dummy byte first)
--   04 DRV CYL LH LL [LH1 LL1]  the buffer now holds drive DRV cylinder CYL, LH:LL bytes
--                      per side (LH1:LL1: side 1 when it differs)
--   05                 buffer not valid (send before 02)
--   06                 clean: dirty := 0 (send before saving with 03)
--   07 DWP             disks inserted (3..0), write protected (7..4)
--   08 AH AL {D}...    as 02 with M = 0 for every byte: half the bytes; the
--                      few marks then go with short 02 transfers
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity pi_spi is
   port (
      i_CLK          : in  std_logic;
      i_reset        : in  std_logic;

      i_cs_n         : in  std_logic;
      i_sclk         : in  std_logic;
      i_mosi         : in  std_logic;
      o_miso         : out std_logic;
      o_miso_en      : out std_logic;

      o_req          : out std_logic;
      o_we           : out std_logic;
      o_addr         : out std_logic_vector(13 downto 0);
      o_wd           : out std_logic_vector(8 downto 0);
      i_rd           : in  std_logic_vector(8 downto 0);
      i_ack          : in  std_logic;
      o_inval        : out std_logic;
      o_load         : out std_logic;
      o_drive        : out std_logic_vector(1 downto 0);
      o_cyl          : out std_logic_vector(7 downto 0);
      o_len          : out std_logic_vector(12 downto 0);
      o_len1         : out std_logic_vector(12 downto 0);
      o_len1_set     : out std_logic;
      o_disks        : out std_logic_vector(3 downto 0);
      o_wp           : out std_logic_vector(3 downto 0);
      o_clean        : out std_logic;

      i_need         : in  std_logic;
      i_valid        : in  std_logic;
      i_dirty        : in  std_logic;
      i_busy         : in  std_logic;
      i_drive        : in  std_logic_vector(1 downto 0);
      i_cyl          : in  std_logic_vector(7 downto 0);
      i_buf_drive    : in  std_logic_vector(1 downto 0);
      i_buf_cyl      : in  std_logic_vector(7 downto 0)
   );
end entity;

architecture rtl of pi_spi is

   signal cs_s       : std_logic_vector(2 downto 0) := (others => '1');
   signal sclk_s     : std_logic_vector(2 downto 0) := (others => '0');
   signal mosi_s     : std_logic_vector(1 downto 0) := (others => '0');

   signal bitn       : unsigned(2 downto 0) := (others => '0');
   signal rx_sr      : std_logic_vector(6 downto 0) := (others => '0');
   signal tx_sr      : std_logic_vector(7 downto 0) := (others => '0');
   signal bytes      : unsigned(2 downto 0) := (others => '0');   -- saturates at 7
   signal odd        : std_logic := '0';                         -- data phase: next byte is D
   signal cmd        : std_logic_vector(7 downto 0) := (others => '0');
   signal snap       : std_logic_vector(39 downto 0) := (others => '0');

   signal addr       : unsigned(13 downto 0) := (others => '0');
   signal hi         : std_logic := '0';
   signal req        : std_logic := '0';
   signal we         : std_logic := '0';
   signal wd         : std_logic_vector(8 downto 0) := (others => '0');
   signal word       : std_logic_vector(8 downto 0) := (others => '0');
   signal inc_after  : std_logic := '0';

   signal drv        : std_logic_vector(1 downto 0) := "00";
   signal cyl        : std_logic_vector(7 downto 0) := (others => '0');
   signal lenh       : std_logic_vector(4 downto 0) := (others => '0');
   signal disks      : std_logic_vector(3 downto 0) := (others => '0');
   signal wp         : std_logic_vector(3 downto 0) := (others => '0');
   signal load       : std_logic := '0';
   signal inval      : std_logic := '0';
   signal clean      : std_logic := '0';
   signal len        : std_logic_vector(12 downto 0) := (others => '0');
   signal len1       : std_logic_vector(12 downto 0) := (others => '0');
   signal len1_set   : std_logic := '0';

begin

   o_miso    <= tx_sr(7);
   o_miso_en <= not cs_s(1);
   o_req     <= req;
   o_we      <= we;
   o_addr    <= std_logic_vector(addr);
   o_wd      <= wd;
   o_inval   <= inval;
   o_load    <= load;
   o_drive   <= drv;
   o_cyl     <= cyl;
   o_len     <= len;
   o_len1    <= len1;
   o_len1_set <= len1_set;
   o_disks   <= disks;
   o_wp      <= wp;
   o_clean   <= clean;

   process (i_CLK)
      variable rx    : std_logic_vector(7 downto 0);
      variable nx    : std_logic_vector(7 downto 0);
      variable c     : std_logic_vector(7 downto 0);
   begin
      if rising_edge(i_CLK) then
         cs_s <= cs_s(1 downto 0) & i_cs_n;
         sclk_s <= sclk_s(1 downto 0) & i_sclk;
         mosi_s <= mosi_s(0) & i_mosi;
         load <= '0';
         inval <= '0';
         clean <= '0';
         len1_set <= '0';

         -- buffer access
         if req = '1' and i_ack = '1' then
            req <= '0';
            if we = '0' then
               word <= i_rd;
            end if;
            if inc_after = '1' then
               addr <= addr + 1;
            end if;
         end if;

         if cs_s(1) = '1' then
            bitn <= (others => '0');
            bytes <= (others => '0');
            odd <= '0';
            tx_sr <= X"00";
         elsif sclk_s(2) = '0' and sclk_s(1) = '1' then           -- rising edge
            bitn <= bitn + 1;
            rx_sr <= rx_sr(5 downto 0) & mosi_s(1);
            tx_sr <= tx_sr(6 downto 0) & '0';
            if bitn = 7 then
               rx := rx_sr & mosi_s(1);
               nx := X"00";
               if bytes /= 7 then bytes <= bytes + 1; end if;
               if bytes = 0 then
                  c := rx;
                  cmd <= rx;
                  snap <= i_buf_cyl & i_cyl & "00" & i_buf_drive & "00" & i_drive &
                          "101" & "0" & i_busy & i_dirty & i_valid & i_need & wp & disks;
                  case rx is
                     when X"01" =>
                        nx := "1010" & i_busy & i_dirty & i_valid & i_need;
                     when X"05" => inval <= '1';
                     when X"06" => clean <= '1';
                     when others => null;
                  end case;
               else
                  c := cmd;
                  case c is
                     when X"01" =>                                  -- status
                        case to_integer(bytes) is
                           when 1 => nx := snap(23 downto 16);
                           when 2 => nx := snap(31 downto 24);
                           when 3 => nx := snap(39 downto 32);
                           when 4 => nx := snap(7 downto 0);
                           when 5 => nx := X"5A";
                           when others => null;
                        end case;
                     when X"02" | X"03" | X"08" =>                  -- buffer
                        if bytes = 1 then
                           addr(13 downto 8) <= unsigned(rx(5 downto 0));
                        elsif bytes = 2 then
                           addr(7 downto 0) <= unsigned(rx);
                           odd <= '0';
                           if c = X"03" then                         -- first word
                              req <= '1'; we <= '0'; inc_after <= '0';
                           end if;
                        elsif c = X"08" then                         -- byte = word, no mark
                           wd <= '0' & rx;
                           req <= '1'; we <= '1'; inc_after <= '1';
                        elsif c = X"02" then
                           if odd = '0' then
                              hi <= rx(0);
                           else
                              wd <= hi & rx;
                              req <= '1'; we <= '1'; inc_after <= '1';
                           end if;
                           odd <= not odd;
                        else
                           -- read: the byte after the dummy is M, then D, M, D...
                           if bytes = 3 then
                              nx := "0000000" & word(8);
                              odd <= '1';
                           elsif odd = '1' then
                              nx := word(7 downto 0);
                              addr <= addr + 1;
                              req <= '1'; we <= '0'; inc_after <= '0';
                              odd <= '0';
                           else
                              nx := "0000000" & word(8);
                              odd <= '1';
                           end if;
                        end if;
                     when X"04" =>
                        case to_integer(bytes) is
                           when 1 => drv <= rx(1 downto 0);
                           when 2 => cyl <= rx;
                           when 3 => lenh <= rx(4 downto 0);
                           when 4 => len <= lenh & rx; load <= '1';
                           when 5 => lenh <= rx(4 downto 0);
                           when 6 => len1 <= lenh & rx; len1_set <= '1';
                           when others => null;
                        end case;
                     when X"07" =>
                        if bytes = 1 then
                           disks <= rx(3 downto 0);
                           wp <= rx(7 downto 4);
                        end if;
                     when others => null;
                  end case;
               end if;
               tx_sr <= nx;
            end if;
         end if;

         if i_reset = '1' then
            req <= '0';
            disks <= (others => '0');
         end if;
      end if;
   end process;

end architecture;
