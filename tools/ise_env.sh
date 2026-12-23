# Source this in WSL/Linux before tools/build.sh:
#
#   source tools/ise_env.sh
#
# Puts ISE 14.7 on PATH. ISE_DS defaults to ~/Xilinx/14.7/ISE_DS (user install,
# see docs/ISE_WSL.md); set ISE_DS to use another location such as /opt/Xilinx.
# Old libraries that newer Ubuntu lacks (libncurses5 etc.) may be unpacked
# without root into ~/xlibs/root; they are added to LD_LIBRARY_PATH if present.

ISE_DS="${ISE_DS:-$HOME/Xilinx/14.7/ISE_DS}"
if [ ! -f "$ISE_DS/settings64.sh" ]; then
   echo "ise_env.sh: no $ISE_DS/settings64.sh (set ISE_DS)" >&2
   return 1 2>/dev/null || exit 1
fi
. "$ISE_DS/settings64.sh" "$ISE_DS" >/dev/null
for d in "$HOME/xlibs/root/lib/x86_64-linux-gnu" "$HOME/xlibs/root/usr/lib/x86_64-linux-gnu"; do
   [ -d "$d" ] && LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$d"
done
export LD_LIBRARY_PATH
