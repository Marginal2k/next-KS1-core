; PICOPY: esxDOS dot command, copies a file from the SD card to the Raspberry Pi
; (NextPi) over the next-KS1-core Pi UART (Next ports #133B/#143B).
;
;   sjasmplus tools/pi/picopy.asm      -> build/PICOPY, copy to /BIN on the card
;   .picopy sdbench.py                 -> /NextPi/sdbench.py on the Pi
;
; The file is sent as shell commands to the Pi console (no NextPi tools needed):
;   rm -f /ram/pc.b64
;   echo <64 base64 chars>>>/ram/pc.b64       (one line per 48 bytes)
;   base64 -d /ram/pc.b64 >/NextPi/NAME && ls -l /NextPi/NAME
; The answer of the last line is left in the UART buffer: .piterm shows it.

        device  zxspectrum48
        org     #2000

BANKM   equ     23388
SCR_CT  equ     23692
UART_ST equ     #133B
UART_RX equ     #143B
F_OPEN  equ     #9A
F_CLOSE equ     #9B
F_READ  equ     #9D
DELAY   equ     5000            ; pause after each line (~70 ms at 3.5 MHz), echo drained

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

        ; file name from the arguments
        ld      hl,(args)
        ld      a,h
        or      l
        jp      z,usage
.skip:  ld      a,(hl)
        cp      ' '
        jr      nz,.name
        inc     hl
        jr      .skip
.name:  ld      de,fname
        ld      b,60
.cp:    ld      a,(hl)
        or      a
        jr      z,.end
        cp      13
        jr      z,.end
        cp      ':'
        jr      z,.end
        cp      ' '
        jr      z,.end
        ld      (de),a
        inc     hl
        inc     de
        djnz    .cp
.end:   xor     a
        ld      (de),a
        ld      a,(fname)
        or      a
        jp      z,usage

        ld      a,'*'
        ld      hl,fname
        ld      b,1             ; read
        rst     #08
        db      F_OPEN
        jp      c,noopen
        ld      (handle),a

        ld      hl,msg_send
        call    print
        ld      hl,cmd_cr       ; wake the console
        call    sendstr
        call    pause
        ld      hl,cmd_rm
        call    sendstr
        call    pause

.line:
        ld      a,(handle)
        ld      hl,inbuf
        ld      bc,48
        rst     #08
        db      F_READ
        jp      c,rderr
        ld      a,b
        or      c
        jr      z,.eof
        ld      hl,inbuf
        ld      de,outbuf
        call    enc
        xor     a
        ld      (de),a
        ld      hl,cmd_echo
        call    sendstr
        ld      hl,outbuf
        call    sendstr
        ld      hl,cmd_app
        call    sendstr
        call    pause
        ld      a,'.'
        call    putch
        jr      .line

.eof:
        ld      a,(handle)
        rst     #08
        db      F_CLOSE
        ld      hl,cmd_dec1
        call    sendstr
        ld      hl,fname
        call    sendstr
        ld      hl,cmd_dec2
        call    sendstr
        ld      hl,fname
        call    sendstr
        ld      hl,cmd_cr
        call    sendstr
        ld      hl,msg_done
        call    print
        jr      exit

noopen: ld      hl,msg_open
        call    print
        jr      exit
rderr:  ld      a,(handle)
        rst     #08
        db      F_CLOSE
        ld      hl,msg_read
        call    print
        jr      exit
usage:  ld      hl,msg_usage
        call    print
exit:
        ld      a,(savebank)
        ld      bc,#7FFD
        out     (c),a
        ei
        xor     a
        ret

; ---- base64: HL = source, C = count, DE = destination (advanced)
enc:
        ld      a,c
        or      a
        ret     z
        ld      b,3
        cp      3
        jr      nc,.n3
        ld      b,a
.n3:    sub     b
        ld      c,a
        push    bc
        ld      a,(hl)
        inc     hl
        ld      (x0),a
        xor     a
        ld      (x1),a
        ld      (x2),a
        ld      a,b
        cp      2
        jr      c,.got
        ld      a,(hl)
        inc     hl
        ld      (x1),a
        ld      a,b
        cp      3
        jr      c,.got
        ld      a,(hl)
        inc     hl
        ld      (x2),a
.got:   push    hl
        ld      a,(x0)
        rrca
        rrca
        and     63
        call    b64c
        ld      a,(x0)
        and     3
        rlca
        rlca
        rlca
        rlca
        ld      b,a
        ld      a,(x1)
        rrca
        rrca
        rrca
        rrca
        and     15
        or      b
        call    b64c
        ld      a,(x1)
        and     15
        rlca
        rlca
        ld      b,a
        ld      a,(x2)
        rlca
        rlca
        and     3
        or      b
        call    b64c
        ld      a,(x2)
        and     63
        call    b64c
        pop     hl
        pop     bc
        ld      a,b
        cp      3
        jp      z,enc
        dec     de
        ld      a,'='
        ld      (de),a
        inc     de
        ld      a,b
        cp      2
        jp      z,enc
        dec     de
        dec     de
        ld      a,'='
        ld      (de),a
        inc     de
        inc     de
        jp      enc

b64c:   push    hl
        ld      hl,b64tab
        add     a,l
        ld      l,a
        jr      nc,.nc
        inc     h
.nc:    ld      a,(hl)
        ld      (de),a
        inc     de
        pop     hl
        ret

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

putch:  ld      e,a
        ld      a,255
        ld      (SCR_CT),a
        ld      a,e
        rst     #18
        dw      #0010
        ret

b64tab: db      "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

cmd_cr:   db    13,0
cmd_rm:   db    "rm -f /ram/pc.b64",13,0
cmd_echo: db    "echo ",0
cmd_app:  db    ">>/ram/pc.b64",13,0
cmd_dec1: db    "base64 -d /ram/pc.b64 >/NextPi/",0
cmd_dec2: db    " && ls -l /NextPi/",0

msg_usage: db   "PICOPY file: copy to /NextPi",13,0
msg_open:  db   "Cannot open the file",13,0
msg_read:  db   "Read error",13,0
msg_send:  db   "Sending to the Pi ",0
msg_done:  db   13,"Done. .piterm shows the result",13,0

args:     dw    0
savebank: db    0
handle:   db    0
x0:       db    0
x1:       db    0
x2:       db    0
fname:    ds    64
inbuf:    ds    48
outbuf:   ds    68

        savebin "build/PICOPY",start,$-start
