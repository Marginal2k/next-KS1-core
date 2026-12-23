--
-- ANALYSIS-ONLY stand-in for Xilinx UNISIM.VComponents.
--
-- Declares just the Spartan-6 primitives that the KS1 board shell
-- instantiates, so GHDL can analyse (syntax / type check) every board file
-- without an ISE installation. There are no entities behind these
-- components: designs that use them cannot be elaborated or simulated with
-- this library. For simulation of the full board shell compile the real
-- UNISIM sources from ISE (ISE_DS/ISE/vhdl/src/unisims) instead.
--
library ieee;
use ieee.std_logic_1164.all;

package vcomponents is

   component BUFG
      port (O : out std_ulogic; I : in std_ulogic);
   end component;

   component BUFGCE
      port (O : out std_ulogic; CE : in std_ulogic; I : in std_ulogic);
   end component;

   component BUFGCE_1
      port (O : out std_ulogic; CE : in std_ulogic; I : in std_ulogic);
   end component;

   component BUFGMUX
      generic (CLK_SEL_TYPE : string := "SYNC");
      port (O : out std_ulogic; I0 : in std_ulogic; I1 : in std_ulogic; S : in std_ulogic);
   end component;

   component BUFGMUX_1
      generic (CLK_SEL_TYPE : string := "SYNC");
      port (O : out std_ulogic; I0 : in std_ulogic; I1 : in std_ulogic; S : in std_ulogic);
   end component;

   component DCM_CLKGEN
      generic (
         CLKFXDV_DIVIDE  : integer := 2;
         CLKFX_DIVIDE    : integer := 1;
         CLKFX_MD_MAX    : real    := 0.0;
         CLKFX_MULTIPLY  : integer := 4;
         CLKIN_PERIOD    : real    := 0.0;
         SPREAD_SPECTRUM : string  := "NONE";
         STARTUP_WAIT    : boolean := FALSE
      );
      port (
         CLKFX     : out std_ulogic;
         CLKFX180  : out std_ulogic;
         CLKFXDV   : out std_ulogic;
         LOCKED    : out std_ulogic;
         PROGDONE  : out std_ulogic;
         STATUS    : out std_logic_vector(2 downto 1);
         CLKIN     : in  std_ulogic;
         FREEZEDCM : in  std_ulogic;
         PROGCLK   : in  std_ulogic;
         PROGDATA  : in  std_ulogic;
         PROGEN    : in  std_ulogic;
         RST       : in  std_ulogic
      );
   end component;

   component PLL_BASE
      generic (
         BANDWIDTH             : string  := "OPTIMIZED";
         CLKFBOUT_MULT         : integer := 1;
         CLKFBOUT_PHASE        : real    := 0.0;
         CLKIN_PERIOD          : real    := 0.0;
         CLKOUT0_DIVIDE        : integer := 1;
         CLKOUT0_DUTY_CYCLE    : real    := 0.5;
         CLKOUT0_PHASE         : real    := 0.0;
         CLKOUT1_DIVIDE        : integer := 1;
         CLKOUT1_DUTY_CYCLE    : real    := 0.5;
         CLKOUT1_PHASE         : real    := 0.0;
         CLKOUT2_DIVIDE        : integer := 1;
         CLKOUT2_DUTY_CYCLE    : real    := 0.5;
         CLKOUT2_PHASE         : real    := 0.0;
         CLKOUT3_DIVIDE        : integer := 1;
         CLKOUT3_DUTY_CYCLE    : real    := 0.5;
         CLKOUT3_PHASE         : real    := 0.0;
         CLKOUT4_DIVIDE        : integer := 1;
         CLKOUT4_DUTY_CYCLE    : real    := 0.5;
         CLKOUT4_PHASE         : real    := 0.0;
         CLKOUT5_DIVIDE        : integer := 1;
         CLKOUT5_DUTY_CYCLE    : real    := 0.5;
         CLKOUT5_PHASE         : real    := 0.0;
         CLK_FEEDBACK          : string  := "CLKFBOUT";
         COMPENSATION          : string  := "SYSTEM_SYNCHRONOUS";
         DIVCLK_DIVIDE         : integer := 1;
         REF_JITTER            : real    := 0.1;
         RESET_ON_LOSS_OF_LOCK : boolean := FALSE
      );
      port (
         CLKFBOUT : out std_ulogic;
         CLKOUT0  : out std_ulogic;
         CLKOUT1  : out std_ulogic;
         CLKOUT2  : out std_ulogic;
         CLKOUT3  : out std_ulogic;
         CLKOUT4  : out std_ulogic;
         CLKOUT5  : out std_ulogic;
         LOCKED   : out std_ulogic;
         CLKFBIN  : in  std_ulogic;
         CLKIN    : in  std_ulogic;
         RST      : in  std_ulogic
      );
   end component;

   component ICAP_SPARTAN6
      generic (DEVICE_ID : bit_vector := X"04000093"; SIM_CFG_FILE_NAME : string := "NONE");
      port (
         BUSY  : out std_ulogic;
         O     : out std_logic_vector(15 downto 0);
         CE    : in  std_ulogic;
         CLK   : in  std_ulogic;
         I     : in  std_logic_vector(15 downto 0);
         WRITE : in  std_ulogic
      );
   end component;

   component ODDR2
      generic (DDR_ALIGNMENT : string := "NONE"; INIT : bit := '0'; SRTYPE : string := "SYNC");
      port (
         Q  : out std_ulogic;
         C0 : in  std_ulogic;
         C1 : in  std_ulogic;
         CE : in  std_ulogic := 'H';
         D0 : in  std_ulogic;
         D1 : in  std_ulogic;
         R  : in  std_ulogic := 'L';
         S  : in  std_ulogic := 'L'
      );
   end component;

   component OBUFDS
      generic (CAPACITANCE : string := "DONT_CARE"; IOSTANDARD : string := "DEFAULT"; SLEW : string := "SLOW");
      port (O : out std_ulogic; OB : out std_ulogic; I : in std_ulogic);
   end component;

end package;
