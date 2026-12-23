; PITERM: esxDOS dot command, terminal to the Raspberry Pi console (NextPi
; supervisor shell) over the next-KS1-core Pi UART (Next ports #133B/#143B).
;
;   sjasmplus tools/pi/piterm.asm      -> build/PITERM, copy to /BIN on the card
;   .piterm                            from BASIC
;
; Keys: letters, digits, ENTER, SPACE; CAPS SHIFT + letter = capital;
; SYMBOL SHIFT + key = the symbol printed on it ([ ] on Y U, ^ on H, ` on X);
; CAPS SHIFT + 0 = backspace; CAPS + SYMBOL + letter = Ctrl+letter (Ctrl+C);
; BREAK (CAPS SHIFT + SPACE) = back to BASIC.
; Output: 32 columns through the 48K ROM printer, ANSI escape codes dropped.

        device  zxspectrum48
        org     #2000

SCR_CT  equ     23692
BANKM   equ     23388
UART_ST equ     #133B           ; read: status (bit 0 Rx ready, bit 1 Tx full), write: Tx
UART_RX equ     #143B           ; read: Rx byte
REPDLY  equ     3000            ; key repeat delay and period, in main loop passes
REPPER  equ     300

start:
        di
        ld      iy,#5C3A
        ld      a,(BANKM)
        ld      (savebank),a
        or      #10             ; 48K ROM for the ROM calls
        ld      bc,#7FFD
        out     (c),a
        rst     #18
        dw      #0DAF           ; CLS
        ld      a,2
        rst     #18
        dw      #1601           ; CHAN-OPEN 2
        ld      hl,banner
        call    pstr
        xor     a
        ld      (lastk),a
main:
        ld      bc,UART_ST
        in      a,(c)
        rrca
        jr      nc,keys
        ld      bc,UART_RX
        in      a,(c)
        call    outc
        jr      main            ; Rx first, so the 2K buffer does not overflow
keys:
        call    kscan
        or      a
        jr      z,main
        cp      #FF
        jr      z,exit
        ld      e,a
        ld      bc,UART_ST
txw:    in      a,(c)
        and     2
        jr      nz,txw
        out     (c),e
        jr      main

exit:
        ld      a,(savebank)
        ld      bc,#7FFD
        out     (c),a
        ei
        xor     a               ; carry clear: no error
        ret

; ---- output: A = received byte
outc:
        ld      e,a
        ld      a,(escst)
        or      a
        jr      nz,inesc
        ld      a,e
        cp      27
        jr      z,setesc
        cp      10
        jr      z,newline
        cp      8
        jr      z,prt
        cp      9
        jr      nz,.noTab
        ld      a,' '
        jr      prt
.noTab:
        cp      32
        ret     c               ; CR and other controls dropped
        cp      127
        ret     nc
prt:
        ld      e,a
        ld      a,255
        ld      (SCR_CT),a      ; no "scroll?"
        ld      a,e
        rst     #18
        dw      #0010
        ret
newline:
        ld      a,13
        jr      prt
setesc:
        ld      a,1
        ld      (escst),a
        ret
inesc:
        cp      1
        jr      nz,.csi
        ld      a,e
        cp      '['
        jr      nz,.end         ; ESC + one byte
        ld      a,2
        ld      (escst),a
        ret
.csi:
        ld      a,e
        cp      #40
        ret     c               ; parameters
.end:
        xor     a
        ld      (escst),a
        ret

pstr:
        ld      a,(hl)
        or      a
        ret     z
        push    hl
        call    outc
        pop     hl
        inc     hl
        jr      pstr

; ---- keyboard: A = byte to send, #FF = BREAK, 0 = nothing
kscan:
        call    scan
        ld      hl,lastk
        cp      (hl)
        jr      z,.same
        ld      (hl),a
        ld      hl,0
        ld      (rcnt),hl
        ret                     ; new key, or 0 on release
.same:
        or      a
        ret     z
        ld      c,a
        ld      hl,(rcnt)
        inc     hl
        ld      (rcnt),hl
        ld      de,REPDLY
        or      a
        sbc     hl,de
        jr      c,.norep
        ld      hl,REPDLY-REPPER
        ld      (rcnt),hl
        ld      a,c
        ret
.norep:
        xor     a
        ret

; key index = row * 5 + bit, rows #FE, #FD, #FB, #F7, #EF, #DF, #BF, #7F
; CAPS SHIFT = 0, SYMBOL SHIFT = 36, SPACE = 35, "0" = 20
scan:
        xor     a
        ld      (cs),a
        ld      (ss),a
        ld      d,#FF           ; key
        ld      e,0             ; index
        ld      c,#FE
        ld      h,#FE
.row:
        ld      b,h
        in      a,(c)
        cpl
        ld      l,5
.bit:
        rrca
        jr      nc,.next
        push    af
        ld      a,e
        or      a
        jr      z,.cs
        cp      36
        jr      z,.ss
        ld      d,e
        jr      .done
.cs:    ld      a,1
        ld      (cs),a
        jr      .done
.ss:    ld      a,1
        ld      (ss),a
.done:  pop     af
.next:
        inc     e
        dec     l
        jr      nz,.bit
        rlc     h
        jr      c,.row

        ld      a,d
        cp      #FF
        jr      nz,.key
        xor     a
        ret
.key:
        ld      e,d
        ld      d,0
        ld      a,(cs)
        ld      b,a
        ld      a,(ss)
        and     b
        jr      nz,.ctrl
        ld      a,(ss)
        or      a
        jr      nz,.sym
        ld      a,(cs)
        or      a
        jr      nz,.caps
        ld      hl,tbase
        add     hl,de
        ld      a,(hl)
        ret
.sym:
        ld      hl,tsym
        add     hl,de
        ld      a,(hl)
        ret
.caps:
        ld      a,e
        cp      35
        jr      nz,.c1
        ld      a,#FF           ; BREAK
        ret
.c1:    cp      20
        jr      nz,.c2
        ld      a,127           ; backspace (DEL)
        ret
.c2:    ld      hl,tbase
        add     hl,de
        ld      a,(hl)
        cp      'a'
        ret     c
        cp      'z'+1
        ret     nc
        sub     32
        ret
.ctrl:
        ld      hl,tbase
        add     hl,de
        ld      a,(hl)
        cp      'a'
        jr      c,.none
        cp      'z'+1
        jr      nc,.none
        sub     96
        ret
.none:  xor     a
        ret

tbase:  db      0,'z','x','c','v'
        db      'a','s','d','f','g'
        db      'q','w','e','r','t'
        db      '1','2','3','4','5'
        db      '0','9','8','7','6'
        db      'p','o','i','u','y'
        db      13,'l','k','j','h'
        db      ' ',0,'m','n','b'
tsym:   db      0,':','`','?','/'
        db      '~','|',92,'{','}'
        db      0,0,0,'<','>'
        db      '!','@','#','$','%'
        db      '_',')','(',"'",'&'
        db      '"',';',0,']','['
        db      0,'=','+','-','^'
        db      0,0,'.',',','*'

banner: db      "Pi terminal, UART 115200",10
        db      "BREAK: exit, CS+SS+key: Ctrl",10,0

savebank: db    0
escst:  db      0
lastk:  db      0
cs:     db      0
ss:     db      0
rcnt:   dw      0

        savebin "build/PITERM",start,$-start
