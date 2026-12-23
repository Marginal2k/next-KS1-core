; Expansion bus test for tb_machine_pentagon with its test card (tools/sim_expbus.sh).
; For 3.5, 7 and 14 MHz, 8 bytes each at #4000, #4008, #4010:
;   +0  card port #A7 with the bus off (#FF)
;   +1  #A7 written with the bus on and read back
;   +2  card port #B7, which holds WAIT (#C3)
;   +3  #0123 with the card ROM in (#79)
;   +4  #0123 with it out again (#3C, this ROM)
;   +5  a port of the core with the bus on: #FC3B (#0F)
;   +6  #A7 with the bus off again (#FF)
;   +7  #1F in the ROM of an external Beta 128 (#5E, not the Kempston port)
; #4020 #A5: done, #4021 INTs and #4022 NMIs of the card (3 each), #4023 #1F
; outside its ROM (#00, Kempston), #4024 #E0 (#20: mode OFF), #4025 #E3 (#FF:
; not ours in the mode OFF)
        device  zxspectrum48
        org     0
        di
        jp      start
        org     #38
        push    hl
        ld      hl,#4021
        inc     (hl)
        pop     hl
        ei
        ret
        org     #66
        push    hl
        ld      hl,#4022
        inc     (hl)
        pop     hl
        retn
start:  ld      bc,#FC3B        ; mode OFF (no reset here: the testbench has none)
        ld      a,#E0
        out     (c),a
        inc     b
        ld      a,#20
        out     (c),a
        in      a,(c)
        and     #21
        ld      (#4024),a
        ld      hl,0
        ld      (#4021),hl
        ld      hl,code
        ld      de,#8000
        ld      bc,codeend-code
        ldir
        jp      #8000
        org     #123
        db      #3C
code:   disp    #8000
        ld      sp,#7F00
        ld      ix,#4000
        ld      e,0             ; speed: #0B bits 7:6
.next:  ld      a,#0B
        ld      d,e
        call    cfg
        ld      d,0
        call    bus
        in      a,(#A7)
        ld      (ix+0),a
        ld      d,#80
        call    bus
        ld      a,e
        add     a,#31
        out     (#A7),a
        xor     a
        in      a,(#A7)
        ld      (ix+1),a
        in      a,(#B7)
        ld      (ix+2),a
        ld      a,1
        out     (#AF),a
        ld      a,(#0123)
        ld      (ix+3),a
        xor     a
        out     (#AF),a
        ld      a,(#0123)
        ld      (ix+4),a
        ld      bc,#FC3B
        in      a,(c)
        ld      (ix+5),a
        im      1
        ld      a,2             ; INT
        out     (#AF),a
        ei
        nop
        nop
        nop
        nop
        di
        ld      a,4             ; NMI
        out     (#AF),a
        nop
        nop
        nop
        nop
        ld      a,8             ; an external Beta 128
        out     (#AF),a
        call    #3D00
        ld      (ix+7),a
        in      a,(#1F)
        ld      (#4023),a
        in      a,(#E3)
        ld      (#4025),a
        xor     a
        out     (#AF),a
        ld      d,0
        call    bus
        in      a,(#A7)
        ld      (ix+6),a
        ld      bc,8
        add     ix,bc
        ld      a,e
        add     a,#40
        ld      e,a
        cp      #C0
        jp      nz,.next
        ld      a,#A5
        ld      (#4020),a
        jr      $
bus:    ld      a,#0F
cfg:    ld      bc,#FC3B        ; register A := D
        out     (c),a
        inc     b
        out     (c),d
        ret
        ent
codeend:
        savebin "expbus_test.bin", 0, #4000
