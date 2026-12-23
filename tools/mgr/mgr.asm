; MGR.ROM: the image manager of next-KS1-core, called by the M1 button (or F9)
; at any moment, like Multiface. 16K, loaded by the Next firmware with
; resource=mgr.rom,7 (machine_pentagon.vhd g_mgr_page).
;
;   sjasmplus tools/mgr/mgr.asm      -> build/mgr.rom, copy to /machines/pentagon
;
; The core gives (machine_pentagon.vhd): this ROM at #0000 from the opcode
; fetch of #0066 after the M1 NMI until our RETN, our 16K RAM at #8000, the
; screen from bank 5 (we save and restore it), no automap, no TR-DOS switch.
; Ports while we run: #01EF #7FFD, #02EF #EFF7, #03EF #FE (ear, mic, border),
; #04EF modes (bit 0 TR-DOS, 1 128K, 2 DOS ROM, 3 SD card in use by the
; program; write bit 1 = 128K),
; #05EF bit 7 = 1: SRAM page bits 6..0 at #C000 (0 = the program's bank),
; #06EF both joysticks (START A C B U D L R), #07EF bit 0 = 0: the call once
; after power-up, without a key: ks1.cfg is applied (cfgfile.asm) and we
; return at once, the screen untouched.
; The program's registers, screen and border come back as they were; only the
; two bytes the NMI pushed below its SP are written in its memory.
;
; Menus (main, settings.asm, the browser): Q/A 7/6 (cursor keys, Kempston
; joystick) move, ENTER / 0 (fire) use, the inverted letter takes its item
; at once, B / BREAK back. The main menu starts with drives A..D: ENTER / 0
; on one (SS + A..D anywhere, SPACE: the one under the cursor or A) opens the
; SD card browser (browse.asm: own SD driver on the Z-Controller ports +
; FAT32) for it, DEL takes its disk out. The date and time of the core's clock
; are in the title bar (clock.asm). The disks go to the Pi console over the UART
; (#133B/#143B) as .trd does: python /NextPi/trdosd.py --trd A B C D ("-" =
; empty); its answer between STX and ETX is shown. The mode (F7) can be
; changed here too: the machine resets into it when we leave. The sound is
; muted by the core while we run; we leave only when all keys are up.

; EMU defined (sjasmplus -DEMU tools/mgr/mgr.asm): build/mgr_emu.sna for an
; emulator (Pentagon 128 / Spectrum 128, Z-Controller SD card for the
; browser): the same code at #5B00 in RAM (one font, at #B500), the core's ports emulated
; (registers in RAM, #05EF pages as 128K banks, no Pi: the command is shown).

    IFDEF EMU
        device  zxspectrum128
    ELSE
        device  zxspectrum48
    ENDIF

; the core's manager ports (emulated in the EMU build)
        MACRO   WIN_OUT         ; A: #05EF (bit 7: SRAM page at #C000)
    IFDEF EMU
        call    emu_win
    ELSE
        ld      bc,#05EF
        out     (c),a
    ENDIF
        ENDM
        MACRO   M04_IN          ; A := #04EF (modes)
    IFDEF EMU
        ld      a,(EMU04)
    ELSE
        ld      bc,#04EF
        in      a,(c)
    ENDIF
        ENDM
        MACRO   M04_OUT         ; #04EF := A, after M04_IN
    IFDEF EMU
        ld      (EMU04),a
    ELSE
        out     (c),a
    ENDIF
        ENDM

UART_ST equ     #133B
UART_RX equ     #143B
DELAY   equ     30000           ; the core runs us at 7 MHz
QUIET   equ     12              ; ~6 s of silence from the Pi at 7 MHz: no answer
LINEMAX equ     480             ; 4 paths of the browser (PATHMAX + 13 each)

COLS    equ     42              ; text columns: 6-pixel characters (font6.inc)

; ---- our RAM (#8000-#BFFF)
SCRSAVE equ     #8000           ; 6912 bytes of the program's screen
THEME   equ     #9B00           ; 0 Classic, 1 Dark (ks1.cfg; set by boot_apply)
PAL     equ     #9B01           ; the theme's colours (NPAL), see themes
C_TITLE equ     PAL             ; title bar
C_NORM  equ     PAL + 1         ; text
C_DIR   equ     PAL + 2         ; folders in the browser
C_SEL   equ     PAL + 3         ; the cursor bar
C_DET   equ     PAL + 4         ; the browser's name panel
C_STAT  equ     PAL + 5         ; status row (22)
C_FOOT  equ     PAL + 6         ; key help (23)
C_STR0  equ     PAL + 7         ; the stripes: first cell (paper = title paper)
C_STR4  equ     PAL + 8         ; last cell (ink = title paper)
C_BORD  equ     PAL + 9         ; the border
NPAL    equ     10
BDRV    equ     #9B16           ; the browser: drive 0..3 the menu opened it for
DNAMES  equ     #9C00           ; the drives' long names (4 x DNLEN, 0 = not known)
DNLEN   equ     48
FONTN   equ     #9B13           ; 0 Rebound, 1 our own (ks1.cfg; set by boot_apply)
FONTP   equ     #9B14           ; its table (2)
FONTRAM equ     #B500           ; the font in use (768; EMU: both fonts there)
FONTPG  equ     25              ; SRAM page of font6.bin (core.cfg resource)
ROM48   equ     3               ; SRAM page of the 48K ROM (pentagon.rom)
MAGIC   equ     #9E00           ; 2 bytes: "MG" = line below is valid
LINE    equ     #B080           ; the disks: "A B C D" paths, "-" = none (LINEMAX + 1)
SV_SP   equ     #9E80
SV_FE   equ     #9E82
CUR_RC  equ     #9E83           ; print position: row, col
ESC     equ     #9E85
INSIDE  equ     #9E86
SHOWN   equ     #9E87
LEN     equ     #9E88
INVF    equ     #9E8D           ; #FF: the next character inverted (a hot key)
MCUR    equ     #9E8E           ; menu cursor
DRVN    equ     #9E8F           ; the browser: drive 0..3 to put the image in
NEWP    equ     #AE00           ; the browser: the new path (128)
KJMAP   equ     #B300           ; KeyJoy map (24)
KJMAG   equ     #B318           ; "K": KJMAP valid
KJSEL   equ     #B319           ; KeyJoy page: set 0 / 1
KCUR    equ     #B31A           ; KeyJoy page: cursor
KJK     equ     #B31B           ; kj_all: #E3
SCUR    equ     #9E89           ; settings: cursor
SMODE   equ     #9E8A           ; the mode when the manager was called
SFIRST  equ     #9E8B           ; settings: 2 bytes
STACK   equ     #C000
        include "browse_vars.inc"


    IFDEF EMU
EMU04   equ     #B3F0           ; #04EF
EMU_CFG equ     #B400           ; 256 configuration registers
        org     #5B00
emu:    di
        ld      sp,#B2F0        ; (free: after LINE)
        ld      a,#10           ; the 48K ROM (font), bank 0
        ld      bc,#7FFD
        out     (c),a
        ld      hl,(EMU_CFG + #FE)
        ld      de,"E" << 8 | "M"
        or      a
        sbc     hl,de
        jr      z,.again
        ld      hl,EMU_CFG
        ld      de,EMU_CFG + 1
        ld      bc,255
        ld      (hl),0
        ldir
        ld      a,#30           ; joysticks: Kempston 1, Sinclair 2
        ld      (EMU_CFG + #E3),a
        xor     a
        ld      (THEME),a
        ld      (FONTN),a
        ld      hl,"E" << 8 | "M"
        ld      (EMU_CFG + #FE),hl
        xor     a
        ld      (EMU04),a
.again: ld      hl,emu          ; "back to the program": the manager again
        push    hl
        jp      nmi

emu_win:                        ; A: bit 7 = SRAM page (19 20 22 23 -> banks 1 3 4 6)
        push    bc
        push    hl
        ld      c,0
        bit     7,a
        jr      z,.s
        and     #7F
        ld      hl,.pg
        ld      b,4
.f:     cp      (hl)
        inc     hl
        ld      c,(hl)
        inc     hl
        jr      z,.s
        djnz    .f
        ld      c,0
.s:     ld      a,c
        or      #10
        ld      bc,#7FFD
        out     (c),a
        pop     hl
        pop     bc
        ret
.pg:    db      19, 1, 20, 3, 22, 4, 23, 6
    ELSE
        org     #0000
        di                      ; nobody jumps here: the core maps us only from #0066
        jr      $

        org     #0066
    ENDIF
nmi:    ld      (SV_SP),sp
        ld      sp,STACK
        push    af
        push    bc
        push    de
        push    hl
        push    ix
        push    iy
        exx
        push    bc
        push    de
        push    hl
        ex      af,af'
        push    af
    IFNDEF EMU
        ld      bc,#07EF        ; bit 0 = 0: the power-up call, ks1.cfg only
        in      a,(c)
        rrca
        jr      c,.user
        call    boot_apply
        jr      .regs
.user:
    ENDIF

        ld      hl,#4000        ; the program's screen
        ld      de,SCRSAVE
        ld      bc,6912
        ldir
    IFDEF EMU
        ld      a,7
        ld      (SV_FE),a
    ELSE
        ld      bc,#03EF
        in      a,(c)
        ld      (SV_FE),a
    ENDIF
        call    set_pal
        xor     a
        ld      (INVF),a        ; RAM is random after power-up

        ld      hl,(MAGIC)      ; first call since power-up: empty line
        ld      de,"G" << 8 | "M"
        or      a
        sbc     hl,de
        jr      z,.keep
        ld      (MAGIC),de
        xor     a
        ld      (LINE),a
        ld      (WSTAT),a       ; WiFi: not known yet
        ld      hl,DNAMES
        ld      b,4
.dn0:   ld      (hl),a
        ld      de,DNLEN
        add     hl,de
        djnz    .dn0
.keep:
        call    kj_init         ; the KeyJoy map to the core (lost at power-off)
        call    menu
        call    keys_up         ; the program must not see our last key
        xor     a               ; the program's #C000 bank again
        WIN_OUT

        ld      hl,SCRSAVE      ; back: screen, border, registers
        ld      de,#4000
        ld      bc,6912
        ldir
        ld      a,(SV_FE)
        out     (#FE),a
.regs:  pop     af
        ex      af,af'
        pop     hl
        pop     de
        pop     bc
        exx
        pop     iy
        pop     ix
        pop     hl
        pop     de
        pop     bc
        pop     af
        ld      sp,(SV_SP)      ; LD SP does not change the flags
        retn                    ; the core leaves us here

; ---------------------------------------------------------------- menu
; The same rules in every menu: Q/A 7/6 (cursor keys, Kempston joystick)
; move, ENTER / 0 (fire) use the item under the cursor, the inverted letter
; takes its item at once; B / BREAK back.
; The main menu starts with the drives A..D: ENTER (or SS + the drive's
; letter) opens the browser for that drive, DEL takes its disk out; SPACE =
; the browser for the drive under the cursor (A when not on a drive).

NMENU   equ     13              ; 4 drives, 9 items
NDRV    equ     4
VCOL    equ     25              ; value column
DROW    equ     3               ; the drives' rows (the heading above)
IROW    equ     DROW + NDRV + 1 ; the other items, after a blank row (rows: m_rows)
DCOL    equ     11              ; a drive's image name

menu:   call    m_state         ; the mode now: a change resets on the way out
        ld      (SMODE),a
        xor     a
        ld      (MCUR),a
        call    w_probe         ; the WiFi state for the title and the item
        call    cls
.redraw:
        call    draw
.paint: call    m_bar
.key:   call    getkey
        cp      27
        jp      z,.back
        cp      ' '
        jr      z,.disks
        cp      13
        jr      z,.sel
        cp      '0'
        jr      z,.sel
        cp      12              ; DEL: the disk out
        jp      z,.eject
        cp      '7'
        jr      z,.up
        cp      '6'
        jr      z,.dn
        cp      'A' | #80       ; SS + A..D: that drive
        jr      c,.nss
        cp      'D' | #80 + 1
        jr      nc,.nss
        sub     'A' | #80
        jr      .hit
.nss:   and     #DF
        cp      'Q'
        jr      z,.up
        cp      'A'
        jr      z,.dn
        ld      hl,m_hot
        ld      bc,NMENU - NDRV
        cpir
        jr      nz,.key
        ld      a,NMENU - 1
        sub     c
.hit:   ld      (MCUR),a
        push    af
        call    m_bar
        pop     af
        jr      .do
.up:    ld      a,(MCUR)
        or      a
        jr      z,.key
        dec     a
.cur:   ld      (MCUR),a
        jr      .paint
.dn:    ld      a,(MCUR)
        cp      NMENU - 1
        jr      nc,.key
        inc     a
        jr      .cur
.disks: ld      a,(MCUR)        ; SPACE: the drive under the cursor, else A
        cp      NDRV
        jr      c,.do
        xor     a
        ld      (MCUR),a
.sel:   ld      a,(MCUR)
.do:    cp      NDRV
        jr      c,.brw
        sub     NDRV
        jp      z,.mode
        dec     a
        jp      z,.mem
        dec     a
        jp      z,.cpu
        dec     a
        jp      z,.joy1
        dec     a
        jp      z,.joy2
        dec     a
        jp      z,.kj
        dec     a
        jp      z,.set
        dec     a
        jp      z,.wifi
.back:  call    m_state         ; back; another mode: reset into it
        ld      hl,SMODE
        cp      (hl)
        ret     z
        ld      a,#E0
        call    cfg_rd
        or      #80
        ld      e,a
        ld      a,#E0
        call    cfg_wr
    IFDEF EMU
        ret
    ELSE
        jr      $               ; the reset ends the manager
    ENDIF

.brw:   ld      (BDRV),a        ; the browser for drive A
        call    browse
        push    af
        call    cls
        call    draw
        call    m_bar
        pop     af
        jp      nc,.key         ; nothing chosen
.send:  call    send
.wait:  ld      h,22            ; CUR_RC := 22, 0, the row blank
        call    clr_row
        ld      hl,msg_anykey + 1
        call    print
        call    getkey
        call    cls
        jp      .redraw
.eject: ld      a,(MCUR)        ; DEL on a drive: "-" for it
        cp      NDRV
        jp      nc,.key
        ld      (DRVN),a
        call    dname
        ld      (hl),0
        ld      hl,NEWP
        ld      (hl),'-'
        inc     hl
        ld      (hl),0
        call    line_put
        call    draw
        call    m_bar
        jr      .send
.mode:  ld      a,#E0           ; esxDOS -> TR-DOS -> OFF (bit 5) -> esxDOS
        call    cfg_rd
        ld      e,a
        and     #5E
        bit     5,e
        jr      nz,.ms
        bit     0,e
        jr      z,.mt
        or      #20
        jr      .ms
.mt:    inc     a
.ms:    ld      e,a
        ld      a,#E0
        call    cfg_wr
        call    draw
        jp      .paint
.mem:   M04_IN
        xor     2
        M04_OUT
        call    draw
        jp      .paint
.set:   call    settings
        call    cls
        jp      .redraw
.wifi:  call    wifi
        call    cls
        jp      .redraw
.kj:    call    keyjoy
        call    cls
        jp      .redraw
.cpu:   ld      a,#0B           ; the speed now: 3.5 -> 7 -> 14 -> 3.5 MHz
        call    cfg_rd
        add     a,#40
        cp      #C0
        jr      c,.c1
        and     #3F
.c1:    ld      e,a
        ld      a,#0B
        call    cfg_wr
        call    draw
        jp      .paint
.joy1:  ld      b,0             ; Joy 1: its next kind (bits 2:0 of #E3)
        jr      .jn
.joy2:  ld      b,4             ; Joy 2 (bits 6:4)
.jn:    call    joy_next
        call    draw
        jp      .paint

; m_state: A = what needs a reset when changed: the mode (#E0 bits 5 and 0)
; and the expansion bus (#0F bit 7)
m_state:
        ld      a,#0F
        call    cfg_rd
        and     #80
        push    af
        ld      a,#E0
        call    cfg_rd
        and     #21
        pop     hl
        or      h
        ret

m_hot:  db      "OMC", '1' & #DF, '2' & #DF, "KSWB"  ; hot keys of the items after the drives (as and #DF)
; the items' rows after IROW: three groups with a blank row between
m_rows: db      0, 1, 2, 3, 4, 5, 7, 9, 11

; m_rowof: A = the screen row of menu item A
m_rowof:
        cp      NDRV
        jr      c,.d
        push    hl
        add     a,low (m_rows - NDRV)
        ld      l,a
        adc     a,high (m_rows - NDRV)
        sub     l
        ld      h,a
        ld      a,(hl)
        pop     hl
        add     a,IROW
        ret
.d:     add     a,DROW
        ret

; m_bar: the menu rows in the text colour, the cursor's highlighted
m_bar:  ld      a,(C_NORM)
        ld      hl,#5800 + DROW * 32
        ld      bc,(IROW + 12 - DROW) * 32
        call    fill
        ld      a,(MCUR)
        call    m_rowof
        call    row_attr
        ld      a,(C_SEL)
        ld      bc,32
        jp      fill

; dname: HL = the long name of drive DRVN (DNLEN bytes, 0 = none known)
dname:  ld      a,(DRVN)
        ld      l,a
        ld      h,0
        add     hl,hl           ; * 48
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      e,l
        ld      d,h
        add     hl,hl
        add     hl,de
        ld      de,DNAMES
        add     hl,de
        ret

draw:   ld      hl,0
        ld      (CUR_RC),hl
        ld      hl,msg_title
        call    print
        ld      hl,(DROW - 1) << 8 | 1
        ld      (CUR_RC),hl
        ld      hl,msg_drives
        ld      a,(SMODE)
        rrca
        jr      c,.dh
        ld      hl,msg_drvesx
.dh:    call    print
        ld      a,(C_DIR)
        ld      hl,#5800 + (DROW - 1) * 32
        ld      bc,32
        call    fill
        ld      hl,IROW << 8 | 1
        ld      (CUR_RC),hl
        ld      hl,msg_items
        call    print
        ld      hl,(IROW + 0) << 8 | VCOL
        ld      (CUR_RC),hl
        call    m_state
        ld      hl,msg_moff
        bit     5,a
        jr      nz,.m1
        ld      hl,msg_esx
        bit     0,a
        jr      z,.m1
        ld      hl,msg_trdos
.m1:    push    af
        call    print
        pop     af
        ld      hl,SMODE
        cp      (hl)
        ld      hl,msg_nochg
        jr      z,.m2
        ld      hl,msg_onexit
.m2:    call    print
        ld      hl,(IROW + 1) << 8 | VCOL
        ld      (CUR_RC),hl
        M04_IN
        ld      hl,msg_512
        bit     1,a
        jr      z,.m3
        ld      hl,msg_128
.m3:    call    print
        ld      hl,(IROW + 2) << 8 | VCOL
        ld      (CUR_RC),hl
        ld      a,#0B
        call    cfg_rd
        rlca
        rlca
        and     3
        call    mhzname
        ld      hl,(IROW + 3) << 8 | VCOL
        ld      (CUR_RC),hl
        ld      a,#E3
        call    cfg_rd
        push    af
        call    joyname
        ld      hl,(IROW + 4) << 8 | VCOL
        ld      (CUR_RC),hl
        pop     af
        rrca
        rrca
        rrca
        rrca
        call    joyname
        ld      hl,(IROW + 9) << 8 | VCOL
        ld      (CUR_RC),hl
        call    w_mval
        ld      hl,23 << 8 | 0
        ld      (CUR_RC),hl
        ld      hl,msg_mkeys
        call    print
        ld      a,(C_DET)       ; the core's name in the panel (rows 21, 22: the
        ld      hl,#5800 + 21 * 32 ; status row is not used by the menu)
        ld      bc,64
        call    fill
        ld      hl,21 << 8 | 1
        ld      (CUR_RC),hl
        ld      hl,msg_about
        call    print
        ld      hl,LINE         ; the drives: "Sym + A: " and the image
        ld      c,0
.d:     push    hl
        ld      a,c
        ld      (DRVN),a
        add     a,DROW
        ld      h,a
        ld      l,1
        ld      (CUR_RC),hl
        ld      hl,msg_sym
        call    print
        ld      a,'A'
        add     a,c
        call    putch
        ld      a,':'
        call    putch
        ld      a,' '
        call    putch
        call    dname           ; its long name, if known
        ld      e,0             ; (E: the character that ends it)
        ld      a,(hl)
        or      a
        jr      nz,.w
        pop     hl              ; else the path, the word of LINE
        push    hl
        ld      e,' '
        ld      a,(hl)          ; "-" alone: no disk
        cp      '-'
        jr      nz,.w
        inc     hl
        ld      a,(hl)
        or      a
        jr      z,.e
        cp      ' '
        jr      z,.e
        dec     hl
.w:     ld      b,COLS - DCOL - 1 ; cut to the row
.p:     ld      a,(hl)
        or      a
        jr      z,.e
        cp      e
        jr      z,.e
        call    putch
        inc     hl
        djnz    .p
        ld      a,(hl)          ; longer: its last character shown becomes "..."
        or      a
        jr      z,.e
        cp      e
        jr      z,.e
        ld      hl,(CUR_RC)
        dec     l
        ld      (CUR_RC),hl
        ld      a,127
        call    putch
.e:     ld      hl,(CUR_RC)     ; blanks to the end of the row
        ld      a,COLS
        sub     l
        jr      z,.e2
        ld      b,a
.e1:    ld      a,' '
        call    putch
        djnz    .e1
.e2:    pop     hl
.sk:    ld      a,(hl)          ; the next word of LINE
        or      a
        jr      z,.n
        inc     hl
        cp      ' '
        jr      nz,.sk
.sp:    ld      a,(hl)
        cp      ' '
        jr      nz,.n
        inc     hl
        jr      .sp
.n:     inc     c
        ld      a,c
        cp      NDRV
        jp      c,.d
        ret

; mhzname: speed A (0 3.5, 1 7, 2 / 3 14 MHz)
mhzname:
        cp      3
        jr      c,.m
        ld      a,2
.m:     ld      l,a
        add     a,a
        add     a,a
        add     a,a
        sub     l               ; * 7
        ld      l,a
        ld      h,0
        ld      de,msg_mhz
        add     hl,de
        jp      print

msg_mhz:    db  "3.5MHz", 0, "7 MHz ", 0, "14 MHz", 0

; joyname: the kind in bits 2:0 of A
joyname:
        and     7
        ld      e,a
        add     a,a
        add     a,a
        add     a,e
        add     a,a
        add     a,e             ; * 11
        ld      l,a
        ld      h,0
        ld      de,msg_joys
        add     hl,de
        jp      print

msg_joys:   db  "Kempston 1", 0, "Kempston 2", 0, "Sinclair 1", 0, "Sinclair 2", 0
            db  "Cursor    ", 0, "KeyJoy 1  ", 0, "KeyJoy 2  ", 0, "off       ", 0

; bar: rows C .. C+B-1 in the menu colours, row C+A highlighted
bar:    push    af
        ld      l,c
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      de,#5800
        add     hl,de
        push    hl
        ld      a,(C_NORM)
        ld      c,a
.r:     ld      e,32
.c:     ld      (hl),c
        inc     hl
        dec     e
        jr      nz,.c
        djnz    .r
        pop     hl
        pop     af
        ld      e,a
        ld      d,0
        ex      de,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,de
        ld      a,(C_SEL)
        ld      b,32
.h:     ld      (hl),a
        inc     hl
        djnz    .h
        ret

; configuration registers of the core (#FC3B index, #FD3B data)
; LOOK (settings.asm) is ours: bit 0 THEME, bit 1 FONTN
look_rd:
        ld      a,(FONTN)
        add     a,a
        push    hl
        ld      hl,THEME
        or      (hl)
        pop     hl
        ret

look_wr:
        ld      a,e
        and     1
        ld      (THEME),a
        ld      a,e
        rrca
        and     1
        ld      (FONTN),a
        jp      set_pal

    IFDEF EMU
cfg_rd: cp      LOOK
        jr      z,look_rd
        cp      #E2             ; A = register A
        jr      nz,.r
        xor     a               ; not loaded, not storing
        ret
.r:     push    hl
        ld      l,a
        ld      h,EMU_CFG >> 8
        ld      a,(hl)
        pop     hl
        ret

cfg_wr: cp      LOOK
        jr      z,look_wr
        push    hl              ; register A := E
        ld      l,a
        ld      h,EMU_CFG >> 8
        ld      (hl),e
        cp      #E0
        jr      nz,.w
        res     7,(hl)          ; no reset here
.w:     pop     hl
        ld      bc,#FD3B        ; as the real one leaves it
        ret
    ELSE
cfg_rd: cp      LOOK            ; A = register A
        jr      z,look_rd
        ld      bc,#FC3B
        out     (c),a
        ld      b,#FD
        in      a,(c)
        ret

cfg_wr: cp      LOOK            ; register A := E
        jr      z,look_wr
        ld      bc,#FC3B
        out     (c),a
        ld      b,#FD
        out     (c),e
        ret
    ENDIF

; ---------------------------------------------------------------- the Pi

send:   ld      hl,17 << 8 | 0
        ld      (CUR_RC),hl
        ld      a,(LINE)
        or      a
        jr      nz,.go
        ld      hl,msg_empty
        jp      print
.go:
    IFDEF EMU
        ld      hl,msg_emu      ; no Pi: what would be sent
        call    print
        ld      hl,18 << 8 | 0
        ld      (CUR_RC),hl
        ld      hl,cmd_py
        call    print
        ld      hl,LINE
        jp      print
msg_emu: db     "Emulator, no Pi. The command:", 0
    ENDIF
        ld      a,(C_NORM)      ; rows 17..21 for the answer: the core's
        ld      hl,#5800 + 17 * 32 ; name panel goes (cls + draw bring it back)
        ld      bc,5 * 32
        call    fill
        ld      h,17
        ld      b,5
        call    clr_rows        ; CUR_RC := 17, 0
        ld      hl,msg_wait
        call    print
        call    rxnl
        ld      hl,cmd_cr       ; wake the console
        call    sendstr
        call    pause
        ld      hl,cmd_py
        call    sendstr
        ld      hl,LINE
        call    sendq
        ld      hl,cmd_cr
        call    sendstr

        xor     a               ; the answer between STX and ETX, as .trd
        ld      (ESC),a
        ld      (INSIDE),a
        ld      (SHOWN),a
.rx0:   ld      e,QUIET
        ld      hl,0
.rx:    ld      bc,UART_ST
        in      a,(c)
        rrca
        jr      c,.got
        dec     hl
        ld      a,h
        or      l
        jr      nz,.rx
        dec     e
        jr      nz,.rx
        ld      a,(SHOWN)
        or      a
        ret     nz
        ld      hl,msg_none
        jp      print
.got:   ld      bc,UART_RX
        in      a,(c)
        cp      2
        jr      nz,.n2
        ld      (INSIDE),a
        ld      (SHOWN),a
        jr      .rx0
.n2:    cp      3
        ret     z
        ld      d,a
        ld      a,(INSIDE)
        or      a
        jr      z,.rx0
        ld      a,d
        call    show
        jr      .rx0

show:   ld      e,a             ; LF = new line; ANSI escapes and controls skipped
        ld      a,(ESC)
        or      a
        jr      z,.norm
        ld      a,e
        cp      '['
        ret     z
        cp      '@'
        ret     c
        xor     a
        ld      (ESC),a
        ret
.norm:  ld      a,e
        cp      27
        jr      nz,.n1
        ld      (ESC),a
        ret
.n1:    cp      10
        jp      z,rxnl
        cp      ' '
        ret     c
        cp      127
        ret     nc
        call    putch
        ld      hl,(CUR_RC)     ; putch went on to the next row: that one
        ld      a,l             ; as rxnl does it (blanked, 17..21)
        or      a
        ret     nz
        dec     h
        ld      (CUR_RC),hl

; rxnl: the next row of the answer (17..21), blanked; past 21 the rows
; 18..21 go up one (all in the third 2: #5000 + (row-16)*32 + line*256)
rxnl:   ld      hl,(CUR_RC)
        inc     h
        ld      a,h
        cp      22
        jp      c,clr_row
        ld      hl,#5000 + (18 - 16) * 32
        ld      de,#5000 + (17 - 16) * 32
        ld      a,8
.l:     push    hl
        push    de
        ld      bc,4 * 32
        ldir
        pop     de
        pop     hl
        inc     h
        inc     d
        dec     a
        jr      nz,.l
        ld      h,21
        jp      clr_row

; sendq: the words of LINE (HL) each in '...' for the Pi's shell, so that
; ! $ & ( ) ` ~ in names stay as they are; ' itself is sent as '''
sendq:  ld      a,"'"
        call    sendc
.l:     ld      a,(hl)
        or      a
        jr      z,.end
        push    hl
        ld      hl,q_sp
        cp      ' '
        jr      z,.s
        ld      hl,q_q
        cp      "'"
        jr      z,.s
        pop     hl
        call    sendc
        inc     hl
        jr      .l
.s:     call    sendstr
        pop     hl
        inc     hl
        jr      .l
.end:   ld      a,"'"
        jp      sendc
q_sp:   db      "' '", 0
q_q:    db      "'", 92, "''", 0

sendstr:
        ld      a,(hl)
        or      a
        ret     z
        call    sendc
        inc     hl
        jr      sendstr

sendc:  ld      e,a
        ld      bc,UART_ST
.w:     in      a,(c)
        bit     0,a
        jr      z,.nrx
        ld      bc,UART_RX      ; drain the echo
        in      a,(c)
        ld      bc,UART_ST
        jr      .w
.nrx:   and     2
        jr      nz,.w
        out     (c),e
        ret

pause:  ld      hl,DELAY
.l:     ld      bc,UART_ST
        in      a,(c)
        rrca
        jr      nc,.n
        ld      bc,UART_RX
        in      a,(c)
.n:     dec     hl
        ld      a,h
        or      l
        jr      nz,.l
        ret

; ---------------------------------------------------------------- keyboard
; getkey: waits for all keys up, then a key; A = ASCII, 13 ENTER, 12 DELETE
; (CS+0), 27 BREAK (CS+SPACE). Letters upper case, CS = lower case,
; SS + V / M 0 J Z N L K = / . _ - : , = +

getkey: call    scan
        jr      nz,getkey
.wait:  call    scan_clk
        jr      z,.wait
        ld      e,a
        ld      hl,#1000        ; debounce
.d:     dec     hl
        ld      a,h
        or      l
        jr      nz,.d
        ld      a,e
        ret

; scan: NZ and A = the key, Z = none
scan:   ld      bc,#7FFE        ; SS = row #7F bit 1
        in      a,(c)
        cpl
        and     2
        ld      d,a
        ld      bc,#FEFE        ; CS = row #FE bit 0
        in      a,(c)
        cpl
        and     1
        or      d
        ld      d,a             ; D bit 0 = CS, bit 1 = SS
        ld      hl,keys
        ld      bc,#FEFE
.row:   in      a,(c)
        cpl
        and     #1F
        ld      e,5
.bit:   rrca
        jr      nc,.next
        push    af
        ld      a,(hl)
        or      a               ; a shift key itself
        jr      nz,.found
        pop     af
.next:  inc     hl
        dec     e
        jr      nz,.bit
        rlc     b
        jr      c,.row
    IFDEF EMU
        xor     a               ; no key: Kempston (000FUDLR; FF = none)
        in      a,(#1F)
        ld      e,a
        and     #E0
        jr      nz,.none
    ELSE
        ld      bc,#06EF        ; no key: the joysticks (START A C B U D L R, 1 = down)
        in      a,(c)
        ld      e,a
        and     #E0
        jr      z,.nf
        set     4,e             ; A, C, START: fire too
.nf:
    ENDIF
        ld      a,e
        and     #1F
        jr      z,.none
        ld      hl,.joyk
        ld      b,5
.j:     rrca
        jr      c,.jk
        inc     hl
        djnz    .j
.none:  xor     a               ; Z
        ret
.jk:    ld      a,(hl)
        or      a
        ret
.joyk:  db      "8567", "0"     ; right left down up fire: the cursor keys
.found: pop     af
        ld      a,(hl)
        bit     1,d
        jr      nz,.ss
        bit     0,d
        jr      z,.ret
        cp      '0'             ; CS
        jr      nz,.n0
        ld      a,12
        jr      .ret
.n0:    cp      ' '
        jr      nz,.n1
        ld      a,27
        jr      .ret
.n1:    cp      'A'
        jr      c,.ret
        or      #20             ; lower case
        jr      .ret
.ss:    or      #80             ; SS + key: the key + #80
.ret:   or      a               ; NZ (no key code is 0)
        ret

keys:   db      0, "ZXCV"       ; #FE (CS)
        db      "ASDFG"         ; #FD
        db      "QWERT"         ; #FB
        db      "12345"         ; #F7
        db      "09876"         ; #EF
        db      "POIUY"         ; #DF
        db      13, "LKJH"      ; #BF
        db      " ", 0, "MNB"   ; #7F (SS)

; ---------------------------------------------------------------- screen

; The screen (after desxtop by kolnogorov: the look, not its code): a title
; bar with the Spectrum stripes, the text below, the status row 22 and the
; key help row 23 in the bar colours; 42 columns of 6-pixel characters.

; cls: the empty frame in the theme's colours and border
cls:
    IFNDEF EMU
        call    clk_new         ; the title clock again
    ENDIF
        ld      hl,#4000
        ld      de,#4001
        ld      bc,6144
        ld      (hl),0
        ldir
        ld      a,(C_NORM)      ; rows 1..21
        ld      hl,#5800
        ld      bc,24 * 32
        call    fill
        ld      a,(C_TITLE)
        ld      hl,#5800
        ld      c,32
        call    fill
        ld      a,(C_STAT)
        ld      hl,#5800 + 22 * 32
        ld      c,32
        call    fill
        ld      a,(C_FOOT)
        ld      c,32
        call    fill            ; HL went on to row 23
        ld      hl,#4000 + 26   ; the stripes: cells 26..30 of row 0,
        ld      a,1             ; ink in the lower right half
.s:     ld      b,5
        push    hl
.s1:    ld      (hl),a
        inc     l
        djnz    .s1
        pop     hl
        inc     h
        scf
        rla
        jr      nc,.s
        ld      hl,#5800 + 26
        ld      a,(C_STR0)
        ld      (hl),a
        inc     l
        ld      (hl),#56        ; yellow on red
        inc     l
        ld      (hl),#74        ; green on yellow
        inc     l
        ld      (hl),#65        ; cyan on green
        inc     l
        ld      a,(C_STR4)
        ld      (hl),a
        call    w_icon          ; the WiFi state
        ld      a,(C_BORD)
        out     (#FE),a
        ret

; fill: A into BC bytes (BC > 0) from HL; HL after them
fill:   ld      (hl),a
        inc     hl
        dec     bc
        ld      e,a
        ld      a,b
        or      c
        ld      a,e
        jr      nz,fill
        ret

; set_pal: the colours of THEME, the font FONTN
set_pal:
        ld      a,(FONTN)
        and     1
        ld      (FONTN),a
    IFDEF EMU
        ld      hl,font6_0
        ld      (FONTP),hl
    ELSE
        call    font_load
    ENDIF
        ld      a,(THEME)
        and     1
        ld      (THEME),a
        add     a,a
        ld      l,a
        add     a,a
        add     a,a
        add     a,l             ; * NPAL (10)
        ld      l,a
        ld      h,0
        ld      de,themes
        add     hl,de
        ld      de,PAL
        ld      bc,NPAL
        ldir
        ret

;               title norm  dir   sel   det   stat  foot  str0  str4  border
themes: db      #47,  #38,  #39,  #69,  #79,  #46,  #47,  #42,  #68,  7       ; Classic
        db      #4F,  #07,  #45,  #68,  #38,  #46,  #47,  #4A,  #69,  0       ; Dark

print:  ld      a,(hl)
        or      a
        ret     z
        inc     hl
        cp      13
        jr      nz,.i
        call    newline
        jr      print
.i:     cp      1
        jr      nz,.c
        ld      a,#FF
        ld      (INVF),a
        jr      print
.c:     call    putch
        jr      print

newline:
        push    hl
        ld      hl,(CUR_RC)
        ld      l,0
        inc     h
        ld      (CUR_RC),hl
        pop     hl
        ret

; putch: A at CUR_RC (L = column 0..COLS-1, H = row), advances; rows past 23
; stay on 23. The 6 pixels of the cell are replaced, the rest kept: x = 6 *
; column, so the cell starts at bit 7, 5, 3 or 1 of a byte; one code path for
; each (a byte merge: new = old xor ((glyph xor old) and mask)).
putch:  push    hl
        push    de
        push    bc
        sub     ' '
        jr      nc,.ok
        xor     a
.ok:    cp      96
        jr      c,.ok2
        xor     a
.ok2:   ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      de,(FONTP)
        add     hl,de
        ex      de,hl           ; DE = glyph
        ld      bc,(CUR_RC)     ; C = col, B = row
        ld      a,b
        cp      24
        jr      c,.r
        ld      b,23
.r:     ld      a,c             ; x = col * 6
        add     a,a
        add     a,c
        add     a,a
        push    af              ; (x and 7 below)
        rrca                    ; screen address: 010r r000 rrrx xxxx
        rrca
        rrca
        and     31
        ld      c,a
        ld      a,b
        and     7
        rrca
        rrca
        rrca
        or      c
        ld      l,a
        ld      a,b
        and     #18
        or      #40
        ld      h,a
        ld      a,(INVF)
        and     #FC
        ld      c,a             ; C = #FC: inverted (a hot key)
        xor     a
        ld      (INVF),a
        ld      b,8
        pop     af
        and     7
        jr      z,.p0
        cp      4
        jr      c,.p2
        jr      z,.p4
.p6:    ld      a,(de)          ; bits 1..0 + the next byte's 7..4
        xor     c
        rlca
        rlca
        push    af
        xor     (hl)
        and     #03
        xor     (hl)
        ld      (hl),a
        inc     l
        pop     af
        xor     (hl)
        and     #F0
        xor     (hl)
        ld      (hl),a
        dec     l
        inc     de
        inc     h
        djnz    .p6
        jr      .next
.p4:    ld      a,(de)          ; bits 3..0 + the next byte's 7..6
        xor     c
        rrca
        rrca
        rrca
        rrca
        push    af
        xor     (hl)
        and     #0F
        xor     (hl)
        ld      (hl),a
        inc     l
        pop     af
        xor     (hl)
        and     #C0
        xor     (hl)
        ld      (hl),a
        dec     l
        inc     de
        inc     h
        djnz    .p4
        jr      .next
.p2:    ld      a,(de)          ; bits 5..0
        xor     c
        rrca
        rrca
        xor     (hl)
        and     #3F
        xor     (hl)
        ld      (hl),a
        inc     de
        inc     h
        djnz    .p2
        jr      .next
.p0:    ld      a,(de)          ; bits 7..2
        xor     c
        xor     (hl)
        and     #FC
        xor     (hl)
        ld      (hl),a
        inc     de
        inc     h
        djnz    .p0
.next:  ld      hl,(CUR_RC)
        inc     l
        ld      a,l
        cp      COLS
        jr      c,.s
        ld      l,0
        inc     h
.s:     ld      (CUR_RC),hl
        pop     bc
        pop     de
        pop     hl
        ret

; clr_row: row H blanked (pixels only), CUR_RC := row H, column 0;
; clr_rows: B rows from H
clr_row:
        ld      b,1
clr_rows:
        ld      l,0
        ld      (CUR_RC),hl
.row:   push    bc
        push    hl
        ld      a,h             ; 010r r000 rrr0 0000
        and     7
        rrca
        rrca
        rrca
        ld      l,a
        ld      a,h
        and     #18
        or      #40
        ld      h,a
        ld      c,8
.line:  push    hl
        ld      b,32
.z:     ld      (hl),0
        inc     l
        djnz    .z
        pop     hl
        inc     h
        dec     c
        jr      nz,.line
        pop     hl
        inc     h
        pop     bc
        djnz    .row
        ret

    IFNDEF EMU
; font_load: font FONTN (0/1) of font6.bin (resource=font6.bin,FONTPG: "KSF6"
; and the two fonts of font6.inc, 768 bytes each) into FONTRAM; without
; that file the 48K ROM's own font (SRAM page ROM48, #3D00), one pixel left
font_load:
        ld      hl,FONTRAM
        ld      (FONTP),hl
        ld      a,#80 | FONTPG
        WIN_OUT
        ld      hl,#C000
        ld      de,f_magic
        ld      b,4
.m:     ld      a,(de)
        cp      (hl)
        jr      nz,.rom
        inc     hl
        inc     de
        djnz    .m
        ld      a,(FONTN)
        or      a
        jr      z,.c
        ld      hl,#C004 + 768
.c:     ld      de,FONTRAM
        ld      bc,768
        ldir
        jr      .end
.rom:   ld      a,#80 | ROM48
        WIN_OUT
        ld      hl,#C000 + #3D00
        ld      de,FONTRAM
        ld      bc,768
.r:     ld      a,(hl)
        add     a,a
        ld      (de),a
        inc     hl
        inc     de
        dec     bc
        ld      a,b
        or      c
        jr      nz,.r
.end:   xor     a
        WIN_OUT
        ret
f_magic: db     "KSF6"
    ENDIF

; ---------------------------------------------------------------- texts

msg_title:  db  "KS1 Pentagon 512", 0
msg_items:  db  "M", 1, "ode", 13
            db  " ", 1, "Memory", 13
            db  " ", 1, "CPU", 13
            db  " Joy ", 1, "1", 13
            db  " Joy ", 1, "2", 13
            db  " ", 1, "KeyJoy keys", 13
            db  13, " ", 1, "Settings", 13
            db  13, " ", 1, "WiFi", 13
            db  13, " ", 1, "Back to the program", 0
msg_esx:    db  "esxDOS", 0
msg_trdos:  db  "TR-DOS", 0
msg_moff:   db  "OFF   ", 0
msg_nochg:  db  "     ", 0
msg_onexit: db  " exit", 0
msg_512:    db  "512K", 0
msg_128:    db  "128K", 0
msg_mkeys:  db  "Q/A 7/6 move  ENTER/0 use  DEL disk out", 0
msg_drives: db  "Drives", 0
msg_drvesx: db  "Drives (TR-DOS mode)", 0
msg_sym:    db  " Sym + ", 0
msg_about:  db  "TBBlue Board Pentagon 1024 Core v1.0b", 13
            db  " 2026. Vertigo/Claude", 0
msg_wait:   db  "Pi...", 0
msg_empty:  db  "Empty line.", 13, 0
msg_none:   db  "No answer from trdosd on the Pi", 13
            db  "(.picopy trdosd.py?)", 13, 0
msg_anykey: db  13, "Any key.", 0
cmd_cr:     db  13, 0
cmd_py:     db  "python /NextPi/trdosd.py --trd ", 0

keys_up:                        ; waits until no key (shifts, joystick too) is down
        xor     a
        in      a,(#FE)
        cpl
        and     #1F
        jr      nz,keys_up
        call    scan
        jr      nz,keys_up
        ld      hl,#1000
.d:     dec     hl
        ld      a,h
        or      l
        jr      nz,.d
        xor     a
        in      a,(#FE)
        cpl
        and     #1F
        jr      nz,keys_up
        ret

        include "browse.asm"
        include "settings.asm"
        include "keyjoy.asm"
        include "cfgfile.asm"
    IFNDEF EMU
        include "wifi.asm"
    ELSE
WSTAT   equ     #9B70           ; (no ESP in the emulator build: no WiFi page)
w_probe:
wifi:   ret
w_icon: ret
w_mval: ret
    ENDIF
    IFNDEF EMU
        include "clock.asm"
    ELSE
scan_clk equ    scan
    ENDIF

    IFDEF EMU
        display "EMUEND ",/H,$
        assert  $ <= #8000
        org     #B500           ; above our variables: the font
        include "font6.inc"
        assert  $ <= #C000
        savesna "build/mgr_emu.sna", emu
    ELSE
        display "END ",/H,$
        assert  $ <= #4000
        savebin "build/mgr.rom", 0, #4000
    ENDIF
