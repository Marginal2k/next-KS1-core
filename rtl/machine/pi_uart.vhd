--
-- UART to the Raspberry Pi (GPIO 14 = Pi TxD -> our Rx, GPIO 15 = our Tx -> Pi RxD)
--
-- Register subset of the ZX Next UART (Next uart.vhd, Pi = uart 1), so that
-- the same code works on both: ports #xx3B with A15..A11 = 00010
--    #143B  read : Rx byte (pops the Rx FIFO; 0 when empty)
--           write: prescaler bits 6..0 (bit 7 = 0) or 13..7 (bit 7 = 1)
--    #153B  read : "01000" & prescaler bits 16..14 (uart 1 = Pi selected)
--           write: bit 4 = 1 -> prescaler bits 16..14 = bits 2..0
--    #163B  read : #18 (8N1, the only frame implemented)
--    #133B  read : status 7 break, 6 framing error, 5 0, 4 Tx empty,
--                  3 Rx 3/4 full, 2 Rx overflow, 1 Tx full, 0 Rx available
--                  (reading clears the error bits)
--           write: Tx byte
-- Baud = 28 MHz / prescaler, default 243 = 115200 (NextPi default).
-- Rx FIFO 2K bytes (one block RAM), Tx one byte buffer + shifter.
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity pi_uart is
   port (
      i_CLK    : in  std_logic;                      -- 28 MHz
      i_reset  : in  std_logic;
      i_rd     : in  std_logic;                      -- one clock per CPU read
      i_wr     : in  std_logic;                      -- one clock per CPU write
      i_reg    : in  std_logic_vector(1 downto 0);   -- A9..A8: 00 #143B, 01 #153B, 10 #163B, 11 #133B
      i_di     : in  std_logic_vector(7 downto 0);
      o_do     : out std_logic_vector(7 downto 0);
      i_rx     : in  std_logic;
      o_tx     : out std_logic
   );
end entity;

architecture rtl of pi_uart is

   signal prescaler  : unsigned(16 downto 0) := to_unsigned(243, 17);

   -- Rx
   type mem_t is array (0 to 2047) of std_logic_vector(7 downto 0);
   signal mem        : mem_t;
   signal wr_ptr     : unsigned(10 downto 0) := (others => '0');
   signal rd_ptr     : unsigned(10 downto 0) := (others => '0');
   signal rx_q       : std_logic_vector(7 downto 0) := (others => '0');
   signal rx_s       : std_logic_vector(2 downto 0) := (others => '1');
   signal rx_busy    : std_logic := '0';
   signal rx_cnt     : unsigned(16 downto 0) := (others => '0');
   signal rx_bit     : unsigned(3 downto 0) := (others => '0');
   signal rx_sh      : std_logic_vector(7 downto 0) := (others => '0');
   signal rx_low     : unsigned(4 downto 0) := (others => '0');   -- frames with stop bit 0 (break)
   signal err_frame  : std_logic := '0';
   signal err_break  : std_logic := '0';
   signal err_over   : std_logic := '0';
   signal rx_avail   : std_logic;
   signal rx_used    : unsigned(10 downto 0);

   -- Tx
   signal tx_buf     : std_logic_vector(7 downto 0) := (others => '0');
   signal tx_full    : std_logic := '0';
   signal tx_busy    : std_logic := '0';
   signal tx_cnt     : unsigned(16 downto 0) := (others => '0');
   signal tx_bit     : unsigned(3 downto 0) := (others => '0');
   signal tx_sh      : std_logic_vector(9 downto 0) := (others => '1');

begin

   rx_avail <= '0' when wr_ptr = rd_ptr else '1';
   rx_used  <= wr_ptr - rd_ptr;

   o_tx <= tx_sh(0);

   o_do <= rx_q when i_reg = "00" and rx_avail = '1' else
           X"00" when i_reg = "00" else
           "01000" & std_logic_vector(prescaler(16 downto 14)) when i_reg = "01" else
           X"18" when i_reg = "10" else
           err_break & err_frame & '0' & (not tx_full and not tx_busy) & (rx_used(10) and rx_used(9)) & err_over & tx_full & rx_avail;

   -- FIFO block RAM
   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         rx_q <= mem(to_integer(rd_ptr));
         if rx_busy = '1' and rx_bit = 9 and rx_cnt = 0 and rx_s(2) = '1' and (wr_ptr + 1) /= rd_ptr then
            mem(to_integer(wr_ptr)) <= rx_sh;
         end if;
      end if;
   end process;

   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         rx_s <= rx_s(1 downto 0) & i_rx;

         if i_reset = '1' then
            prescaler <= to_unsigned(243, 17);
            wr_ptr <= (others => '0');
            rd_ptr <= (others => '0');
            rx_busy <= '0';
            err_frame <= '0';
            err_break <= '0';
            err_over <= '0';
            tx_full <= '0';
            tx_busy <= '0';
            tx_sh <= (others => '1');
         else
            -- CPU access
            if i_wr = '1' then
               case i_reg is
                  when "00" =>
                     if i_di(7) = '0' then
                        prescaler(6 downto 0) <= unsigned(i_di(6 downto 0));
                     else
                        prescaler(13 downto 7) <= unsigned(i_di(6 downto 0));
                     end if;
                  when "01" =>
                     if i_di(4) = '1' then
                        prescaler(16 downto 14) <= unsigned(i_di(2 downto 0));
                     end if;
                  when "11" =>
                     if tx_full = '0' then
                        tx_buf <= i_di;
                        tx_full <= '1';
                     end if;
                  when others => null;
               end case;
            end if;
            if i_rd = '1' then
               if i_reg = "00" and rx_avail = '1' then
                  rd_ptr <= rd_ptr + 1;
               end if;
               if i_reg = "11" then
                  err_frame <= '0';
                  err_break <= '0';
                  err_over <= '0';
               end if;
            end if;

            -- receiver: sample in the middle of each bit
            if rx_busy = '0' then
               if rx_s(2) = '1' and rx_s(1) = '0' then           -- start bit edge
                  rx_busy <= '1';
                  rx_cnt <= '0' & prescaler(16 downto 1);
                  rx_bit <= (others => '0');
               end if;
            elsif rx_cnt /= 0 then
               rx_cnt <= rx_cnt - 1;
            else
               rx_cnt <= prescaler - 1;
               rx_bit <= rx_bit + 1;
               if rx_bit = 0 then
                  if rx_s(2) = '1' then                          -- glitch, not a start bit
                     rx_busy <= '0';
                  end if;
               elsif rx_bit <= 8 then
                  rx_sh <= rx_s(2) & rx_sh(7 downto 1);
               else                                              -- stop bit
                  rx_busy <= '0';
                  if rx_s(2) = '1' then
                     rx_low <= (others => '0');
                     if (wr_ptr + 1) /= rd_ptr then
                        wr_ptr <= wr_ptr + 1;
                     else
                        err_over <= '1';
                     end if;
                  else
                     err_frame <= '1';
                     if rx_sh = X"00" then
                        if rx_low /= 31 then rx_low <= rx_low + 1; end if;
                        if rx_low >= 2 then err_break <= '1'; end if;
                     end if;
                  end if;
               end if;
            end if;

            -- transmitter
            if tx_busy = '0' then
               if tx_full = '1' then
                  tx_sh <= '1' & tx_buf & '0';
                  tx_full <= '0';
                  tx_busy <= '1';
                  tx_cnt <= prescaler - 1;
                  tx_bit <= (others => '0');
               end if;
            elsif tx_cnt /= 0 then
               tx_cnt <= tx_cnt - 1;
            else
               tx_cnt <= prescaler - 1;
               tx_sh <= '1' & tx_sh(9 downto 1);
               if tx_bit = 9 then
                  tx_busy <= '0';
               else
                  tx_bit <= tx_bit + 1;
               end if;
            end if;
         end if;
      end if;
   end process;

end architecture;
