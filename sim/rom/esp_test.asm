; ESP UART loop test for tb_machine_pentagon (ESP Tx wired to Rx):
; results at #4000 (screen), checked by tools/sim_esp.sh
;   #4000..#4003  4 bytes sent through ZX-Uno #C6 and read back ("KS1!")
;   #4004         #C7 before sending (expect #00)
;   #4005         AY R14 read, R7 bit 6 = 1, R14 bit 3 = 0: bit 7 = Rx (expect 0)
;   #4006         same with bit 3 = 1 (expect bit 7 = 1)
;   #4007         R7 bit 6 = 0 (port A input), R14 bit 3 = 0: Tx idle (expect bit 7 = 1)
;   #4008         #C7 after all (expect #80: the UART heard the AY Tx low pulse)
;   #4009         #A5: done
        device  zxspectrum48
        org     0
        di
        ld      sp,#8000
        ld      hl,#4000
        ld      de,#4001
        ld      bc,#0010
        ld      (hl),0
        ldir
        ld      bc,#FC3B
        ld      a,#C7
        out     (c),a
        inc     b
        in      a,(c)
        ld      (#4004),a
        ld      hl,msg
        ld      de,#4000
.next:  ld      a,(hl)
        or      a
        jr      z,.ay
        call    tx
        call    rx
        ld      (de),a
        inc     hl
        inc     de
        jr      .next
.ay:    ld      a,7             ; port A output
        ld      e,#FC
        call    ayw
        ld      a,14
        ld      e,#F6           ; bit 3 = 0
        call    ayw
        call    ayr
        ld      (#4005),a
        ld      a,14
        ld      e,#FE           ; bit 3 = 1
        call    ayw
        call    ayr
        ld      (#4006),a
        ld      a,14
        ld      e,#F6
        call    ayw
        ld      a,7             ; port A input: Tx back to idle
        ld      e,#BC
        call    ayw
        call    ayr
        ld      (#4007),a
        ld      bc,#FC3B
        ld      a,#C7
        out     (c),a
        inc     b
        in      a,(c)
        ld      (#4008),a
        ld      a,#A5
        ld      (#4009),a
        jr      $

tx:     push    af              ; wait while sending (bit 6), then #C6 := A
        ld      bc,#FC3B
        ld      a,#C7
        out     (c),a
.w:     inc     b
        in      a,(c)
        dec     b
        and     #40
        jr      nz,.w
        ld      a,#C6
        out     (c),a
        inc     b
        pop     af
        out     (c),a
        ret

rx:     ld      bc,#FC3B        ; wait for bit 7 (at most ~65536 tries), A := #C6
        ld      a,#C7
        out     (c),a
        push    hl
        ld      hl,0
.w:     inc     b
        in      a,(c)
        dec     b
        rlca
        jr      c,.got
        dec     hl
        ld      a,h
        or      l
        jr      nz,.w
        pop     hl
        ld      a,#EE           ; timeout
        ret
.got:   pop     hl
        ld      a,#C6
        out     (c),a
        inc     b
        in      a,(c)
        ret

ayw:    ld      bc,#FFFD        ; AY register A := E
        out     (c),a
        ld      b,#BF
        out     (c),e
        ret

ayr:    ld      bc,#FFFD        ; A := R14 (selected again), after a short wait
        ld      a,14
        out     (c),a
        nop
        nop
        nop
        in      a,(c)
        ret

msg:    db      "KS1!", 0

        savebin "esp_test.bin", 0, #4000
