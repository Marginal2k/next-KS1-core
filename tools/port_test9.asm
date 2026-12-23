; Port test 9 for machine_pentagon (simulation): configuration registers
; #FC3B / #FD3B. Built by tools/make_port_test9.py. Results in bank 5:
;   #4000..#400F  COREID string                  (expect "KS1-PENT512-0612")
;   #4010  MASTERCONF                             (expect 82: esxDOS mode)
;   #4011  IN #FFFD with #0E bit 0 (AY off)       (expect FF)
;   #4012  the same, AY on (register 8 := #0A)    (expect 0A)
;   #4013  #0B after writing #40                  (expect 40; tb: o_CPU_SPEED = 10, then 01)
;   #4014  IN #FF3B, mode group, ULA+ off (#0F 0) (expect FF)
;   #4015  the same, ULA+ on                      (expect 01)
;   #4016  #E1 after writing #C3                  (expect C3)
;   #4017  #E0 after writing #02 (128K)           (expect 02)
;   #4018  #E2 right after writing #53 (store)    (expect 01: storing)
;   #4019  #E2 when done                          (expect 80: the RTC init read our
;          saved mark #4B after the store, so "loaded"; the DS1307 model reports
;          "write 3A = 4B", "3B = 00", "3C = C3", "3D = 08")
;   #401F  #A5 = finished

        device  zxspectrum48
        org     0
        di
        ld      sp,#8000
        ld      a,#FF           ; COREID
        call    index
        ld      hl,#4000
        ld      e,16
.id:    in      a,(c)
        ld      (hl),a
        inc     hl
        dec     e
        jr      nz,.id

        xor     a               ; MASTERCONF
        call    index
        in      a,(c)
        ld      (#4010),a

        ld      a,#0E           ; AY off
        ld      d,1
        call    setreg
        call    ay8
        ld      (#4011),a
        ld      a,#0E
        ld      d,0
        call    setreg
        call    ay8
        ld      (#4012),a

        ld      a,#0B           ; 7 MHz and back
        ld      d,#40
        call    setreg
        in      a,(c)
        ld      (#4013),a
        xor     a
        out     (c),a

        ld      a,#0F           ; ULA+ off
        ld      d,1
        call    setreg
        call    ulap
        ld      (#4014),a
        ld      a,#0F
        ld      d,0
        call    setreg
        call    ulap
        ld      (#4015),a
        ld      bc,#FF3B        ; ULA+ off again (mode group still selected)
        xor     a
        out     (c),a

        ld      a,#E1
        ld      d,#C3
        call    setreg
        in      a,(c)
        ld      (#4016),a

        ld      a,#E0           ; 128K
        ld      d,#02
        call    setreg
        in      a,(c)
        ld      (#4017),a

        ld      a,#E2           ; store
        ld      d,#53
        call    setreg
        in      a,(c)
        ld      (#4018),a
        ld      hl,0
.w:     in      a,(c)
        rrca
        jr      nc,.done
        dec     hl
        ld      a,h
        or      l
        jr      nz,.w
.done:  in      a,(c)
        ld      (#4019),a

        ld      a,#A5
        ld      (#401F),a
        halt
        jr      $

index:  ld      bc,#FC3B        ; A = index; BC = #FD3B after
        out     (c),a
        ld      b,#FD
        ret

setreg: call    index           ; register A := D
        out     (c),d
        ret

ay8:    ld      bc,#FFFD        ; AY register 8 := #0A, read it back
        ld      a,8
        out     (c),a
        ld      b,#BF
        ld      a,#0A
        out     (c),a
        ld      b,#FF
        in      a,(c)
        ret

ulap:   ld      bc,#BF3B        ; ULA+ mode group := 1, read it back
        ld      a,#40
        out     (c),a
        ld      b,#FF
        ld      a,1
        out     (c),a
        in      a,(c)
        ret

        savebin "build/port_test9.bin", 0, $
