--
-- next-KS1-core : General Sound (ZXM-GeneralSound compatible)
--
-- Port logic, flags, paging and DAC follow the ZXM-GeneralSound CPLD
-- (Mick Laboratory, zxm_generalsound.tdf v1.02, EPM7128), which replicates
-- the X-Trade General Sound (1997):
--
--   ZX side   #xxB3 r: GS data (clears the data flag)  w: data to GS (sets it)
--             #xxBB r: status, bit 7 data flag, bit 0 command flag
--                   w: command to GS (sets the command flag)
--             #xx33 w: bit 4 = 1 disables the card (0 after reset)
--   GS side   ports decoded on A3..A0 (mirrored every 16):
--             #0 w page (6 bits, 32K pages at #8000; page 0 = ROM)
--             #1 r command     #2 r data from ZX (clears the data flag)
--             #3 w data to ZX (sets the data flag)
--             #4 r status (bit 7 data flag, bit 0 command flag)
--             #5 any access clears the command flag
--             #6..#9 w volume of DAC 0..3 (6 bits)
--             #A any access: data flag := not page bit 0
--             #B any access: command flag := bit 5 of volume 3
--             #E w ROM bank (bits 1:0) and ROM off (bit 7)
--   memory    #0000-#3FFF ROM (bank #E), #4000-#7FFF RAM page 1 upper half,
--             #8000-#FFFF page #0 (0 = ROM); reads of #6000-#7FFF also load
--             DAC A9:A8 (channels 0, 1 left; 2, 3 right)
--   INT       37.5 kHz (12 MHz / 320), 32 clocks of 12 MHz long
--
-- Memory goes through SRAM port A of the machine: the request is made in the
-- same 28 MHz cycle as MREQ (combinational), so read data is there for the
-- T80 at the end of T2 without a wait state. When the main cpu holds port A
-- in that cycle the request goes one cycle later and the GS cpu gets a wait.
--
-- The cpu runs at 14 MHz (ZXM-GeneralSound has 12/15/18 MHz versions).
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity gs is
   generic
   (
      g_rom_page  : natural := 5;      -- 16K SRAM page of the 32K GS ROM
      g_ram_page  : natural := 64;     -- 16K SRAM page of GS RAM offset 0
      g_ram_bits  : natural := 5       -- page register bits used: 5 = 1 MB, 4 = 512K
   );
   port
   (
      i_CLK          : in  std_logic;  -- 28 MHz
      i_reset        : in  std_logic;

      -- ZX side (one clock strobes)
      i_zx_wr        : in  std_logic;
      i_zx_rd        : in  std_logic;
      i_zx_a3        : in  std_logic;  -- 0 = #B3, 1 = #BB
      i_zx_di        : in  std_logic_vector(7 downto 0);
      o_zx_do        : out std_logic_vector(7 downto 0);   -- for the port read
      i_zx_33_wr     : in  std_logic;
      o_enabled      : out std_logic;

      -- SRAM port A, shared with the main cpu
      i_mem_free     : in  std_logic;  -- port A not used by the main cpu this cycle
      o_mem_req      : out std_logic;  -- combinational
      o_mem_addr     : out std_logic_vector(20 downto 0);
      o_mem_rd_n     : out std_logic;
      o_mem_do       : out std_logic_vector(7 downto 0);
      i_mem_di       : in  std_logic_vector(7 downto 0);

      o_L            : out unsigned(9 downto 0);
      o_R            : out unsigned(9 downto 0)
   );
end entity;

architecture rtl of gs is

   type vol_t is array (0 to 3) of unsigned(5 downto 0);
   type dac_t is array (0 to 3) of std_logic_vector(7 downto 0);

   -- clocks
   signal cen_p, cen_n  : std_logic := '0';
   signal ph            : std_logic := '0';
   signal acc12         : unsigned(2 downto 0) := (others => '0');
   signal int_cnt       : unsigned(8 downto 0) := (others => '0');
   signal int_n         : std_logic := '1';

   -- cpu
   signal a             : std_logic_vector(15 downto 0);
   signal di, do        : std_logic_vector(7 downto 0);
   signal m1_n, mreq_n, iorq_n, rd_n, wr_n : std_logic;
   signal wait_n        : std_logic;

   -- registers
   signal enabled       : std_logic := '1';
   signal zcmd, zdata   : std_logic_vector(7 downto 0) := (others => '0');
   signal gdata         : std_logic_vector(7 downto 0) := (others => '0');
   signal page          : std_logic_vector(5 downto 0) := (others => '0');
   signal rom_bank      : std_logic_vector(1 downto 0) := (others => '0');
   signal rom_off       : std_logic := '0';
   signal flag_cmd      : std_logic := '0';
   signal flag_data     : std_logic := '0';
   signal vol3_b5       : std_logic := '0';
   signal vol           : vol_t := (others => (others => '0'));
   signal dac           : dac_t := (others => X"80");

   -- i/o
   signal io_cyc        : std_logic;
   signal io_cyc_d      : std_logic := '0';
   signal io_do         : std_logic_vector(7 downto 0);

   -- memory
   signal mem_cyc       : std_logic;
   signal issued        : std_logic := '0';
   signal req           : std_logic;
   signal pipe          : std_logic_vector(1 downto 0) := (others => '0');
   signal pipe_rd       : std_logic_vector(1 downto 0) := (others => '0');
   signal pipe_dac      : std_logic_vector(1 downto 0) := (others => '0');
   signal pipe_ch0, pipe_ch1 : std_logic_vector(1 downto 0) := (others => '0');
   signal done          : std_logic := '0';
   signal mem_di        : std_logic_vector(7 downto 0) := (others => '1');
   signal is_rom        : std_logic;
   signal rom_addr      : unsigned(20 downto 0);
   signal ram_lin       : unsigned(20 downto 0);
   signal ram_addr      : unsigned(20 downto 0);

   -- audio
   signal ch_out        : dac_t;

   function page7 (n : natural) return unsigned is
   begin
      return to_unsigned(n, 7);
   end function;

begin

   o_enabled <= enabled;

   ------------------------------------------------------------
   -- clocks: cpu 14 MHz, INT from a 12 MHz enable (28 * 3/7)
   ------------------------------------------------------------

   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         ph <= not ph;
         cen_p <= ph;
         cen_n <= not ph;

         if acc12 >= 4 then
            acc12 <= acc12 - 4;
            -- 12 MHz tick: INT counter 0..319, INT low for counts 0..31
            if int_cnt = 319 then
               int_cnt <= (others => '0');
            else
               int_cnt <= int_cnt + 1;
            end if;
         else
            acc12 <= acc12 + 3;
         end if;
         if int_cnt < 32 then int_n <= '0'; else int_n <= '1'; end if;
      end if;
   end process;

   ------------------------------------------------------------
   -- cpu
   ------------------------------------------------------------

   cpu : entity work.T80pa
   generic map ( Mode => 0 )
   port map
   (
      RESET_n     => not i_reset,
      CLK         => i_CLK,
      CEN_p       => cen_p,
      CEN_n       => cen_n,
      WAIT_n      => wait_n,
      INT_n       => int_n,
      NMI_n       => '1',
      BUSRQ_n     => '1',
      M1_n        => m1_n,
      MREQ_n      => mreq_n,
      IORQ_n      => iorq_n,
      RD_n        => rd_n,
      WR_n        => wr_n,
      RFSH_n      => open,
      HALT_n      => open,
      BUSAK_n     => open,
      OUT0        => '0',
      A           => a,
      DI          => di,
      DO          => do,
      R800_mode   => '0',
      REG         => open,
      DIRSet      => '0',
      DIR         => (others => '0')
   );

   di <= i_mem_di when mreq_n = '0' and pipe(1) = '1' else
         mem_di   when mreq_n = '0' else
         X"FF"    when m1_n = '0' else      -- INT acknowledge
         io_do;

   ------------------------------------------------------------
   -- memory
   ------------------------------------------------------------

   -- ROM at #0000-#3FFF, and at #8000-#FFFF when page = 0; ROM off maps RAM
   is_rom <= '1' when rom_off = '0' and (a(15 downto 14) = "00" or (a(15) = '1' and unsigned(page) = 0)) else '0';

   -- the 32K ROM image: banks 1-3 of the 128K chip mirror bank 0
   rom_addr <= shift_left(resize(page7(g_rom_page), 21), 14)
               + resize(unsigned(std_logic_vector'((a(15) and a(14)) & a(13 downto 0))), 21);

   -- RAM, as the CPLD wires it: A15 = not GA15 or page 0, A16.. = GA15 and page 1..
   ram_lin(14 downto 0) <= unsigned(a(14 downto 0));
   ram_lin(15) <= (not a(15)) or page(0);
   g_rb : for i in 1 to 5 generate
      ram_lin(15 + i) <= a(15) and page(i) when i < g_ram_bits else '0';
   end generate;

   ram_addr <= shift_left(resize(page7(g_ram_page), 21), 14) + ram_lin;

   mem_cyc <= '1' when mreq_n = '0' and (rd_n = '0' or wr_n = '0') else '0';
   req <= mem_cyc and not issued and i_mem_free and not (is_rom and not wr_n);

   o_mem_req <= req;
   o_mem_addr <= std_logic_vector(rom_addr) when is_rom = '1' else std_logic_vector(ram_addr);
   o_mem_rd_n <= rd_n;
   o_mem_do <= do;

   wait_n <= '0' when mreq_n = '0' and rd_n = '0' and issued = '0' and done = '0' and pipe(0) = '0' else '1';

   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         pipe <= pipe(0) & (req and not rd_n);
         pipe_dac <= pipe_dac(0) & '0';
         pipe_ch0 <= pipe_ch0(0) & a(8);
         pipe_ch1 <= pipe_ch1(0) & a(9);
         if req = '1' and rd_n = '0' and a(15 downto 13) = "011" then
            pipe_dac(0) <= '1';
         end if;

         if mreq_n = '1' then
            issued <= '0';
            done <= '0';
         elsif req = '1' or (mem_cyc = '1' and is_rom = '1' and wr_n = '0') then
            issued <= '1';
         end if;

         if pipe(1) = '1' then
            mem_di <= i_mem_di;
            done <= '1';
            if pipe_dac(1) = '1' then
               dac(to_integer(unsigned(std_logic_vector'(pipe_ch1(1) & pipe_ch0(1))))) <= i_mem_di;
            end if;
         end if;

         if i_reset = '1' then
            dac <= (others => X"80");
         end if;
      end if;
   end process;

   ------------------------------------------------------------
   -- GS ports
   ------------------------------------------------------------

   io_cyc <= '1' when iorq_n = '0' and m1_n = '1' and (rd_n = '0' or wr_n = '0') else '0';

   with a(3 downto 0) select io_do <=
      zcmd                              when X"1",
      zdata                             when X"2",
      flag_data & "111111" & flag_cmd   when X"4",
      X"FF"                             when others;

   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         io_cyc_d <= io_cyc;

         if i_reset = '1' then
            enabled <= '1';
            page <= (others => '0');
            rom_bank <= (others => '0');
            rom_off <= '0';
            flag_cmd <= '0';
            flag_data <= '0';
            vol <= (others => (others => '0'));
         else
            -- GS side, once per i/o cycle
            if io_cyc = '1' and io_cyc_d = '0' then
               case a(3 downto 0) is
                  when X"0" => if wr_n = '0' then page <= do(5 downto 0); end if;
                  when X"2" => flag_data <= '0';
                  when X"3" => flag_data <= '1';
                               if wr_n = '0' then gdata <= do; end if;
                  when X"5" => flag_cmd <= '0';
                  when X"6" => if wr_n = '0' then vol(0) <= unsigned(do(5 downto 0)); end if;
                  when X"7" => if wr_n = '0' then vol(1) <= unsigned(do(5 downto 0)); end if;
                  when X"8" => if wr_n = '0' then vol(2) <= unsigned(do(5 downto 0)); end if;
                  when X"9" => if wr_n = '0' then vol(3) <= unsigned(do(5 downto 0)); vol3_b5 <= do(5); end if;
                  when X"A" => flag_data <= not page(0);
                  when X"B" => flag_cmd <= vol3_b5;
                  when X"E" => if wr_n = '0' then rom_bank <= do(1 downto 0); rom_off <= do(7); end if;
                  when others => null;
               end case;
            end if;

            -- ZX side
            if i_zx_33_wr = '1' then
               enabled <= not i_zx_di(4);
            end if;
            if enabled = '1' then
               if i_zx_wr = '1' then
                  if i_zx_a3 = '0' then
                     zdata <= i_zx_di;
                     flag_data <= '1';
                  else
                     zcmd <= i_zx_di;
                     flag_cmd <= '1';
                  end if;
               end if;
               if i_zx_rd = '1' and i_zx_a3 = '0' then
                  flag_data <= '0';
               end if;
            end if;
         end if;
      end if;
   end process;

   o_zx_do <= gdata when i_zx_a3 = '0' else flag_data & "111111" & flag_cmd;

   ------------------------------------------------------------
   -- DAC: (data - 128) * volume / 64, back to unsigned 0..255
   ------------------------------------------------------------

   g_ch : for i in 0 to 3 generate
      signal prod : signed(14 downto 0);
   begin
      prod <= (signed(not dac(i)(7) & dac(i)(6 downto 0)) * signed('0' & vol(i)));
      ch_out(i) <= std_logic_vector(unsigned(prod(13 downto 6)) + 128);
   end generate;

   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         o_L <= resize(unsigned(ch_out(0)), 10) + unsigned(ch_out(1));
         o_R <= resize(unsigned(ch_out(2)), 10) + unsigned(ch_out(3));
      end if;
   end process;

end architecture;
