; The clock of the manager (included by mgr.asm, not in the EMU build): the
; Gluk CMOS of the core (#EFF7 bit 7 on, #DFF7 address, #BFF7 data;
; gluk_rtc.vhd, the DS1307 of the Next behind it). The date and time in the
; title bar of every page (clk_tick from the key waits), the Clock item of
; Settings and its page (clk_page): Q/A 7/6 field, O/P 5/8 - / +, ENTER / 0
; set (seconds 0), B / BREAK / SPACE back.
; #EFF7 is the program's: we add bit 7 and put its value back (#02EF). The
; CMOS address the program chose last is not kept.

CLKCOL  equ     20              ; "dd.mm.yy hh:mm" in the title, before the stripes
CLKT    equ     2000            ; key scans between two looks at the clock (~0.2 s)
RTCB    equ     #9B20           ; sec, min, hour, date, month, year (BCD, 6)
RTCDM   equ     #9B26           ; #04: the CMOS counts in binary (register B bit 2)
EFSV    equ     #9B27           ; the program's #EFF7
CLKS    equ     #9B28           ; the text in the title (15; 0 = to be printed)
CLKN    equ     #9B38           ; scans to the next look (2)
CLKNEW  equ     #9B40           ; a new text (15)
CFLD    equ     #9B50           ; the clock page: field
CEDIT   equ     #9B58           ; the clock page: the values edited (as RTCB, 6)

rtc_on: ld      bc,#02EF
        in      a,(c)
        ld      (EFSV),a
        or      #80
        ld      b,#EF
        ld      c,#F7
        out     (c),a
        ld      a,#0B           ; binary or BCD
        call    rtc_get
        and     4
        ld      (RTCDM),a
        ret

rtc_off:
        ld      a,(EFSV)
        ld      bc,#EFF7
        out     (c),a
        ret

; A := CMOS register A; rtc_put: register A := E
rtc_get:
        ld      bc,#DFF7
        out     (c),a
        ld      b,#BF
        in      a,(c)
        ret
rtc_put:
        ld      bc,#DFF7
        out     (c),a
        ld      b,#BF
        out     (c),e
        ret

; rtc_rd: the time to RTCB; C = no clock (a month not 1..12)
rtc_rd: call    rtc_on
        ld      d,0
.u:     ld      a,#0A           ; not while it is being updated
        call    rtc_get
        rlca
        jr      nc,.r
        dec     d
        jr      nz,.u
.r:     ld      hl,rtc_regs
        ld      de,RTCB
.l:     ld      a,(hl)
        inc     a
        jr      z,.d
        dec     a
        push    hl
        push    de
        call    rtc_get
        call    rtc_bcd
        pop     de
        ld      (de),a
        inc     de
        pop     hl
        inc     hl
        jr      .l
.d:     call    rtc_off
        ld      a,(RTCB + 4)
        dec     a
        cp      #12
        ccf
        ret

rtc_regs:   db  0, 2, 4, 7, 8, 9, #FF

; rtc_bcd: A (as the CMOS counts) to BCD; rtc_bin: BCD A to the CMOS way
rtc_bcd:
        push    bc
        ld      c,a
        ld      a,(RTCDM)
        or      a
        ld      a,c
        jr      z,.x
        ld      b,0
.t:     sub     10
        jr      c,.e
        inc     b
        jr      .t
.e:     add     a,10
        ld      c,a
        ld      a,b
        rlca
        rlca
        rlca
        rlca
        or      c
.x:     pop     bc
        ret

rtc_bin:
        push    bc
        ld      c,a
        ld      a,(RTCDM)
        or      a
        ld      a,c
        jr      z,.x
        call    bcd2b
.x:     pop     bc
        ret

; BCD A to binary (B used)
bcd2b:  ld      c,a
        and     #F0
        rrca
        ld      b,a             ; tens * 8
        rrca
        rrca
        add     a,b             ; tens * 10
        ld      b,a
        ld      a,c
        and     #0F
        add     a,b
        ret

; clk_fmt: RTCB as "dd.mm.yy hh:mm" at HL (0 at the end)
clk_fmt:
        ld      de,clk_ord
.l:     ld      a,(de)
        inc     de
        or      a
        jr      z,.e
        cp      8
        jr      nc,.c
        push    de
        push    hl
        ld      e,a
        ld      d,0
        ld      hl,RTCB
        add     hl,de
        ld      a,(hl)
        pop     hl
        pop     de
        call    clk_2
        jr      .l
.c:     ld      (hl),a
        inc     hl
        jr      .l
.e:     ld      (hl),a
        ret

; BCD A as two digits at HL
clk_2:  ld      c,a
        rrca
        rrca
        rrca
        rrca
        and     #0F
        add     a,'0'
        ld      (hl),a
        inc     hl
        ld      a,c
        and     #0F
        add     a,'0'
        ld      (hl),a
        inc     hl
        ret

clk_ord:    db  3, '.', 4, '.', 5, ' ', 2, ':', 1, 0

; clk_new: the title clock printed at the next look (cls)
clk_new:
        xor     a
        ld      (CLKS),a
        ld      hl,1
        ld      (CLKN),hl
        ret

; clk_tick: from the key waits; now and then the clock, printed if it changed
clk_tick:
        ld      hl,(CLKN)
        dec     hl
        ld      (CLKN),hl
        ld      a,h
        or      l
        ret     nz
        ld      hl,CLKT
        ld      (CLKN),hl
        call    rtc_rd
        ret     c               ; no clock: nothing there
        ld      hl,CLKNEW
        call    clk_fmt
        ld      hl,CLKNEW
        ld      de,CLKS
        ld      b,14
.c:     ld      a,(de)
        cp      (hl)
        jr      nz,.p
        inc     hl
        inc     de
        djnz    .c
        ret
.p:     ld      hl,CLKNEW
        ld      de,CLKS
        ld      bc,15
        ldir
        ld      hl,(CUR_RC)
        push    hl
        ld      a,(INVF)
        push    af
        xor     a
        ld      (INVF),a
        ld      hl,CLKCOL
        ld      (CUR_RC),hl
        ld      hl,CLKS
        call    print
        pop     af
        ld      (INVF),a
        pop     hl
        ld      (CUR_RC),hl
        ret

; scan_clk: scan, the clock looked at meanwhile (flags and A of scan)
scan_clk:
        call    clk_tick
        jp      scan

; ---------------------------------------------------------------- the page

CROW    equ     3               ; first field row
CVCOL   equ     12              ; value column
NCF     equ     5

clk_page:
        call    rtc_rd          ; edited in CEDIT: the title clock goes on using RTCB
        ld      hl,RTCB
        jr      nc,.ok
        ld      hl,clk_def      ; no clock yet: 01.01.26 00:00
.ok:    ld      de,CEDIT
        ld      bc,6
        ldir
        xor     a
        ld      (CFLD),a
        call    cls
        ld      hl,0
        ld      (CUR_RC),hl
        ld      hl,msg_ctitle
        call    print
        ld      hl,22 << 8 | 0
        ld      (CUR_RC),hl
        ld      hl,msg_ckeys
        call    print
        ld      hl,(CROW + NCF + 1) << 8 | 1
        ld      (CUR_RC),hl
        ld      hl,msg_cnote
        call    print
.all:   xor     a
.row:   push    af
        call    c_row
        pop     af
        inc     a
        cp      NCF
        jr      c,.row
.paint: ld      a,(CFLD)
        ld      bc,NCF << 8 | CROW
        call    bar
.key:   call    getkey_rep
        cp      27
        ret     z
        cp      ' '
        ret     z
        cp      13
        jr      z,.set
        cp      '0'
        jr      z,.set
        cp      '7'
        jr      z,.up
        cp      '6'
        jr      z,.dn
        cp      '5'
        jr      z,.minus
        cp      '8'
        jr      z,.plus
        and     #DF
        cp      'B'
        ret     z
        cp      'Q'
        jr      z,.up
        cp      'A'
        jr      z,.dn
        cp      'O'
        jr      z,.minus
        cp      'P'
        jr      z,.plus
        jr      .key
.up:    ld      a,(CFLD)
        or      a
        jr      z,.key
        dec     a
.cur:   ld      (CFLD),a
        jr      .paint
.dn:    ld      a,(CFLD)
        cp      NCF - 1
        jr      nc,.key
        inc     a
        jr      .cur

.plus:  ld      a,(CFLD)
        call    c_fld           ; HL = the value, D = min, E = max
        ld      a,(hl)
        cp      e
        ld      a,d             ; past the max: the min
        jr      nc,.put
        ld      a,(hl)
        add     a,1
        daa
        jr      .put
.minus: ld      a,(CFLD)
        call    c_fld
        ld      a,(hl)
        cp      d
        ld      a,e             ; below the min: the max
        jr      z,.put
        jr      c,.put
        ld      a,(hl)
        sub     1
        daa
.put:   ld      (hl),a
        ld      a,(CFLD)
        call    c_row
        jr      .key

.set:   call    rtc_on
        ld      e,0             ; seconds 0
        xor     a
        call    rtc_put
        ld      hl,c_wtab
.w:     ld      a,(hl)
        inc     a
        jr      z,.dow
        dec     a
        push    hl
        push    af
        inc     hl
        ld      e,(hl)
        ld      d,0
        ld      hl,CEDIT
        add     hl,de
        ld      a,(hl)
        call    rtc_bin
        ld      e,a
        pop     af
        call    rtc_put
        pop     hl
        inc     hl
        inc     hl
        jr      .w
.dow:   call    c_dow
        call    rtc_bin
        ld      e,a
        ld      a,6
        call    rtc_put
        call    rtc_off
        call    clk_new
        ld      hl,20 << 8 | 1
        ld      (CUR_RC),hl
        ld      hl,msg_cset
        call    print
        jp      .key

clk_def:    db  #00, #00, #00, #01, #01, #26

; CMOS register, CEDIT index
c_wtab:     db  2, 1, 4, 2, 7, 3, 8, 4, 9, 5, #FF

; c_dow: A = the day of the week of CEDIT, 1 = Sunday .. 7 (BCD = binary):
; (k + k / 4 + t(month) + day) mod 7, k = year + 28 (one less in January
; and February); right for 2000..2099
c_dow:  ld      a,(CEDIT + 5)
        call    bcd2b
        add     a,28
        ld      e,a
        ld      a,(CEDIT + 4)
        call    bcd2b
        ld      d,a             ; month 1..12
        cp      3
        jr      nc,.k
        dec     e
.k:     ld      a,e
        srl     a
        srl     a
        add     a,e
        ld      e,a
        ld      hl,c_t - 1
        ld      a,l
        add     a,d
        ld      l,a
        jr      nc,.t
        inc     h
.t:     ld      a,(hl)
        add     a,e
        ld      e,a
        ld      a,(CEDIT + 3)
        call    bcd2b
        add     a,e
.m:     sub     7
        jr      nc,.m
        add     a,8
        ret

c_t:    db      0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4

; c_fld: field A: HL = its BCD value in CEDIT, D = min, E = max, IX = its entry
c_fld:  ld      l,a
        add     a,a
        add     a,a
        add     a,l             ; * 5
        ld      e,a
        ld      d,0
        ld      ix,c_tab
        add     ix,de
        ld      e,(ix + 0)      ; CEDIT index
        ld      hl,CEDIT
        add     hl,de
        ld      d,(ix + 1)
        ld      e,(ix + 2)
        ret

; c_row: field A: its label and value
c_row:  push    af
        add     a,CROW
        ld      h,a
        ld      l,1
        ld      (CUR_RC),hl
        pop     af
        push    af
        call    c_fld
        push    hl
        ld      l,(ix + 3)
        ld      h,(ix + 4)
        call    print           ; the label
        ld      hl,(CUR_RC)
        ld      l,CVCOL
        ld      (CUR_RC),hl
        pop     hl
        ld      c,(hl)
        pop     af
        cp      2               ; the year: "20" first
        jr      nz,.v
        push    bc
        ld      a,'2'
        call    putch
        ld      a,'0'
        call    putch
        pop     bc
.v:     ld      a,c
        ld      hl,CLKNEW
        push    hl
        call    clk_2
        ld      (hl),0
        pop     hl
        jp      print

; fields: db CEDIT index, min, max (BCD), dw label
c_tab:  db      3, #01, #31 : dw cl_day
        db      4, #01, #12 : dw cl_mon
        db      5, #00, #99 : dw cl_year
        db      2, #00, #23 : dw cl_hour
        db      1, #00, #59 : dw cl_min

cl_day:     db  "Day", 0
cl_mon:     db  "Month", 0
cl_year:    db  "Year", 0
cl_hour:    db  "Hours", 0
cl_min:     db  "Minutes", 0
msg_ctitle: db  "Clock", 0
msg_ckeys:  db  "Q/A 7/6 field  O/P 5/8 - +", 13
            db  "ENTER/0 set the clock  ", 1, "Back", 0
msg_cnote:  db  "The seconds start from 0 when set.", 0
msg_cset:   db  "The clock is set.", 0
