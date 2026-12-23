; Settings page of the manager (included by mgr.asm): the configuration
; registers of the core (cfg_rd / cfg_wr, machine_pentagon.vhd). As every
; menu: Q/A 7/6 (joystick) move, ENTER / 0 (fire) change the item under the
; cursor, its inverted letter changes it at once; S store in the DS1307
; (#E2 := #53: used at power-up) and ks1.cfg (cfgfile.asm), F defaults (everything on, ABC; the modes
; and speeds stay), B / BREAK / SPACE back. Theme and font are the manager's
; own (LOOK, kept in ks1.cfg only): cfg_rd / cfg_wr take them as a register.

NSET    equ     17              ; items of s_tab
    IFNDEF EMU
NSALL   equ     NSET + 1        ; and the clock (clock.asm)
    ELSE
NSALL   equ     NSET
    ENDIF
LOOK    equ     #F0             ; not a register: the manager's theme (bit 0) and font (bit 1)
SROW    equ     2               ; first row of the list
WIN     equ     16              ; rows of the list on the screen (it scrolls)
SVCOL   equ     24              ; value column
STOPL   equ     #9B60           ; the list line at the top of the window
SPOS    equ     #9B61           ; the scroll bar: first row of its bright part

settings:
        xor     a
        ld      (SCUR),a
        ld      (STOPL),a
.page:  call    cls
        ld      hl,0
        ld      (CUR_RC),hl
        ld      hl,msg_stitle
        call    print
        ld      hl,22 << 8 | 0
        ld      (CUR_RC),hl
        ld      hl,msg_skeys
        call    print
        ld      hl,(SROW + WIN + 1) << 8 | 1
        ld      (CUR_RC),hl
        ld      hl,msg_sboot
        call    print
        ld      a,#E2
        call    cfg_rd
        ld      hl,msg_yes
        rlca
        jr      c,.boot
        ld      hl,msg_no
.boot:  call    print
.all:   call    s_win
.paint: call    s_bar
.key:   call    getkey
        cp      27
        ret     z
        cp      ' '
        ret     z
        cp      13
        jp      z,.chg
        cp      '0'
        jp      z,.chg
        cp      '7'
        jr      z,.up
        cp      '6'
        jr      z,.dn
        and     #DF
        cp      'Q'
        jr      z,.up
        cp      'A'
        jr      z,.dn
        cp      'O'
        jp      z,.gup
        cp      'P'
        jr      z,.gdn
        cp      'B'
        ret     z
        cp      'S'
        jp      z,.save
        cp      'F'
        jp      z,.def
    IFNDEF EMU
        cp      'K'
        jr      nz,.nk
        ld      a,NSET          ; the clock
        jr      .hit2
.nk:
    ENDIF
        ld      e,a             ; an item's letter: cursor there, change it
        ld      hl,s_tab + 6
        ld      bc,7
        xor     a
.hk:    push    af
        ld      a,(hl)
        cp      e
        jr      z,.hit
        pop     af
        add     hl,bc
        inc     a
        cp      NSET
        jr      c,.hk
        jr      .key
.hit:   pop     af
.hit2:  ld      (SCUR),a
        call    s_show
        call    nz,s_win
        call    s_bar
        jp      .chg
.up:    ld      a,(SCUR)
        or      a
        jr      z,.key
        dec     a
.cur:   ld      (SCUR),a
        call    s_show
        jr      nz,.all
        jr      .paint
.dn:    ld      a,(SCUR)
        cp      NSALL - 1
        jp      nc,.key
        inc     a
        jr      .cur

.gdn:   ld      a,(SCUR)        ; P: the next group, its heading at the top
        call    s_lnof
.g1:    inc     hl
        ld      a,(hl)
        cp      #FD
        jp      z,.key          ; the last group
        cp      #FF
        jr      z,.g1
        cp      #80
        jr      c,.g1
        inc     hl
        ld      a,(hl)
        ld      (SCUR),a
        dec     hl
        ld      de,s_lay
        or      a
        sbc     hl,de
        ld      a,l
        cp      NLINES - WIN + 1
        jr      c,.g2
        ld      a,NLINES - WIN
.g2:    ld      (STOPL),a
        call    s_show
        jp      .all
.gup:   ld      a,(SCUR)        ; O: the first item of this group, or of the one before
        call    s_lnof
        ld      b,a
.u1:    dec     hl              ; back to the heading of the group
        ld      a,(hl)
        cp      #80
        jr      c,.u1
        cp      #FF
        jr      z,.u1
        inc     hl
        ld      a,(hl)
        dec     hl
        ld      c,a
        ld      a,(SCUR)
        cp      c
        jr      nz,.u3          ; not its first item: go there
        ld      de,s_lay
        push    hl
        or      a
        sbc     hl,de
        pop     hl
        jp      z,.key          ; the first group
.u2:    dec     hl
        ld      a,(hl)
        cp      #80
        jr      c,.u2
        cp      #FF
        jr      z,.u2
.u3:    inc     hl
        ld      a,(hl)
        jr      .cur

.chg:   ld      a,(SCUR)
    IFNDEF EMU
        cp      NSET
        jr      c,.tab
.clk:   call    clk_page        ; the clock page
        jp      .page
.tab:
    ENDIF
        call    s_item
        call    s_find
        ld      a,b
        cp      2
        jr      c,.first
        inc     hl
        inc     hl
        inc     hl
        jr      .set
.first: ld      hl,(SFIRST)
.set:   ld      a,d             ; new = (value and not mask) or the next one
        cpl
        and     c
        ld      c,a
        ld      a,e
        cp      #E0
        ld      a,c
        jr      nz,.nr
        and     #7F             ; #E0: never the reset bit
.nr:    or      (hl)
        ld      c,a
        ld      a,e
        ld      e,c
        cp      LOOK
        push    af
        call    cfg_wr
        pop     af
        jp      z,.page         ; another look: the page again
        call    s_stat0
        ld      a,(SCUR)
        call    s_row
        jp      .key

.def:   ld      e,0
        ld      a,#0E
        call    cfg_wr
        ld      a,#0F
        call    cfg_wr
        ld      a,#E1
        call    cfg_wr
        call    s_stat0
        ld      hl,msg_sdef
        call    print
        jp      .all

.save:  ld      e,#53
        ld      a,#E2
        call    cfg_wr          ; leaves BC = #FD3B, index #E2
        ld      hl,0
.busy:  in      a,(c)
        rrca
        jr      nc,.saved
        dec     hl
        ld      a,h
        or      l
        jr      nz,.busy
        ld      hl,msg_srtc
        jr      .stat
.saved: ld      hl,21 << 8 | 1  ; and ks1.cfg (joysticks, KeyJoy) on the card
        call    s_clr
        call    cfg_file
        call    print
        ld      hl,msg_ssaved
.stat:  push    hl
        call    s_stat0
        pop     hl
        call    print
        jp      .key

; status line (row 20) cleared, CUR_RC there; s_clr: row H, from column L
s_stat0:
        ld      hl,20 << 8 | 1
s_clr:  push    hl
        ld      (CUR_RC),hl
        ld      a,COLS
        sub     l
        ld      b,a
.c:     ld      a,' '
        push    bc
        call    putch
        pop     bc
        djnz    .c
        pop     hl
        ld      (CUR_RC),hl
        ret

; item A: its label and value, if its line is in the window
s_row:  push    af
        call    s_lnof
        ld      hl,STOPL
        sub     (hl)
        jr      c,.no
        cp      WIN
        jr      nc,.no
        add     a,SROW
        ld      h,a
        ld      l,2
        ld      (CUR_RC),hl
        pop     af
    IFNDEF EMU
        cp      NSET
        jr      nc,s_crow
    ENDIF
        call    s_item
        push    hl
        ld      a,(hl)
        inc     hl
        ld      h,(hl)
        ld      l,a
        call    print
        ld      hl,(CUR_RC)
        ld      l,SVCOL
        ld      (CUR_RC),hl
        pop     hl
        call    s_find
        inc     hl
        ld      a,(hl)
        inc     hl
        ld      h,(hl)
        ld      l,a
        jp      print
.no:    pop     af
        ret

    IFNDEF EMU
s_crow: ld      hl,sl_clk       ; the clock: the date and time now
        call    print
        ld      hl,(CUR_RC)
        ld      l,SVCOL
        ld      (CUR_RC),hl
        call    rtc_rd
        ld      hl,st_none
        jp      c,print
        ld      hl,CLKNEW
        push    hl
        call    clk_fmt
        pop     hl
        jp      print
    ENDIF

; s_lnof: item A: A = its line in s_lay, HL = there
s_lnof: ld      hl,s_lay
        ld      b,0
.l:     cp      (hl)
        jr      z,.f
        inc     hl
        inc     b
        jr      .l
.f:     ld      a,b
        ret

; s_code: A = s_lay line A (HL there)
s_code: ld      hl,s_lay
        add     a,l
        ld      l,a
        jr      nc,.n
        inc     h
.n:     ld      a,(hl)
        ret

; s_show: the window moved so the cursor item is in it (and the heading
; above it when going up); NZ = it moved
s_show: ld      a,(SCUR)
        call    s_lnof
        ld      c,a             ; its line
        ld      b,a
        dec     hl
        ld      a,(hl)
        cp      #80
        jr      c,.t
        cp      #FF
        jr      z,.t
        dec     b               ; a heading just above: it too
.t:     ld      a,(STOPL)
        cp      b
        jr      c,.lo
        jr      z,.lo
        ld      a,b             ; above the window
        jr      .mv
.lo:    add     a,WIN
        ld      e,a
        ld      a,c
        cp      e
        jr      c,.ok
        sub     WIN - 1         ; below it
.mv:    ld      (STOPL),a
        ld      a,1
        or      a
        ret
.ok:    xor     a
        ret

; s_win: the lines of the window
s_win:  ld      h,SROW
        ld      b,WIN
        call    clr_rows
        ld      b,0
.l:     push    bc
        ld      a,(STOPL)
        add     a,b
        cp      NLINES
        jr      nc,.nx
        call    s_code
        cp      #FF
        jr      z,.nx
        cp      #80
        jr      c,.it
        and     #7F             ; a heading
        add     a,a
        ld      e,a
        ld      d,0
        ld      hl,s_heads
        add     hl,de
        ld      e,(hl)
        inc     hl
        ld      d,(hl)
        pop     bc
        push    bc
        ld      a,b
        add     a,SROW
        ld      h,a
        ld      l,1
        ld      (CUR_RC),hl
        ex      de,hl
        call    print
        jr      .nx
.it:    call    s_row
.nx:    pop     bc
        inc     b
        ld      a,b
        cp      WIN
        jr      c,.l
        ret

; s_bar: the colours of the window: headings, the cursor, the scroll bar
; (column 31: its bright part = the lines shown)
TLEN    equ     WIN * WIN / NLINES
s_bar:  ld      a,(STOPL)       ; SPOS = STOPL * (WIN - TLEN) / (NLINES - WIN)
        ld      b,a
        inc     b
        xor     a
.m:     dec     b
        jr      z,.d
        add     a,WIN - TLEN
        jr      .m
.d:     ld      c,0
.v:     sub     NLINES - WIN
        jr      c,.e
        inc     c
        jr      .v
.e:     ld      a,c
        ld      (SPOS),a
        ld      hl,#5800 + SROW * 32
        ld      b,0
.l:     push    bc
        push    hl
        ld      a,(C_NORM)
        ld      e,a
        ld      a,(STOPL)
        add     a,b
        cp      NLINES
        jr      nc,.f
        call    s_code
        cp      #FF
        jr      z,.f
        cp      #80
        jr      c,.i
        ld      a,(C_DIR)
        ld      e,a
        jr      .f
.i:     ld      hl,SCUR
        cp      (hl)
        jr      nz,.f
        ld      a,(C_SEL)
        ld      e,a
.f:     pop     hl
        ld      a,e
        ld      bc,31
        call    fill
        pop     bc
        ld      a,(SPOS)
        ld      c,a
        ld      a,b
        sub     c
        jr      c,.tr
        cp      TLEN
        jr      nc,.tr
        ld      a,(C_SEL)
        jr      .st
.tr:    ld      a,(C_TITLE)
.st:    ld      (hl),a
        inc     hl
        inc     b
        ld      a,b
        cp      WIN
        jr      c,.l
        ret

; the list: items of s_tab (and the clock), #80 + n heading n, #FF blank
s_lay:  db      #80, 0, 1, 2, 3, #FF
        db      #81, 4, 5, 6, 7, 8, 9, #FF
        db      #82, 10, 11, 12, #FF
        db      #83, 13, 14, #FF
    IFNDEF EMU
        db      #84, 15, 16, NSET
    ELSE
        db      #84, 15, 16
    ENDIF
NLINES  equ     $ - s_lay
        db      #FD
        assert  NLINES > WIN

s_heads:    dw  sh_mach, sh_snd, sh_vid, sh_sd, sh_mgr
sh_mach:    db  "Machine", 0
sh_snd:     db  "Sound", 0
sh_vid:     db  "Video and input", 0
sh_sd:      db  "SD card", 0
sh_mgr:     db  "Manager", 0

; HL = item A of s_tab
s_item: ld      l,a
        ld      h,0
        ld      e,l
        ld      d,h
        add     hl,hl
        add     hl,hl
        add     hl,hl
        sbc     hl,de           ; * 7 (CF = 0 after the adds)
        ld      de,s_tab
        add     hl,de
        ret

; item HL: E = register, D = mask, C = register value, HL = the entry of
; the value (db value, dw text), B = entries from it to the end of the list
; (0: an unknown value, HL = the first), SFIRST = the first entry
s_find: inc     hl
        inc     hl
        ld      e,(hl)
        inc     hl
        ld      d,(hl)
        inc     hl
        ld      a,(hl)
        inc     hl
        ld      h,(hl)
        ld      l,a
        ld      a,e
        push    de
        call    cfg_rd
        pop     de
        ld      c,a
        ld      b,(hl)
        inc     hl
        ld      (SFIRST),hl
.f:     ld      a,c
        and     d
        cp      (hl)
        ret     z
        inc     hl
        inc     hl
        inc     hl
        djnz    .f
        ld      hl,(SFIRST)
        ret

; items: dw label, db register, mask, dw values (db count, count * (db value,
; dw text)), db the hot key (the inverted letter of the label)
s_tab:  dw      sl_mode : db #E0, #44 : dw sv_mode : db 'O'
        dw      sl_mem  : db #E0, #02 : dw sv_mem  : db 'M'
        dw      sl_cpu  : db #E0, #18 : dw sv_cpu  : db 'C'
        dw      sl_bus  : db #0F, #80 : dw sv_bus  : db 'X'
        dw      sl_ay   : db #0E, #01 : dw sv_on1  : db 'Y'
        dw      sl_ts   : db #0E, #02 : dw sv_on2  : db 'T'
        dw      sl_ster : db #E1, #C0 : dw sv_ster : db 'E'
        dw      sl_gs   : db #E1, #01 : dw sv_on1  : db 'G'
        dw      sl_saa  : db #E1, #02 : dw sv_on2  : db 'P'
        dw      sl_cov  : db #0F, #08 : dw sv_on8  : db 'V'
        dw      sl_ulap : db #0F, #01 : dw sv_on1  : db 'L'
        dw      sl_kemp : db #E1, #08 : dw sv_on8  : db 'J'
        dw      sl_mous : db #E1, #04 : dw sv_on4  : db 'U'
        dw      sl_sd   : db #0E, #80 : dw sv_on80 : db 'D'
        dw      sl_zc   : db #E1, #10 : dw sv_on10 : db 'Z'
        dw      sl_thm  : db LOOK, #01 : dw sv_thm : db 'H'
        dw      sl_fnt  : db LOOK, #02 : dw sv_fnt : db 'N'

sv_mode: db 3, #00 : dw st_esx  : db #04 : dw st_trd  : db #40 : dw st_off
sv_bus:  db 2, #00 : dw st_off  : db #80 : dw st_on
sv_mem:  db 2, #00 : dw st_512  : db #02 : dw st_128
sv_cpu:  db 3, #00 : dw st_35   : db #08 : dw st_7    : db #10 : dw st_14
sv_ster: db 3, #00 : dw st_abc  : db #40 : dw st_acb  : db #80 : dw st_mono
sv_on1:  db 2, #00 : dw st_on   : db #01 : dw st_off
sv_on2:  db 2, #00 : dw st_on   : db #02 : dw st_off
sv_on4:  db 2, #00 : dw st_on   : db #04 : dw st_off
sv_on8:  db 2, #00 : dw st_on   : db #08 : dw st_off
sv_on10: db 2, #00 : dw st_on   : db #10 : dw st_off
sv_on80: db 2, #00 : dw st_on   : db #80 : dw st_off
sv_thm:  db 2, #00 : dw st_clas : db #01 : dw st_dark
sv_fnt:  db 2, #00 : dw st_rbnd : db #02 : dw st_ks1

sl_mode: db "M", 1, "ode on start", 0
sl_mem:  db 1, "Memory", 0
sl_cpu:  db 1, "CPU on start", 0
sl_bus:  db "E", 1, "xpansion bus", 0
sl_ay:   db "A", 1, "Y", 0
sl_ts:   db 1, "TurboSound (2 AY)", 0
sl_ster: db "AY st", 1, "ereo", 0
sl_gs:   db 1, "General Sound", 0
sl_saa:  db 1, "Philips SAA1099", 0
sl_cov:  db "Co", 1, "vox / SounDrive", 0
sl_ulap: db "U", 1, "LA+", 0
sl_kemp: db "Kempston ", 1, "joystick", 0
sl_mous: db "Kempston mo", 1, "use", 0
sl_sd:   db "SD car", 1, "d (all)", 0
sl_zc:   db "SD ", 1, "Z-Controller", 0
sl_thm:  db "T", 1, "heme (ks1.cfg)", 0
sl_fnt:  db "Fo", 1, "nt (ks1.cfg)", 0
st_clas: db "Classic", 0
st_dark: db "Dark   ", 0
st_rbnd: db "Rebound", 0
st_ks1:  db "KS1    ", 0
st_esx:  db "esxDOS ", 0
st_trd:  db "TR-DOS ", 0
st_512:  db "512K   ", 0
st_128:  db "128K   ", 0
st_35:   db "3.5 MHz", 0
st_7:    db "7 MHz  ", 0
st_14:   db "14 MHz ", 0
st_abc:  db "ABC    ", 0
st_acb:  db "ACB    ", 0
st_mono: db "mono   ", 0
st_on:   db "on     ", 0
st_off:  db "off    ", 0
sl_clk:  db "Cloc", 1, "k (RTC)", 0
st_none: db "no clock", 0

msg_stitle: db "Settings", 0
msg_skeys:  db "Q/A 7/6 move  ENTER/0 change  O/P group", 13
            db 1, "Save  de", 1, "faults  ", 1, "Back", 0
msg_sboot:  db "Saved ones used at power-up: ", 0
msg_yes:    db "yes", 0
msg_no:     db "no ", 0
msg_ssaved: db "Saved.", 0
msg_sdef:   db "Defaults (S = save them).", 0
msg_srtc:   db "The RTC does not answer.", 0
