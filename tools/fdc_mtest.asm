; Machine test of TR-DOS (simulation, tools/make_fdc_mtest.py): runs from the
; DivMMC ROM (mapped at reset), copies itself to #8000, pages the 48K
; ROM and drives the WD1793 through TR-DOS 5.04T ROM routines entered with the
; #3D2F trick (nop : ret in TR-DOS):
;   #2A53 out (c),a : ret      #3FE5 read loop (ini on DRQ, ret on INTRQ)
; Results in the screen RAM: #4010 Kempston (#1F outside DOS), #4011 status
; (#1F in DOS, read through #3FE5's caller), #5000.. sector 9, #401F = #A5 done.

        device  zxspectrum128
        org     0
        di
        ld      sp,#6000
        ld      hl,payload
        ld      de,#8000
        ld      bc,plen
        ldir
        jp      #1FF8           ; jp #8000 there: the fetch from #1FF8 unmaps DivMMC
payload:
        disp    #8000
main:
        ld      a,#10
        ld      bc,#7FFD
        out     (c),a
        in      a,(#1F)
        ld      (#4010),a
        ld      c,#FF
        ld      a,#3C
        call    dos_out
        ld      c,#1F
        ld      a,#08           ; restore
        call    dos_out
        ld      c,#7F
        call    dos_read        ; waits for INTRQ
        ld      c,#5F
        ld      a,9
        call    dos_out
        ld      c,#1F
        ld      a,#80           ; read sector
        call    dos_out
        ld      hl,#5000
        ld      c,#7F
        call    dos_read
        ld      (#4012),hl      ; end of the data
        ld      a,#A5
        ld      (#401F),a
.end:   jr      .end

dos_out:
        ld      hl,#2A53
        push    hl
        jp      #3D2F
dos_read:
        ld      de,#3FE5
        push    de
        jp      #3D2F
        ent
plen    equ     $-payload
        savebin "build/fdc_mtest.bin",0,$
