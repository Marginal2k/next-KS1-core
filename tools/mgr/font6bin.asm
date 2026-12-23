; font6.bin for core.cfg (resource=font6.bin,25): "KSF6" and the two fonts
; of font6.inc, read by the manager (mgr.asm font_load) at each call.
;   sjasmplus tools/mgr/font6bin.asm   -> build/font6.bin
        output  "build/font6.bin"
        db      "KSF6"
        include "font6.inc"
        outend
