; WiFi page of the manager (included by mgr.asm): the ESP8266 of the Next on
; the ZX-Uno UART of the core (#FC3B index, #FD3B data: #C6 data, #C7 status
; bit 7 = a byte received, bit 6 = the transmitter full; machine_pentagon.vhd).
; AT commands of the ESP AT firmware 1.x (as NetManZX by Ignacio Monge uses
; them): the state (AT+CWJAP? / AT+CIFSR), the networks (AT+CWLAP), joining
; one (AT+CWJAP_DEF: the ESP keeps it and joins it again by itself),
; leaving it (AT+CWQAP), diagnostics with an AT console.
; The state is shown in the title of every page (w_icon, cell 13): nothing =
; no ESP, a cross = not connected, 1..3 bars = connected (the signal).
; The menu asks the ESP (w_probe) only when no byte for the program waits in
; the UART, with the one command AT+CWJAP?.

WSTAT   equ     #9B70           ; 0 no ESP, 1 not connected, 2..4 = 1..3 bars
WRSSI   equ     #9B71           ; the signal of the network joined (dBm)
ETMO    equ     #9B72           ; esp_line: time out, ~1/8 s each
ELCB    equ     #9B73           ; esp_res: the routine for the other lines (2)
WCUR    equ     #9B75           ; page cursor
WNETS   equ     #9B76           ; networks found
WROW    equ     #9B77           ; diagnostics: the next row
EBUF    equ     #9B78           ; edit: the buffer (2)
EMAX    equ     #9B7A           ; edit: its length at most
EPOS    equ     #9B7B           ; edit: column, row (2)
WRES    equ     #9B7D           ; the last result (esp_res)
WSSID   equ     #9B80           ; the network joined (32 + 0)
WIP     equ     #9BA2           ; its IP address (15 + 0)
ELINE   equ     SECBUF          ; a line from the ESP
ELMAX   equ     120
NETS    equ     SECBUF + 128    ; the networks: ecn, rssi, name (32 + 0); NMAXN
NETSZ   equ     36
NMAXN   equ     10
WBUF    equ     NEWP            ; input: password, AT command (64 + 0)
JSSID   equ     NEWP + 80       ; input: the network to join (32 + 0)
WIR     equ     9               ; main page: rows of the items
NWI     equ     5
NROW    equ     3               ; networks page: first row of the list
NCOL    equ     28              ; networks page: the signal column

; ---------------------------------------------------------------- the ESP

    IFDEF EMU
esp_rxb:
        or      a               ; no ESP
        ret
esp_txb:
        ret
esp_wait:
        or      a
        ret
    ELSE
; esp_rxb: CF = 1 and A = a byte from the ESP, CF = 0 none (BC)
esp_rxb:
        ld      bc,#FC3B
        ld      a,#C7
        out     (c),a
        ld      b,#FD
        in      a,(c)
        rlca
        ret     nc
        ld      b,#FC
        ld      a,#C6
        out     (c),a
        ld      b,#FD
        in      a,(c)
        scf
        ret

; esp_wait: CF = 1 when a byte waits (not taken)
esp_wait:
        ld      bc,#FC3B
        ld      a,#C7
        out     (c),a
        ld      b,#FD
        in      a,(c)
        rlca
        ret

; esp_txb: A to the ESP (BC)
esp_txb:
        push    af
        ld      bc,#FC3B
        ld      a,#C7
        out     (c),a
        ld      b,#FD
.w:     in      a,(c)
        and     #40
        jr      nz,.w
        ld      b,#FC
        ld      a,#C6
        out     (c),a
        ld      b,#FD
        pop     af
        out     (c),a
        ret
    ENDIF

esp_drain:
        call    esp_rxb
        jr      c,esp_drain
        ret

esp_str:                        ; HL: a string to the ESP
        ld      a,(hl)
        or      a
        ret     z
        call    esp_txb
        inc     hl
        jr      esp_str

; esp_qstr: HL inside "...": " , \ with a \ before them (AT firmware)
esp_qstr:
        ld      a,(hl)
        or      a
        ret     z
        cp      '"'
        jr      z,.e
        cp      ','
        jr      z,.e
        cp      92
        jr      nz,.c
.e:     ld      a,92
        call    esp_txb
        ld      a,(hl)
.c:     call    esp_txb
        inc     hl
        jr      esp_qstr

esp_crlf:
        ld      a,13
        call    esp_txb
        ld      a,10
        jp      esp_txb

; esp_line: ELINE := the next line that is not empty, CF = 1; CF = 0 time
; out (ETMO x ~1/8 s at 7 MHz with no byte)
esp_line:
        ld      hl,ELINE
        ld      e,0
.rst:   ld      a,(ETMO)
        ld      d,a
        ld      ix,8192
.p:     call    esp_rxb
        jr      c,.got
        dec     ix
        ld      a,ixh
        or      ixl
        jr      nz,.p
        ld      ix,8192
        dec     d
        jr      nz,.p
        ld      (hl),0
        or      a
        ret
.got:   cp      13
        jr      z,.p
        cp      10
        jr      z,.eol
        ld      c,a
        ld      a,e
        cp      ELMAX
        jr      nc,.rst         ; too long: the rest is lost
        ld      (hl),c
        inc     hl
        inc     e
        jr      .rst
.eol:   ld      a,e
        or      a
        jr      z,.rst
        ld      (hl),0
        scf
        ret

; esp_res: lines up to OK / ERROR / FAIL; the others to (ELCB) with HL =
; ELINE. A = WRES = 0 OK, 1 ERROR, 2 time out, 3 FAIL; Z = OK
esp_res:
.l:     call    esp_line
        ld      a,2
        jr      nc,.r
        ld      hl,ELINE
        ld      de,s_ok
        call    streq
        ld      a,0
        jr      z,.r
        ld      de,s_error
        call    streq
        ld      a,1
        jr      z,.r
        ld      de,s_fail
        call    streq
        ld      a,3
        jr      z,.r
        ld      hl,(ELCB)
        call    .jp
        jr      .l
.jp:    push    hl
        ld      hl,ELINE
        ret
.r:     ld      (WRES),a
        or      a
        ret

; esp_do: the command HL, its lines to DE, time out A (1/8 s); Z = OK
esp_do: ld      (ETMO),a
        ld      (ELCB),de
        call    esp_drain
        call    esp_str
        call    esp_crlf
        jr      esp_res

cb_none:
        ret

; ---------------------------------------------------------------- strings

; streq: Z = the strings HL and DE are the same (HL kept)
streq:  push    hl
.l:     ld      a,(de)
        cp      (hl)
        jr      nz,.n
        inc     hl
        inc     de
        or      a
        jr      nz,.l
.n:     pop     hl
        ret

; starts: Z = HL begins with DE, HL then after it; NZ: HL kept
starts: push    hl
.l:     ld      a,(de)
        or      a
        jr      z,.y
        cp      (hl)
        jr      nz,.n
        inc     hl
        inc     de
        jr      .l
.y:     inc     sp
        inc     sp
        ret
.n:     pop     hl
        ret

; qcopy: the text up to '",' (or the end) from HL to DE, B characters at
; most, 0 after it; HL then at the ',' after the quote
qcopy:  ld      a,(hl)
        or      a
        jr      z,.e
        inc     hl
        cp      '"'
        jr      nz,.c
        ld      c,a
        ld      a,(hl)
        cp      ','
        jr      z,.e
        or      a
        jr      z,.e
        ld      a,c
.c:     inc     b
        dec     b
        jr      z,qcopy         ; full: the rest skipped
        ld      (de),a
        inc     de
        dec     b
        jr      qcopy
.e:     xor     a
        ld      (de),a
        ret

; skipc: HL past B commas (or at the end)
skipc:  ld      a,(hl)
        or      a
        ret     z
        inc     hl
        cp      ','
        jr      nz,skipc
        djnz    skipc
        ret

; num: A = the decimal number at HL (a '-' before it: negative); HL after it
num:    ld      a,(hl)
        cp      '-'
        push    af
        jr      nz,.d0
        inc     hl
.d0:    ld      c,0
.d:     ld      a,(hl)
        sub     '0'
        jr      c,.e
        cp      10
        jr      nc,.e
        ld      b,a
        ld      a,c
        add     a,a
        ld      c,a
        add     a,a
        add     a,a
        add     a,c
        add     a,b
        ld      c,a
        inc     hl
        jr      .d
.e:     pop     af
        ld      a,c
        ret     nz
        neg
        ret

strlen: push    hl              ; A = the length of HL
        ld      c,0
.l:     ld      a,(hl)
        or      a
        jr      z,.e
        inc     hl
        inc     c
        jr      .l
.e:     ld      a,c
        pop     hl
        ret

prn:    ld      a,(hl)          ; HL, B characters at most
        or      a
        ret     z
        call    putch
        inc     hl
        djnz    prn
        ret

pdec:   ld      b,0             ; A in decimal
        ld      c,100
        call    .d
        ld      c,10
        call    .d
        add     a,'0'
        jp      putch
.d:     ld      e,'0' - 1
.l:     inc     e
        sub     c
        jr      nc,.l
        add     a,c
        push    af
        ld      a,e
        cp      '0'
        jr      nz,.p
        inc     b
        dec     b
        jr      z,.s
.p:     ld      b,1
        call    putch
.s:     pop     af
        ret

at_rc:  ld      (CUR_RC),hl     ; HL = row, column; then print DE
        ex      de,hl
        jp      print

; ---------------------------------------------------------------- the state

; w_probe: the menu's look at the ESP (WSTAT, WSSID), not while the program
; has a byte waiting
w_probe:
        call    esp_wait
        ret     c
        ld      hl,c_cwjapq
        ld      de,cb_cwjap
        ld      a,3
        jr      w_st2

; w_stat: the whole state (echo off, network, IP)
w_stat: ld      hl,c_ate0
        ld      de,cb_none
        ld      a,4
        call    w_st2
        ld      a,(WRES)
        cp      2
        ret     z
        ld      hl,c_cwjapq
        ld      de,cb_cwjap
        ld      a,16
        call    w_st2
        ld      a,(WSTAT)
        cp      2
        ret     c
        ld      hl,c_cifsr
        ld      de,cb_cifsr
        ld      a,16
        jp      esp_do

w_st2:  push    af              ; esp_do; no answer: no ESP
        xor     a
        ld      (WSSID),a
        ld      (WIP),a
        pop     af
        call    esp_do
        ld      a,(WRES)
        cp      2
        ld      a,0
        jr      z,.s
        ld      a,(WSSID)
        or      a
        ld      a,1
        jr      z,.s
        ld      a,(WRSSI)       ; bars: -60 dBm and more 3, -75 2, else 1
        ld      c,4
        cp      -60
        jr      nc,.b
        dec     c
        cp      -75
        jr      nc,.b
        dec     c
.b:     ld      a,c
.s:     ld      (WSTAT),a
        ret

cb_cwjap:                       ; +CWJAP:"name","bssid",channel,rssi
        ld      de,s_cwjap
        call    starts
        ret     nz
        ld      de,WSSID
        ld      b,32
        call    qcopy
        ld      b,3
        call    skipc
        call    num
        ld      (WRSSI),a
        ret

cb_cifsr:                       ; +CIFSR:STAIP,"192.168.1.45"
        ld      de,s_staip
        call    starts
        ret     nz
        ld      de,WIP
        ld      b,15
        jp      qcopy

; w_icon: the state in cell 13 of the title
w_icon: ld      a,(WSTAT)
        cp      5
        jr      c,.ok
        xor     a
        ld      (WSTAT),a
.ok:    ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      de,w_ics
        add     hl,de
        ld      de,#4000 + 13
        ld      b,8
.l:     ld      a,(hl)
        ld      (de),a
        inc     hl
        inc     d
        djnz    .l
        ret
w_ics:  db      0, 0, 0, 0, 0, 0, 0, 0                  ; no ESP
        db      0, #44, #28, #10, #28, #44, 0, 0        ; not connected
        db      0, 0, 0, 0, #C0, #C0, #DB, 0            ; 1 bar
        db      0, 0, #18, #18, #D8, #D8, #DB, 0        ; 2
        db      #03, #03, #1B, #1B, #DB, #DB, #DB, 0    ; 3

; w_mval: the menu's WiFi value at CUR_RC
w_mval: ld      a,(WSTAT)
        ld      hl,msg_noesp
        or      a
        jp      z,print
        ld      hl,msg_off
        dec     a
        jp      z,print
        ld      hl,WSSID
        ld      b,COLS - VCOL
        jp      prn

; ---------------------------------------------------------------- the page

wifi:   xor     a
        ld      (WCUR),a
.page:  call    cls
        ld      de,msg_wtitle
        ld      hl,0
        call    at_rc
        ld      de,msg_wkeys
        ld      hl,23 << 8
        call    at_rc
        ld      de,msg_wask
        ld      hl,22 << 8
        call    at_rc
        call    w_stat
        call    w_icon
        ld      h,22
        call    clr_row
        ld      de,msg_wpage
        ld      hl,2 << 8 | 1
        call    at_rc
        ld      a,2
        call    w_head
        ld      a,WIR - 1
        call    w_head
        ld      hl,3 << 8 | VCOL        ; the values
        ld      (CUR_RC),hl
        call    w_mst
        ld      a,(WSTAT)
        cp      2
        jr      c,.paint
        ld      hl,4 << 8 | VCOL
        ld      (CUR_RC),hl
        ld      hl,WSSID
        ld      b,COLS - VCOL
        call    prn
        ld      hl,5 << 8 | VCOL
        ld      (CUR_RC),hl
        ld      a,'-'
        call    putch
        ld      a,(WRSSI)
        neg
        call    pdec
        ld      hl,msg_dbm
        call    print
        ld      hl,6 << 8 | VCOL
        ld      (CUR_RC),hl
        ld      hl,WIP
        call    print
.paint: ld      a,(WCUR)
        ld      b,WIR
        ld      c,NWI
        call    w_bar
.key:   call    getkey
        cp      27
        ret     z
        cp      ' '
        ret     z
        cp      13
        jr      z,.sel
        cp      '0'
        jr      z,.sel
        cp      '7'
        jr      z,.up
        cp      '6'
        jr      z,.dn
        and     #DF
        cp      'Q'
        jr      z,.up
        cp      'A'
        jr      z,.dn
        ld      hl,w_hot
        ld      bc,NWI
        cpir
        jr      nz,.key
        ld      a,NWI - 1
        sub     c
        ld      (WCUR),a
        jr      .do
.up:    ld      a,(WCUR)
        or      a
        jr      z,.key
        dec     a
.cur:   ld      (WCUR),a
        jr      .paint
.dn:    ld      a,(WCUR)
        cp      NWI - 1
        jr      nc,.key
        inc     a
        jr      .cur
.sel:   ld      a,(WCUR)
.do:    or      a
        jr      z,.scan
        dec     a
        jr      z,.name
        dec     a
        jr      z,.quit
        dec     a
        ret     nz              ; Back
        call    w_diag
        jp      .page
.scan:  call    w_nets
        jp      .page
.name:  xor     a
        ld      (JSSID),a
        call    w_cred
        jp      .page
.quit:  ld      hl,c_quit
        ld      de,cb_none
        ld      a,16
        call    esp_do
        jp      .page

w_hot:  db      "NHDGB"         ; the items' letters (as and #DF)

w_mst:  ld      a,(WSTAT)       ; the state in words
        ld      hl,msg_noesp
        or      a
        jp      z,print
        ld      hl,msg_off
        dec     a
        jp      z,print
        ld      hl,msg_on
        jp      print

w_head: call    row_attr        ; row A in the heading colour
        ld      a,(C_DIR)
        ld      bc,32
        jp      fill

; w_bar: rows B .. B+C-1 in the text colour, row B+A in the cursor's
w_bar:  push    af
        push    bc
        ld      a,b
        call    row_attr
        pop     bc
        push    bc
        ld      a,c
        add     a,a
        add     a,a
        add     a,a
        add     a,a
        ld      c,a
        ld      b,0
        sla     c
        rl      b
        ld      a,(C_NORM)
        call    fill
        pop     bc
        pop     af
        add     a,b
        call    row_attr
        ld      a,(C_SEL)
        ld      bc,32
        jp      fill

; ---------------------------------------------------------------- networks

w_nets: xor     a
        ld      (WCUR),a
.scan:  call    cls
        ld      de,msg_ntitle
        ld      hl,0
        call    at_rc
        ld      de,msg_nkeys
        ld      hl,23 << 8
        call    at_rc
        ld      de,msg_nscan
        ld      hl,22 << 8
        call    at_rc
        xor     a
        ld      (WNETS),a
        ld      hl,c_mode
        ld      de,cb_none
        ld      a,16
        call    esp_do
        ld      hl,c_lapopt
        ld      de,cb_none
        ld      a,16
        call    esp_do
        ld      hl,c_lap
        ld      de,cb_lap
        ld      a,120
        call    esp_do
        ld      h,22
        call    clr_row
        ld      a,(WNETS)
        or      a
        ld      hl,msg_nnone
        jr      z,.n0
        call    pdec
        ld      hl,msg_nfound
.n0:    call    print
        ld      a,NROW - 1
        call    w_head
        ld      de,msg_nhead
        ld      hl,(NROW - 1) << 8 | 1
        call    at_rc
        ld      c,0             ; the list
.l:     ld      a,(WNETS)
        cp      c
        jr      z,.paint
        push    bc
        ld      a,c
        add     a,NROW
        ld      h,a
        ld      l,1
        ld      (CUR_RC),hl
        ld      a,c
        call    netp
        push    hl
        inc     hl
        inc     hl
        ld      b,NCOL - 2
        call    prn
        pop     hl
        push    hl
        ld      a,(CUR_RC + 1)
        ld      h,a
        ld      l,NCOL
        ld      (CUR_RC),hl
        pop     hl
        push    hl
        inc     hl
        ld      a,(hl)          ; rssi: 1..4 '#'
        ld      b,4
        cp      -55
        jr      nc,.b
        dec     b
        cp      -67
        jr      nc,.b
        dec     b
        cp      -78
        jr      nc,.b
        dec     b
.b:     ld      c,4
.bl:    ld      a,'#'
        dec     b
        inc     b
        jr      nz,.bc
        ld      a,'.'
        inc     b
.bc:    dec     b
        call    putch
        dec     c
        jr      nz,.bl
        ld      a,(CUR_RC + 1)
        ld      h,a
        ld      l,NCOL + 8
        ld      (CUR_RC),hl
        pop     hl
        ld      a,(hl)          ; ecn: 0 = open
        or      a
        ld      a,'-'
        jr      z,.lk
        ld      a,'*'
.lk:    call    putch
        pop     bc
        inc     c
        jr      .l
.paint: ld      a,(WNETS)
        or      a
        jr      z,.key
        ld      c,a
        ld      a,(WCUR)
        ld      b,NROW
        call    w_bar
.key:   call    getkey
        cp      27
        ret     z
        cp      ' '
        ret     z
        cp      13
        jr      z,.sel
        cp      '0'
        jr      z,.sel
        cp      '7'
        jr      z,.up
        cp      '6'
        jr      z,.dn
        and     #DF
        cp      'Q'
        jr      z,.up
        cp      'A'
        jr      z,.dn
        cp      'B'
        ret     z
        cp      'R'
        jp      z,w_nets
        jr      .key
.up:    ld      a,(WCUR)
        or      a
        jr      z,.key
        dec     a
.cur:   ld      (WCUR),a
        jr      .paint
.dn:    ld      a,(WCUR)
        inc     a
        ld      hl,WNETS
        cp      (hl)
        jr      nc,.key
        jr      .cur
.sel:   ld      a,(WNETS)
        or      a
        jr      z,.key
        ld      a,(WCUR)
        call    netp
        ld      a,(hl)          ; ecn
        inc     hl
        inc     hl
        ld      de,JSSID
        ld      bc,33
        ldir
        or      a
        jr      nz,w_cred1      ; a password
        ld      (WBUF),a        ; open: none
        jp      w_join

; netp: HL = network A
netp:   ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        ld      e,l
        ld      d,h
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,de
        ld      de,NETS
        add     hl,de
        ret

cb_lap:                         ; +CWLAP:(ecn,"name",rssi,...)
        ld      de,s_lap
        call    starts
        ret     nz
        ld      a,(WNETS)
        cp      NMAXN
        ret     nc
        push    hl
        call    netp
        ex      de,hl
        pop     hl
        call    num             ; ecn
        ld      (de),a
        inc     de
        inc     de
        inc     hl              ; ,"
        inc     hl
        push    de
        ld      b,32
        call    qcopy
        pop     de
        inc     hl
        call    num             ; rssi
        dec     de
        ld      (de),a
        ld      hl,WNETS
        inc     (hl)
        ret

; ---------------------------------------------------------------- joining

; w_cred: the name (JSSID, A = 0: typed here) and the password, then w_join
w_cred: call    w_cpage
        ld      hl,JSSID
        ld      b,32
        ld      de,3 << 8 | 1
        call    edit
        ret     nc
        ld      a,(JSSID)
        or      a
        jr      z,w_cred
        jr      w_cpw
w_cred1:
        call    w_cpage
w_cpw:  ld      de,msg_jpass
        ld      hl,5 << 8 | 1
        call    at_rc
        xor     a
        ld      (WBUF),a
        ld      hl,WBUF
        ld      b,63
        ld      de,6 << 8 | 1
        call    edit
        ret     nc
        jr      w_join

w_cpage:
        call    cls
        ld      de,msg_jtitle
        ld      hl,0
        call    at_rc
        ld      de,msg_jkeys
        ld      hl,23 << 8
        call    at_rc
        ld      de,msg_jhelp
        ld      hl,8 << 8 | 1
        call    at_rc
        ld      de,msg_jname
        ld      hl,2 << 8 | 1
        call    at_rc
        ld      hl,3 << 8 | 1
        ld      (CUR_RC),hl
        ld      hl,JSSID
        ld      b,COLS - 2
        jp      prn

; w_join: AT+CWJAP_DEF="JSSID","WBUF" (old firmware: AT+CWJAP), the answer
; in rows 17..21
w_join: ld      a,(C_NORM)
        ld      hl,#5800 + 17 * 32
        ld      bc,5 * 32
        call    fill
        ld      h,17
        ld      b,5
        call    clr_rows
        xor     a
        ld      (ESC),a
        ld      hl,msg_joining
        call    print
        call    rxnl
        ld      hl,c_mode
        ld      de,cb_none
        ld      a,16
        call    esp_do
        ld      hl,c_join
        call    .go
        ld      a,(WRES)
        cp      1               ; ERROR: no _DEF in this firmware
        jr      nz,.res
        ld      hl,c_join2
        call    .go
.res:   ld      a,(WRES)
        or      a
        ld      hl,msg_joined
        jr      z,.m
        ld      hl,msg_nojoin
.m:     call    print
        ld      h,22
        call    clr_row
        ld      hl,msg_anykey + 1
        call    print
        jp      getkey
.go:    push    hl
        ld      a,160
        ld      (ETMO),a
        ld      hl,cb_show
        ld      (ELCB),hl
        call    esp_drain
        pop     hl
        call    esp_str
        ld      hl,JSSID
        call    esp_qstr
        ld      hl,s_qcq
        call    esp_str
        ld      hl,WBUF
        call    esp_qstr
        ld      a,'"'
        call    esp_txb
        call    esp_crlf
        jp      esp_res

cb_show:                        ; a line in rows 17..21 (as the Pi's answer)
        ld      a,(hl)
        or      a
        jp      z,rxnl
        push    hl
        call    show
        pop     hl
        inc     hl
        jr      cb_show

; ---------------------------------------------------------------- diagnostics

w_diag: call    cls
        ld      de,msg_dtitle
        ld      hl,0
        call    at_rc
        ld      de,msg_dkeys
        ld      hl,23 << 8
        call    at_rc
        ld      a,2
        ld      (WROW),a
        ld      hl,c_ate0
        call    w_dcmd
        ld      hl,c_gmr
        call    w_dcmd
        ld      hl,c_cwjapq
        call    w_dcmd
        ld      hl,c_cifsr
        call    w_dcmd
.key:   call    getkey
        cp      27
        ret     z
        cp      ' '
        ret     z
        and     #DF
        cp      'B'
        ret     z
        cp      'R'
        jr      z,w_diag
        cp      'C'
        jr      nz,.key
        ld      de,msg_dckeys
        ld      hl,23 << 8
        call    at_rc
.con:   ld      h,22
        call    clr_row
        ld      a,'>'
        call    putch
        xor     a
        ld      (WBUF),a
        ld      hl,WBUF
        ld      b,60
        ld      de,22 << 8 | 2
        call    edit
        jr      nc,w_diag
        ld      hl,WBUF
        call    w_dcmd
        jr      .con

; w_dcmd: "> command", its answer lines and the result
w_dcmd: push    hl
        ld      de,ELINE
        ld      a,'>'
        ld      (de),a
        inc     de
        ld      a,' '
        ld      (de),a
        inc     de
        ld      bc,64
        ldir
        call    cb_pl
        pop     hl
        ld      de,cb_pl
        ld      a,40
        call    esp_do
        ld      a,(WRES)
        ld      hl,s_ok
        or      a
        jr      z,.p
        ld      hl,s_error
        dec     a
        jr      z,.p
        ld      hl,s_fail
        dec     a
        jr      nz,.p
        ld      hl,msg_tmo
.p:     ld      de,ELINE
        ld      bc,24
        ldir

; cb_pl: ELINE in the next row of 2..21 (past 21: those rows blank again)
cb_pl:  ld      a,(WROW)
        cp      22
        jr      c,.p
        ld      h,2
        ld      b,20
        call    clr_rows
        ld      a,2
.p:     ld      h,a
        inc     a
        ld      (WROW),a
        ld      l,1
        ld      (CUR_RC),hl
        ld      hl,ELINE
        ld      b,COLS - 1
        jp      prn

; ---------------------------------------------------------------- input

; edit: a line into HL (0 at its end, kept), B characters at most, at row D
; column E. CF = 1 ENTER, CF = 0 BREAK. Letters small, CS = capitals, SS =
; the symbols of the Spectrum keys
edit:   ld      (EBUF),hl
        ld      a,b
        ld      (EMAX),a
        ld      (EPOS),de
.draw:  ld      a,(EPOS)        ; CUR_RC := row D, column E
        ld      l,a
        ld      a,(EPOS + 1)
        ld      h,a
        ld      (CUR_RC),hl
        ld      hl,(EBUF)
        call    strlen
        ld      c,a
        ld      a,(EPOS)
        cpl
        add     a,COLS - 1      ; room: COLS - 2 - column
        ld      b,a
        ld      a,c
        sub     b
        jr      c,.s0
        ld      e,a             ; the last ones that fit
        ld      d,0
        add     hl,de
.s0:    ld      a,(hl)
        or      a
        jr      z,.cur
        call    putch
        inc     hl
        jr      .s0
.cur:   ld      a,'_'
.sp:    call    putch
        ld      a,(CUR_RC)
        or      a
        ld      a,' '
        jr      nz,.sp
.key:   call    getkey
        cp      27
        jr      nz,.n1
        or      a
        ret
.n1:    cp      13
        jr      nz,.n2
        scf
        ret
.n2:    ld      hl,(EBUF)
        cp      12              ; DEL
        jr      nz,.n3
        call    strlen
        or      a
        jr      z,.key
        ld      e,a
        ld      d,0
        add     hl,de
        dec     hl
        ld      (hl),d
        jr      .draw
.n3:    bit     7,a
        jr      z,.n4
        and     #7F             ; SS + a key
        cp      '0'
        jr      c,.key
        ld      de,ss_dig - '0'
        cp      '9' + 1
        jr      c,.t
        ld      de,ss_let - 'A'
        cp      'A'
        jr      c,.key
.t:     add     a,e
        ld      e,a
        adc     a,d
        sub     e
        ld      d,a
        ld      a,(de)
        or      a
        jr      z,.key
        jr      .ins
.n4:    cp      'A'
        jr      c,.ins
        cp      'Z' + 1
        jr      nc,.lc
        or      #20             ; no shift: small letters
        jr      .ins
.lc:    cp      'a'
        jr      c,.ins
        cp      'z' + 1
        jr      nc,.ins
        and     #DF             ; CS: capitals
.ins:   cp      ' '
        jr      c,.key
        cp      127
        jr      nc,.key
        ld      b,a
        call    strlen
        ld      e,a
        ld      a,(EMAX)
        cp      e
        jr      z,.key
        ld      d,0
        add     hl,de
        ld      (hl),b
        inc     hl
        ld      (hl),d
        jp      .draw

ss_dig: db      "_!@#$%&'()"                            ; SS + 0..9
ss_let: db      "~*?", 92, 0, "{}^", 0, "-+=.,;", '"', 0, "<|>]/", 0, "`[:"  ; SS + A..Z

; ---------------------------------------------------------------- texts

msg_wtitle: db  "WiFi", 0
msg_wkeys:  db  "Q/A 7/6 move  ENTER/0 use  ", 1, "Back", 0
msg_wask:   db  "Asking the ESP...", 0
msg_wpage:  db  "Connection", 13
            db  "  Status", 13
            db  "  Network", 13
            db  "  Signal", 13
            db  "  IP address", 13, 13
            db  " Actions", 13
            db  "  Choose a ", 1, "network", 13
            db  "  Network by name (", 1, "hidden)", 13
            db  "  ", 1, "Disconnect", 13
            db  "  Dia", 1, "gnostics", 13
            db  "  ", 1, "Back", 0
msg_noesp:  db  "no ESP", 0
msg_off:    db  "not connected", 0
msg_on:     db  "connected", 0
msg_dbm:    db  " dBm", 0
msg_ntitle: db  "WiFi: networks", 0
msg_nkeys:  db  "Q/A 7/6 move  ENTER/0 use  ", 1, "R scan  ", 1, "Back", 0
msg_nscan:  db  "Scanning...", 0
msg_nnone:  db  "No networks found.", 0
msg_nfound: db  " networks. * = with a password", 0
msg_nhead:  db  "Network                    Signal  Lock", 0
msg_jtitle: db  "WiFi: connect", 0
msg_jkeys:  db  "ENTER next  DEL erase  BREAK back", 0
msg_jname:  db  "Network", 0
msg_jpass:  db  "Password (empty: an open network)", 0
msg_jhelp:  db  "Small letters; CS = capitals, SS = the", 13
            db  " symbols as in BASIC (SS+P = ", '"', ").", 13
            db  " The ESP remembers the network: next time", 13
            db  " it joins it by itself.", 0
msg_joining: db "Connecting...", 0
msg_joined: db  "Connected.", 0
msg_nojoin: db  "Not connected (the password?).", 0
msg_dtitle: db  "WiFi: diagnostics", 0
msg_dkeys:  db  1, "C AT console  ", 1, "R again  ", 1, "Back", 0
msg_dckeys: db  "ENTER send  DEL erase  BREAK back", 0
msg_tmo:    db  "no answer", 0

c_ate0:     db  "ATE0", 0
c_cwjapq:   db  "AT+CWJAP?", 0
c_cifsr:    db  "AT+CIFSR", 0
c_mode:     db  "AT+CWMODE_CUR=1", 0
c_lapopt:   db  "AT+CWLAPOPT=1,7", 0
c_lap:      db  "AT+CWLAP", 0
c_quit:     db  "AT+CWQAP", 0
c_gmr:      db  "AT+GMR", 0
c_join:     db  "AT+CWJAP_DEF=", '"', 0
c_join2:    db  "AT+CWJAP=", '"', 0
s_qcq:      db  '"', ',', '"', 0
s_ok:       db  "OK", 0
s_error:    db  "ERROR", 0
s_fail:     db  "FAIL", 0
s_cwjap:    db  "+CWJAP:", '"', 0
s_staip:    db  "+CIFSR:STAIP,", '"', 0
s_lap:      db  "+CWLAP:(", 0
