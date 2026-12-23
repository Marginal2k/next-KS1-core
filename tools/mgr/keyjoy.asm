; KeyJoy page of the manager (included by mgr.asm): two sets, KeyJoy 1 and
; KeyJoy 2, of the Spectrum key each joystick / pad button presses. A port
; set to KeyJoy 1 or 2 (#E3) takes all 12 buttons from that set; a port set
; to Kempston, Sinclair or Cursor takes its extra buttons (C A START Y Z X
; MODE) from the set of its number (Joy 1: set 1, Joy 2: set 2); "off"
; presses nothing. The core's map (membrane_stick of the Next, one half per
; port) can only be written (#E4 address, #E5 key), so the sets live here
; (KJMAP) and the core's halves are rewritten on every manager call and on
; every change. Q/A 7/6 move, ENTER / 0 set the key (the next key pressed),
; DELETE no key, 1 / 2 the set, S save (ks1.cfg), B / BREAK back.
;
; joy_next: the next joystick kind on a port that does not clash with the
; other port: never the same kind twice, Cursor never with a Sinclair (their
; keys overlap); "off" always fits.

NKJ     equ     12              ; buttons
KROW    equ     2
KCOL    equ     16

; KJMAP: 2 x 12 keys, half-row << 3 | bit (#FE row 0 .. #7F row 7), 7 = none
kj_init:                        ; first call since power-up: defaults
        ld      hl,KJMAG
        ld      a,(hl)
        cp      'K'
        jr      z,kj_all
        ld      (hl),'K'
        ld      hl,kj_def
        ld      de,KJMAP
        ld      bc,NKJ
        ldir
        ld      hl,kj_def2
        ld      bc,NKJ
        ldir
kj_all: ld      a,#E3           ; both halves of the core's map from the kinds
        call    cfg_rd
        ld      (KJK),a
        ld      d,0             ; D = port 0 / 1
.p:     ld      a,(KJK)
        bit     0,d
        jr      z,.k
        rrca
        rrca
        rrca
        rrca
.k:     and     7               ; this port's kind
        ld      hl,kj_none
        cp      7               ; off
        jr      z,.set
        ld      hl,KJMAP + NKJ
        cp      6               ; KeyJoy 2
        jr      z,.set
        ld      hl,KJMAP
        cp      5               ; KeyJoy 1
        jr      z,.set
        bit     0,d             ; others: the set of the port's number
        jr      z,.set
        ld      hl,KJMAP + NKJ
.set:   ld      e,0             ; E = button
.b:     push    hl
        push    de
        ld      a,d             ; address: port = bit 4
        add     a,a
        add     a,a
        add     a,a
        add     a,a
        or      e
        ld      e,a
        ld      a,#E4
        call    cfg_wr
        pop     de
        pop     hl
        push    hl
        push    de
        ld      a,(hl)
        ld      e,a
        ld      a,#E5
        call    cfg_wr
        pop     de
        pop     hl
        inc     hl
        inc     e
        ld      a,e
        cp      NKJ
        jr      c,.b
        inc     d
        ld      a,d
        cp      2
        jr      c,.p
        ret

kj_none: ds     NKJ, 7

; joy_next: B = 0 (Joy 1) / 4 (Joy 2): that port's next kind (see above),
; written to #E3 and the map
joy_next:
        push    bc
        ld      a,#E3
        call    cfg_rd
        pop     bc
        bit     2,b             ; work with this port in bits 2:0
        jr      z,.s
        rrca
        rrca
        rrca
        rrca
.s:     ld      l,a
        rrca
        rrca
        rrca
        rrca
        and     7
        ld      h,a             ; H = the other port's kind
        ld      a,l
        and     7
.n:     inc     a
        and     7
        call    clash
        jr      c,.n
        ld      c,a
        ld      a,h
        add     a,a
        add     a,a
        add     a,a
        add     a,a
        or      c
        bit     2,b
        jr      z,.w
        rrca
        rrca
        rrca
        rrca
.w:     ld      e,a
        ld      a,#E3
        call    cfg_wr
        jp      kj_all

; clash: carry = kind A may not go with kind H; keeps A, H
clash:  cp      7
        jr      z,.no
        cp      h
        jr      z,.yes
        ld      c,a
        cp      4               ; Cursor here: a Sinclair there?
        jr      z,.sh
        ld      a,h
        cp      4               ; Cursor there: a Sinclair here?
        ld      a,c
        jr      nz,.no
        jr      .sin
.sh:    ld      a,h
.sin:   cp      2               ; A = 2 or 3 (Sinclair 1, 2): carry
        jr      c,.no2
        cp      4
        ld      a,c
        ret
.no2:   ld      a,c
.no:    or      a
        ret
.yes:   scf
        ret

keyjoy: xor     a
        ld      (KJSEL),a
        ld      (KCUR),a
.new:   call    cls
        ld      hl,0
        ld      (CUR_RC),hl
        ld      hl,msg_kjt
        call    print
        ld      a,(KJSEL)
        add     a,'1'
        call    putch
        ld      hl,(KROW + NKJ + 1) << 8 | 1
        ld      (CUR_RC),hl
        ld      hl,msg_kjk
        call    print
        ld      hl,22 << 8 | 0
        ld      (CUR_RC),hl
        ld      hl,msg_kjh
        call    print
        xor     a
.all:   push    af
        call    kj_row
        pop     af
        inc     a
        cp      NKJ
        jr      c,.all
.paint: ld      a,(KCUR)
        ld      bc,NKJ << 8 | KROW
        call    bar
.key:   call    getkey
        cp      27
        ret     z
        cp      13
        jr      z,.set
        cp      '0'
        jr      z,.set
        cp      12
        jr      z,.none
        cp      '7'
        jr      z,.up
        cp      '6'
        jr      z,.dn
        cp      '1'
        jr      z,.jl
        cp      '2'
        jr      z,.jr
        and     #DF
        cp      'B'
        ret     z
        cp      'S'
        jr      z,.save
        cp      'Q'
        jr      z,.up
        cp      'A'
        jr      z,.dn
        jr      .key
.jl:    xor     a
        jr      .j
.jr:    ld      a,1
.j:     ld      (KJSEL),a
        jp      .new
.up:    ld      a,(KCUR)
        or      a
        jr      z,.key
        dec     a
.cur:   ld      (KCUR),a
        jr      .paint
.dn:    ld      a,(KCUR)
        cp      NKJ - 1
        jr      nc,.key
        inc     a
        jr      .cur
.none:  ld      c,7
        jr      .put
.save:  ld      hl,(KROW + NKJ + 4) << 8 | 1
        call    s_clr
        call    cfg_file
        call    print
        call    keys_up
        jp      .key
.set:   ld      hl,(KROW + NKJ + 4) << 8 | 1
        ld      (CUR_RC),hl
        ld      hl,msg_kjp
        call    print
        call    rawkey
        ld      c,a
        ld      hl,(KROW + NKJ + 4) << 8 | 1
        ld      (CUR_RC),hl
        ld      hl,msg_kjb
        call    print
.put:   call    kj_ent          ; HL = the entry
        ld      (hl),c
        call    kj_all
        ld      a,(KCUR)
        call    kj_row
        call    keys_up
        jp      .key

; kj_ent: HL = KJMAP entry of the cursor in this set, A = its number;
; kj_at: the same for button A
kj_ent: ld      a,(KCUR)
kj_at:  ld      e,a
        ld      a,(KJSEL)
        or      a
        ld      a,e
        jr      z,.e
        add     a,NKJ
.e:     ld      e,a
        ld      d,0
        ld      hl,KJMAP
        add     hl,de
        ret

; kj_row: row of button A
kj_row: push    af
        add     a,KROW
        ld      h,a
        ld      l,1
        ld      (CUR_RC),hl
        pop     af
        push    af
        ld      l,a             ; the button name, 7 bytes each
        ld      h,0
        ld      e,l
        ld      d,h
        add     hl,hl
        add     hl,hl
        add     hl,hl
        sbc     hl,de
        ld      de,kj_btn
        add     hl,de
        call    print
        ld      hl,(CUR_RC)
        ld      l,KCOL
        ld      (CUR_RC),hl
        pop     af
        call    kj_at
        ld      a,(hl)          ; the key: its name, 6 bytes each
        cp      64
        jr      c,.k
        ld      a,7
.k:     ld      l,a
        and     7
        cp      5
        ld      a,l
        jr      c,.ok
        ld      a,40            ; none
        jr      .nm
.ok:    rrca                    ; row * 5 + bit
        rrca
        rrca
        and     7
        ld      e,a
        add     a,a
        add     a,a
        add     a,e
        ld      e,a
        ld      a,l
        and     7
        add     a,e
.nm:    ld      l,a
        ld      h,0
        add     hl,hl
        ld      e,l
        ld      d,h
        add     hl,hl
        add     hl,de           ; * 6
        ld      de,kj_keys
        add     hl,de
        jp      print

; rawkey: waits for a key; A = half-row << 3 | bit (shifts are keys too)
rawkey: call    keys_up
.w:     ld      bc,#FEFE
        ld      d,0
.r:     in      a,(c)
        cpl
        and     #1F
        jr      nz,.got
        ld      a,d
        add     a,8
        ld      d,a
        rlc     b
        jr      c,.r
        jr      .w
.got:   rrca
        jr      c,.bit
        inc     d
        jr      .got
.bit:   ld      a,d
        ret

kj_def: db      5 << 3 | 0      ; R  P   (half-row 5 = #DF: P O I U Y)
        db      5 << 3 | 1      ; L  O
        db      1 << 3 | 0      ; D  A
        db      2 << 3 | 0      ; U  Q
        db      7 << 3 | 0      ; B  SPACE
        db      7 << 3 | 2      ; C  M
        db      7 << 3 | 3      ; A  N
        db      6 << 3 | 0      ; START  ENTER
        db      7, 7, 7, 7      ; Y Z X MODE: none
kj_def2: db     4 << 3 | 3      ; R  7   (half-row 4 = #EF: 0 9 8 7 6), as Sinclair 1
        db      4 << 3 | 4      ; L  6
        db      4 << 3 | 2      ; D  8
        db      4 << 3 | 1      ; U  9
        db      4 << 3 | 0      ; B  0
        db      7, 7, 7         ; C A START: none
        db      7, 7, 7, 7      ; Y Z X MODE: none

kj_btn: db      "Right ", 0
        db      "Left  ", 0
        db      "Down  ", 0
        db      "Up    ", 0
        db      "Fire B", 0
        db      "C     ", 0
        db      "A     ", 0
        db      "Start ", 0
        db      "Y *   ", 0
        db      "Z *   ", 0
        db      "X *   ", 0
        db      "Mode *", 0

kj_keys: db     "CAPS ", 0, "Z    ", 0, "X    ", 0, "C    ", 0, "V    ", 0
        db      "A    ", 0, "S    ", 0, "D    ", 0, "F    ", 0, "G    ", 0
        db      "Q    ", 0, "W    ", 0, "E    ", 0, "R    ", 0, "T    ", 0
        db      "1    ", 0, "2    ", 0, "3    ", 0, "4    ", 0, "5    ", 0
        db      "0    ", 0, "9    ", 0, "8    ", 0, "7    ", 0, "6    ", 0
        db      "P    ", 0, "O    ", 0, "I    ", 0, "U    ", 0, "Y    ", 0
        db      "ENTER", 0, "L    ", 0, "K    ", 0, "J    ", 0, "H    ", 0
        db      "SPACE", 0, "SYMB ", 0, "M    ", 0, "N    ", 0, "B    ", 0
        db      "-    ", 0      ; 40: none

msg_kjt:    db  "KeyJoy set ", 0
msg_kjk:    db  "* 6-button pad only", 13
            db  " Set N = KeyJoy N + Joy N extras", 0
msg_kjh:    db  "Q/A 7/6 move  ENTER/0 set key  DEL no key", 13
            db  1, "1/", 1, "2 set  ", 1, "Save  ", 1, "Back", 0
msg_kjp:    db  "Press the Spectrum key...", 0
msg_kjb:    db  "                         ", 0
