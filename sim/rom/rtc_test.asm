; RTC.SYS (Next, 256 bytes) on tb_machine_pentagon: the driver relocated to
; #8700 (build/rtc87.bin, relocated by hand, no script), "ZX" written to DS1307
; 3E/3F with its own I2C routines, then the driver called as esxDOS does.
;   #4000 boot count (more than 1 = the machine was reset)
;   #4001 A, #4002 F, #4003/4 BC, #4005/6 DE after the call
;   #4007 #A5: done
        device  zxspectrum48
        org     0
        di
        ld      sp,#6000
        ld      hl,#4000
        inc     (hl)
        ld      bc,24000        ; ~5 frames: the core reads the DS1307 after reset
.w:     dec     bc
        ld      a,b
        or      c
        jr      nz,.w
        ld      hl,drv
        ld      de,#8700
        ld      bc,256
        ldir
        call    #87D1           ; start
        ld      l,#D0
        call    #879F
        ld      l,#3E
        call    #879F
        ld      l,'Z'
        call    #879F
        ld      l,'X'
        call    #879F
        call    #87E0           ; stop
        call    #87EF
        call    #87E3
        xor     a
        call    #8700
        ld      (#4001),a
        push    af
        pop     hl
        ld      (#4001),hl
        ld      (#4003),bc
        ld      (#4005),de
        ld      a,#A5
        ld      (#4007),a
        jr      $
drv:    incbin  "rtc87.bin"
        savebin "rtc_test.bin",0,#200
