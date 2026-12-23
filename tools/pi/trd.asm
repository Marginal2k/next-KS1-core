; TRD: esxDOS dot command, starts the TR-DOS disk server on the Raspberry Pi
; (next-KS1-core Pi UART, Next ports #133B/#143B) and shows its answer.
;
;   sjasmplus tools/pi/trd.asm         -> build/TRD, copy to /BIN on the card
;   .trd /GAMES/MK.FDI                 = python /NextPi/trdosd.py /GAMES/MK.FDI
;   .trd /A.TRD /B.FDI   .trd --stop   .trd --ls /GAMES   (all trdosd.py options)
;
; Sends the command line to the Pi console with --trd: trdosd.py answers one line
; per drive (opened or the error) between STX and ETX; only that is shown and
; .trd returns at ETX. Then F7 = reset into TR-DOS mode.

        device  zxspectrum48
        org     #2000

BANKM   equ     23388
SCR_CT  equ     23692
UART_ST equ     #133B
UART_RX equ     #143B
DELAY   equ     15000           ; ~200 ms at 3.5 MHz: the wake-up prompt is drained
QUIET   equ     40              ; x 65536 polls (~40 s at 3.5 MHz, a TD0 opens slowly): no answer at all

start:
        di
        ld      (args),hl
        ld      iy,#5C3A
        ld      a,(BANKM)
        ld      (savebank),a
        or      #10
        ld      bc,#7FFD
        out     (c),a
        ld      a,2
        rst     #18
        dw      #1601

        ; arguments up to the end of the statement
        ld      hl,(args)
        ld      a,h
        or      l
        jp      z,usage
.skip:  ld      a,(hl)
        cp      ' '
        jr      nz,.name
        inc     hl
        jr      .skip
.name:  ld      de,line
        ld      b,120
.cp:    ld      a,(hl)
        or      a
        jr      z,.end
        cp      13
        jr      z,.end
        cp      ':'
        jr      z,.end
        ld      (de),a
        inc     hl
        inc     de
        djnz    .cp
.end:   xor     a
        ld      (de),a
        ld      a,(line)
        or      a
        jp      z,usage

        ld      hl,cmd_cr       ; wake the console
        call    sendstr
        call    pause
        ld      hl,cmd_py
        call    sendstr
        ld      hl,line
        call    sendstr
        ld      hl,cmd_cr
        call    sendstr

        ; the answer of trdosd.py --trd is between STX (2) and ETX (3); the echo of
        ; the command and the shell prompt are outside and not shown
        xor     a
        ld      (esc),a
        ld      (inside),a
        ld      (shown),a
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
        ld      a,(shown)       ; nothing from trdosd: old version or no answer
        or      a
        jr      nz,exit
        ld      hl,msg_none
        call    print
        jr      exit
.got:   ld      bc,UART_RX
        in      a,(c)
        cp      2
        jr      nz,.n2
        ld      (inside),a
        ld      (shown),a
        jr      .rx0
.n2:    cp      3
        jr      z,exit
        ld      d,a
        ld      a,(inside)
        or      a
        jr      z,.rx0
        ld      a,d
        call    show
        jr      .rx0

usage:  ld      hl,msg_usage
        call    print
exit:
        ld      a,(savebank)
        ld      bc,#7FFD
        out     (c),a
        ei
        xor     a
        ret

; one received character: LF = new line, ANSI escapes and other controls skipped
show:   ld      e,a
        ld      a,(esc)
        or      a
        jr      z,.norm
        ld      a,e             ; inside ESC [ ... : ends with a letter
        cp      '['
        ret     z
        cp      '@'
        ret     c
        xor     a
        ld      (esc),a
        ret
.norm:  ld      a,e
        cp      27
        jr      nz,.n1
        ld      (esc),a
        ret
.n1:    cp      10
        jr      nz,.n2
        ld      a,13
        jr      putch
.n2:    cp      ' '
        ret     c
        cp      127
        ret     nc
        jr      putch

; ---- UART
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
        push    bc
        ld      bc,UART_RX      ; drain the echo
        in      a,(c)
        pop     bc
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

; ---- screen (48K ROM)
print:  ld      a,(hl)
        or      a
        ret     z
        push    hl
        call    putch
        pop     hl
        inc     hl
        jr      print

putch:  push    hl
        push    de
        ld      e,a
        ld      a,255
        ld      (SCR_CT),a
        ld      a,e
        rst     #18
        dw      #0010
        pop     de
        pop     hl
        ret

cmd_cr:   db    13,0
cmd_py:   db    "python /NextPi/trdosd.py --trd ",0

msg_usage: db   "TRD image [image...]: start the",13
           db   "TR-DOS disk server on the Pi,",13
           db   "then F7 = TR-DOS mode.",13
           db   ".trd --stop  .trd --ls /GAMES",13,0
msg_none:  db   "No answer from trdosd on the Pi",13
           db   "(.picopy trdosd.py, .piterm?)",13,0

args:     dw    0
savebank: db    0
esc:      db    0
inside:   db    0
shown:    db    0
line:     ds    122

        savebin "build/TRD",start,$-start
