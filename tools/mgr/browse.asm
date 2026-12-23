; SD card browser of the manager: its own SD driver (Z-Controller ports, the
; same card and SPI master as DivMMC) and FAT32 reader. Lists folders and
; disk images (TRD SCL FDI UDI TD0), sorted; ENTER on an image makes it disk A
; of the disk line (the rest of the line, disks B..D, stays) for send.
;
; The card is shared: esxDOS (#E7) or a program (#77) may be in the middle of
; a transfer when M1 comes (#04EF bit 3): then we do not touch it. The Pi
; (trdosd) gets the card only while we have it deselected, so a command of
; ours is never cut; a failed read is retried after a new init.
;
; List records, 64 bytes, 256 in each SRAM page at #C000 (#05EF window):
;   +0 flags (bit 4 folder, bit 7 "..")  +1 short name (11)  +12 cluster (4)
;   +16 name to show, 0-terminated (47 characters at most)

ZC_CTL  equ     #77             ; bit 1 = 0: card selected (bit 0 power, always 1)
ZC_DAT  equ     #57
LROWS   equ     17              ; list rows 2..18 (20, 21: the name panel)
REP1    equ     1000            ; key repeat: first delay, then the next ones, in keyboard
REP2    equ     150             ; scans of ~1100 T (7 MHz: 160 / 25 ms)

listpg: db      19, 20, 22, 23  ; SRAM pages of the records (16, 18, 21 belong to the firmware)

; ---------------------------------------------------------------- the browser
; CF = 1: an image was chosen, LINE changed

browse: call    keys_up         ; the ENTER / B that brought us here
        M04_IN
        bit     3,a
        ld      hl,msg_sdbusy
        jp      nz,b_fail
        call    cls
        ld      hl,0
        ld      (CUR_RC),hl
        ld      hl,msg_btitle
        call    print
        ld      hl,2 << 8 | 0
        ld      (CUR_RC),hl
        ld      hl,msg_reading
        call    print
        xor     a
        ld      (LASTK),a
        call    sd_init
        ld      hl,msg_sderr
        jp      c,b_fail
        call    fat_mount
        jp      c,b_fail        ; HL = the message

        ld      hl,(BMAGIC)     ; the last folder, if it is this card
        ld      de,"R" << 8 | "B"
        or      a
        sbc     hl,de
        jr      nz,.root
        ld      hl,CARDID
        ld      de,DATALBA
        call    cmp4
        jr      z,.load
.root:  ld      hl,"R" << 8 | "B"
        ld      (BMAGIC),hl
        ld      hl,DATALBA
        ld      de,CARDID
        ld      bc,4
        ldir
        call    go_root

.load:  ld      hl,22 << 8 | 0  ; (the list rows are all redrawn after)
        ld      (CUR_RC),hl
        ld      hl,msg_reading
        call    print
        call    read_dir
        jr      nc,.sort
        ld      a,(DEPTH)       ; the folder is gone (card changed?): the root
        or      a
        ld      hl,msg_sderr
        jp      z,b_fail
        call    go_root
        jr      .load
.sort:  call    sort
        ld      hl,(CURS)       ; cursor inside the list
        ld      de,(NENT)
        or      a
        sbc     hl,de
        jr      c,.cok
        ld      hl,0
        ld      (CURS),hl
        ld      (TOP),hl
.cok:   call    b_head
        call    fix_top
        call    b_list
.paint: call    b_attrs

.key:   call    getkey_rep
        cp      27
        jp      z,b_out
        cp      ' '
        jp      z,b_out
        cp      13
        jp      z,.enter
        cp      '0'             ; 0 = joystick fire
        jp      z,.enter
        cp      'A' | #80       ; SS + A..D: into that drive
        jr      c,.nss
        cp      'D' | #80 + 1
        jr      nc,.nss
        sub     'A' | #80
        jp      .ent1
.nss:        cp      12              ; CS+0 = DELETE: up a folder
        jr      z,.up
        and     #DF             ; upper case (digits keep bit 5 clear: see below)
        cp      'B'
        jp      z,b_out
        cp      'Q'
        jr      z,.prev
        cp      'A'
        jr      z,.next
        cp      'O'
        jr      z,.pgup
        cp      'P'
        jr      z,.pgdn
        cp      '7' & #DF       ; 7 (CS+7 = up arrow)
        jr      z,.prev
        cp      '6' & #DF
        jr      z,.next
        cp      '5' & #DF
        jr      z,.pgup
        cp      '8' & #DF
        jr      z,.pgdn
        jr      .key

.prev:  ld      hl,(CURS)
        ld      a,h
        or      l
        jr      z,.key
        dec     hl
.setc:  ld      (CURS),hl
.moved: call    fix_top
        call    nz,b_list
        jr      .paint
.next:  ld      hl,(CURS)
        inc     hl
        ld      de,(NENT)
        or      a
        sbc     hl,de
        jr      nc,.key
        add     hl,de
        jr      .setc
.pgup:  ld      hl,(CURS)
        ld      de,LROWS
        or      a
        sbc     hl,de
        jr      nc,.setc
        ld      hl,0
        jr      .setc
.pgdn:  ld      hl,(NENT)
        ld      a,h
        or      l
        jp      z,.key
        dec     hl              ; last entry
        push    hl
        ld      hl,(CURS)
        ld      de,LROWS
        add     hl,de
        pop     de
        push    hl
        or      a
        sbc     hl,de
        pop     hl
        jr      c,.setc
        ex      de,hl
        jr      .setc

.up:    ld      a,(DEPTH)
        or      a
        jp      z,.key
        call    go_up
        jp      .load

.enter: ld      a,(BDRV)        ; the drive the menu opened us for
.ent1:  ld      (DRVN),a
        ld      hl,(NENT)
        ld      a,h
        or      l
        jp      z,.key
        ld      hl,(CURS)
        call    idx_get
        ex      de,hl
        call    rec_addr        ; HL = the record
        ld      a,(hl)
        bit     7,a
        jr      nz,.up
        bit     4,a
        jr      z,.file
        call    go_down         ; folder
        jp      nc,.load
        jp      .key            ; too deep / path too long
.file:  call    set_line
        call    b_win0
        scf
        ret

b_out:  call    b_win0
        or      a
        ret

b_fail: push    hl              ; HL = message
        call    b_win0
        call    cls
        ld      hl,0
        ld      (CUR_RC),hl
        ld      hl,msg_btitle
        call    print
        ld      hl,3 << 8 | 0
        ld      (CUR_RC),hl
        pop     hl
        call    print
        ld      hl,msg_anykey
        call    print
        call    getkey
        or      a
        ret

b_win0: xor     a               ; the program's bank at #C000 again
        WIN_OUT
        ret

; ---------------------------------------------------------------- folders

go_root:
        xor     a
        ld      (DEPTH),a
        ld      (PATHLEN),a
        ld      (PATH),a
        ld      hl,0
        ld      (CURS),hl
        ld      (TOP),hl
        ld      hl,ROOTCL
        ld      de,DIRCL
        ld      bc,4
        ldir
        ret

; dstk: HL = DIRSTK entry of level DEPTH
dstk:   ld      a,(DEPTH)
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      de,DIRSTK
        add     hl,de
        ret

; go_down: HL = folder record; CF = 1: not possible
go_down:
        ld      a,(DEPTH)
        cp      MAXDEPTH
        ccf
        ret     c
        ld      a,(PATHLEN)
        cp      PATHMAX - 13
        ccf
        ret     c
        push    hl
        call    dstk            ; save: this folder, cursor, top, path length
        ex      de,hl
        ld      hl,DIRCL
        ld      bc,4
        ldir
        ld      hl,CURS
        ld      bc,4            ; CURS, TOP
        ldir
        ld      a,(PATHLEN)
        ld      (de),a
        ld      hl,DEPTH
        inc     (hl)
        pop     hl              ; the record
        push    hl
        ld      de,12           ; its cluster (0 = the root, in ".." of FAT)
        add     hl,de
        ld      de,DIRCL
        ld      bc,4
        ldir
        ld      hl,DIRCL
        ld      a,(hl)
        inc     hl
        or      (hl)
        inc     hl
        or      (hl)
        inc     hl
        or      (hl)
        jr      nz,.cl
        ld      hl,ROOTCL
        ld      de,DIRCL
        ld      bc,4
        ldir
.cl:    ld      a,(PATHLEN)     ; PATH += "/" + short name
        ld      e,a
        ld      d,0
        ld      hl,PATH
        add     hl,de
        ld      (hl),'/'
        inc     hl
        pop     de
        inc     de              ; the short name in the record
        call    fmt_sfn
        ld      de,PATH
        or      a
        sbc     hl,de
        ld      a,l
        ld      (PATHLEN),a
        ld      hl,0
        ld      (CURS),hl
        ld      (TOP),hl
        or      a
        ret

go_up:  ld      hl,DEPTH
        dec     (hl)
        call    dstk
        ld      de,DIRCL
        ld      bc,4
        ldir
        ld      de,CURS
        ld      bc,4
        ldir
        ld      a,(hl)
        ld      (PATHLEN),a
        ld      e,a
        ld      d,0
        ld      hl,PATH
        add     hl,de
        ld      (hl),0
        ret

; set_line: the word of drive DRVN in LINE := PATH/short name of record HL;
; the other drives keep theirs ("-" = no disk; trailing ones dropped)
set_line:
        push    hl
        ld      hl,PATH
        ld      de,NEWP
        ld      a,(PATHLEN)
        ld      c,a
        ld      b,0
        or      a
        jr      z,.np
        ldir
.np:    ex      de,hl
        ld      (hl),'/'
        inc     hl
        pop     de
        push    de
        inc     de
        call    fmt_sfn         ; NEWP: the new path, 0
        call    dname           ; and its long name for the menu
        ex      de,hl
        pop     hl
        ld      bc,16
        add     hl,bc
        ld      bc,DNLEN
        ldir
; line_put: the word of drive DRVN in LINE := NEWP
line_put:
        ld      hl,LINETMP
        ld      c,0             ; drive
.k:     ld      a,(DRVN)
        cp      c
        ld      de,NEWP
        jr      z,.cw
        ld      de,LINE         ; word C of LINE
        ld      b,c
        inc     b
        jr      .w1
.w0:    ld      a,(de)          ; skip a word and the spaces after it
        or      a
        jr      z,.w2
        inc     de
        cp      ' '
        jr      nz,.w0
.w1:    ld      a,(de)
        cp      ' '
        jr      nz,.w2
        inc     de
        jr      .w1
.w2:    djnz    .w0
        ld      a,(de)
        or      a
        jr      nz,.cw
        ld      (hl),'-'
        inc     hl
        jr      .nx
.cw:    ld      a,(de)
        or      a
        jr      z,.nx
        cp      ' '
        jr      z,.nx
        ld      (hl),a
        inc     hl
        inc     de
        jr      .cw
.nx:    ld      (hl),' '
        inc     hl
        inc     c
        ld      a,c
        cp      4
        jr      c,.k
.tr:    dec     hl              ; drop the trailing " -" words and spaces
        ld      a,(hl)
        cp      ' '
        jr      z,.tr
        cp      '-'
        jr      nz,.end
        ld      de,LINETMP      ; (drive A's "-" stays: the line is never empty)
        or      a
        sbc     hl,de
        add     hl,de
        jr      z,.end
        dec     hl
        ld      a,(hl)
        cp      ' '
        jr      z,.tr
        inc     hl
.end:   inc     hl
        ld      (hl),0
        ld      hl,LINETMP      ; back to LINE, cut at LINEMAX
        ld      de,LINE
        ld      bc,LINEMAX
.c:     ld      a,(hl)
        ld      (de),a
        or      a
        ret     z
        inc     hl
        inc     de
        dec     bc
        ld      a,b
        or      c
        jr      nz,.c
        ld      (de),a
        ret

; fmt_sfn: DE = 11-byte short name -> HL: "NAME.EXT", 0; HL = the 0
fmt_sfn:
        push    de
        ld      b,8
.b:     ld      a,(de)
        inc     de
        cp      ' '
        jr      z,.bs
        ld      (hl),a
        inc     hl
.bs:    djnz    .b
        ld      a,(de)
        cp      ' '
        jr      z,.end
        ld      (hl),'.'
        inc     hl
        ld      b,3
.e:     ld      a,(de)
        inc     de
        cp      ' '
        jr      z,.es
        ld      (hl),a
        inc     hl
.es:    djnz    .e
.end:   ld      (hl),0
        pop     de
        ret

; ---------------------------------------------------------------- screen

b_head: ld      hl,0
        ld      (CUR_RC),hl
        ld      hl,msg_btitle
        call    print
        ld      hl,1 << 8 | 1
        ld      (CUR_RC),hl
        ld      a,(PATHLEN)
        or      a
        ld      a,'/'
        jr      z,.root
        ld      hl,PATH         ; the end of it if long
        ld      a,(PATHLEN)
        sub     COLS - 1
        jr      c,.p
        ld      e,a
        ld      d,0
        add     hl,de
.p:     jp      print
.root:  jp      putch

b_bottom:
        ld      hl,22 << 8 | 0
        ld      (CUR_RC),hl
        ld      hl,msg_bkeys
        call    print
        ld      a,(BDRV)
        add     a,'A'
        call    putch
        ld      hl,msg_bkeys2
        jp      print

; fix_top: TOP so that CURS is on the screen; NZ = TOP changed
fix_top:
        ld      hl,(TOP)
        push    hl
        ld      de,(CURS)
        or      a
        sbc     hl,de           ; TOP > CURS: TOP = CURS
        jr      c,.lo
        jr      z,.lo
        ld      (TOP),de
        jr      .done
.lo:    ld      hl,(CURS)       ; CURS >= TOP + LROWS: TOP = CURS - LROWS + 1
        ld      de,(TOP)
        or      a
        sbc     hl,de
        ld      de,LROWS
        or      a
        sbc     hl,de
        jr      c,.done
        ld      hl,(CURS)
        ld      de,LROWS - 1
        or      a
        sbc     hl,de
        ld      (TOP),hl
.done:  pop     de
        ld      hl,(TOP)
        or      a
        sbc     hl,de
        ret

b_list: ld      h,1             ; path and list rows blank first
        ld      b,LROWS + 1
        call    clr_rows
        call    b_head
        xor     a
.r:     push    af
        call    b_row
        pop     af
        inc     a
        cp      LROWS
        jr      c,.r
        jp      b_bottom

; b_row: A = list row
b_row:  ld      e,a
        add     a,2
        ld      h,a
        ld      l,1
        ld      (CUR_RC),hl
        ld      d,0
        ld      hl,(TOP)
        add     hl,de           ; the entry
        ex      de,hl
        ld      hl,(NENT)
        scf
        sbc     hl,de           ; NENT - 1 - entry < 0: none
        ret     c               ; past the end: the row stays blank
        ex      de,hl
        call    idx_get
        ex      de,hl
        call    rec_addr
        ld      c,(hl)          ; flags
        ld      de,16
        add     hl,de
        ld      b,COLS - 3
.n:     ld      a,(hl)
        or      a
        jr      z,.e
        call    putch
        inc     hl
        djnz    .n
        ld      a,(hl)          ; longer: its last character shown becomes "..."
        or      a
        jr      z,.e
        ld      hl,(CUR_RC)
        dec     l
        ld      (CUR_RC),hl
        ld      a,127
        call    putch
.e:     bit     4,c
        ret     z
        ld      a,'/'
        jp      putch

; b_sbar: the scroll bar in column 31 of the list (only when it does not fit):
; its bright part = the entries shown
b_sbar: ld      hl,(NENT)
        ld      de,LROWS + 1
        or      a
        sbc     hl,de
        ret     c
        ld      hl,LROWS * LROWS        ; length: LROWS * LROWS / NENT, 1 at least
        ld      de,(NENT)
        call    div16
        or      a
        jr      nz,.l1
        inc     a
.l1:    ld      c,a
        ld      a,LROWS                 ; start: TOP * (LROWS - length) / (NENT - LROWS)
        sub     c
        ld      b,a
        inc     b
        ld      hl,0
        ld      de,(TOP)
.m:     dec     b
        jr      z,.md
        add     hl,de
        jr      .m
.md:    push    hl
        ld      hl,(NENT)
        ld      de,LROWS
        or      a
        sbc     hl,de
        ex      de,hl
        pop     hl
        call    div16
        ld      b,a
        ld      hl,#5800 + 2 * 32 + 31
        ld      e,0
.d:     ld      a,e
        sub     b
        jr      c,.t
        cp      c
        jr      nc,.t
        ld      a,(C_SEL)
        jr      .s
.t:     ld      a,(C_TITLE)
.s:     ld      (hl),a
        push    de
        ld      de,32
        add     hl,de
        pop     de
        inc     e
        ld      a,e
        cp      LROWS
        jr      c,.d
        ret

; div16: A = HL / DE (a small quotient), B kept
div16:  push    bc
        ld      b,0
.l:     or      a
        sbc     hl,de
        jr      c,.e
        inc     b
        jr      .l
.e:     ld      a,b
        pop     bc
        ret

; b_attrs: the list rows in the theme's colours (folders their own), the
; cursor bar, and the full name under the cursor in the panel (rows 20, 21)
b_attrs:
        ld      a,(C_NORM)
        ld      hl,#5800 + 64
        ld      bc,(LROWS + 1) * 32
        call    fill
        ld      a,(C_DET)
        ld      bc,64
        call    fill
        ld      b,0             ; folders
.f:     push    bc
        ld      l,b
        ld      h,0
        ld      de,(TOP)
        add     hl,de           ; the entry
        ex      de,hl
        ld      hl,(NENT)
        scf
        sbc     hl,de
        jr      c,.fe           ; past the end
        ex      de,hl
        call    idx_get
        ex      de,hl
        call    rec_addr
        ld      a,(hl)
        and     #90             ; a folder or ".."
        pop     bc
        push    bc
        jr      z,.fn
        ld      a,b
        add     a,2
        call    row_attr
        ld      a,(C_DIR)
        ld      bc,31
        call    fill
.fn:    pop     bc
        inc     b
        ld      a,b
        cp      LROWS
        jr      c,.f
        push    bc
.fe:    pop     bc
        call    b_sbar
        ld      h,20            ; the panel
        ld      b,2
        call    clr_rows
        ld      hl,20 << 8 | 1
        ld      (CUR_RC),hl
        ld      hl,(NENT)
        ld      a,h
        or      l
        ret     z
        ld      hl,(CURS)       ; the cursor bar
        ld      de,(TOP)
        or      a
        sbc     hl,de
        ld      a,l
        add     a,2
        call    row_attr
        ld      a,(C_SEL)
        ld      bc,31
        call    fill
        ld      hl,(CURS)       ; its name
        call    idx_get
        ex      de,hl
        call    rec_addr
        ld      c,(hl)
        ld      de,16
        add     hl,de
        call    print
        bit     4,c
        ret     z
        ld      a,'/'
        jp      putch

; row_attr: HL = the attributes of row A
row_attr:
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      de,#5800
        add     hl,de
        ret

; ---------------------------------------------------------------- keys with repeat

getkey_rep:
        call    scan
        jr      z,.up
        ld      e,a
        ld      a,(LASTK)
        cp      e
        jr      nz,.new
        ld      hl,(REPW)       ; the same key still down: repeat after a delay,
.d:     push    hl              ; watching the keys meanwhile (a new press counts)
        call    scan
        pop     hl
        jr      z,.up
        ld      e,a
        ld      a,(LASTK)
        cp      e
        jr      nz,.new
        dec     hl
        ld      a,h
        or      l
        jr      nz,.d
        ld      hl,REP2
        ld      (REPW),hl
        ld      a,(LASTK)
        ret
.up:    xor     a
        ld      (LASTK),a
.w:     call    scan_clk
        jr      z,.w
        ld      e,a
.new:   ld      a,e
        ld      (LASTK),a
        ld      hl,REP1
        ld      (REPW),hl
        ld      hl,#1000        ; debounce
.db:    dec     hl
        ld      a,h
        or      l
        jr      nz,.db
        ld      a,(LASTK)
        ret

; ---------------------------------------------------------------- records

; rec_addr: HL = record number -> its SRAM page at #C000, HL = address
rec_addr:
        push    bc
        push    de
        ld      a,h
        and     3
        ld      e,a
        ld      d,0
        push    hl
        ld      hl,listpg
        add     hl,de
        ld      a,(hl)
        pop     hl
        or      #80
        WIN_OUT
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      a,h
        or      #C0
        ld      h,a
        pop     de
        pop     bc
        ret

; new_rec: a record at the end of the list; HL = its address; CF = 1: list full
new_rec:
        ld      hl,(NENT)
        ld      a,h
        cp      MAXENT >> 8
        ccf
        ret     c
        push    hl
        ld      d,h
        ld      e,l
        call    idx_addr
        ld      (hl),e
        inc     hl
        ld      (hl),d
        pop     hl
        push    hl
        inc     hl
        ld      (NENT),hl
        pop     hl
        call    rec_addr
        or      a
        ret

idx_addr:                       ; HL = IDX + 2 * HL
        push    de
        add     hl,hl
        ld      de,IDX
        add     hl,de
        pop     de
        ret

idx_get:                        ; DE = IDX[HL]
        call    idx_addr
        ld      e,(hl)
        inc     hl
        ld      d,(hl)
        ret

; ---------------------------------------------------------------- sorting
; Shell sort of IDX: "..", then folders, then images, by name, case ignored

sort:   ld      hl,gaps
.g:     ld      e,(hl)
        inc     hl
        ld      d,(hl)
        inc     hl
        ld      a,d
        or      e
        ret     z
        push    hl
        ld      (GAP),de
        ld      hl,(NENT)
        or      a
        sbc     hl,de
        jr      c,.ng
        jr      z,.ng
        ld      (SI),de
.i:     ld      hl,(SI)
        ld      de,(NENT)
        or      a
        sbc     hl,de
        jr      nc,.ng
        ld      hl,(SI)
        call    idx_get
        ld      (STMP),de
        ex      de,hl
        call    make_key
        ld      hl,(SI)
        ld      (SJ),hl
.j:     ld      hl,(SJ)
        ld      de,(GAP)
        or      a
        sbc     hl,de
        jr      c,.put
        ld      (SJG),hl
        call    idx_get
        ex      de,hl
        call    cmp_key         ; record [j - gap] against the one being placed
        jr      c,.put
        jr      z,.put
        ld      hl,(SJG)
        call    idx_get
        ld      hl,(SJ)
        call    idx_addr
        ld      (hl),e
        inc     hl
        ld      (hl),d
        ld      hl,(SJG)
        ld      (SJ),hl
        jr      .j
.put:   ld      hl,(SJ)
        call    idx_addr
        ld      de,(STMP)
        ld      (hl),e
        inc     hl
        ld      (hl),d
        ld      hl,(SI)
        inc     hl
        ld      (SI),hl
        jr      .i
.ng:    pop     hl
        jp      .g

gaps:   dw      701, 301, 132, 57, 23, 10, 4, 1, 0

; key0: A = 1 for "..", 2 folder, 3 file (record at HL)
key0:   ld      a,(hl)
        bit     7,a
        ld      a,1
        ret     nz
        bit     4,(hl)
        ld      a,2
        ret     nz
        inc     a
        ret

upcase: cp      'a'
        ret     c
        cp      'z' + 1
        ret     nc
        sub     #20
        ret

; make_key: CMPBUF = key of record HL
make_key:
        call    rec_addr
        ld      de,CMPBUF
        call    key0
        ld      (de),a
        inc     de
        ld      bc,16
        add     hl,bc
.c:     ld      a,(hl)
        call    upcase
        ld      (de),a
        inc     hl
        inc     de
        or      a
        jr      nz,.c
        ret

; cmp_key: record HL against CMPBUF: CF = less, Z = equal
cmp_key:
        call    rec_addr
        ld      de,CMPBUF
        call    key0
        ex      de,hl
        cp      (hl)
        ex      de,hl
        ret     nz
        inc     de
        ld      bc,16
        add     hl,bc
.c:     ld      a,(hl)          ; upper case, inline
        cp      'a'
        jr      c,.u
        cp      'z' + 1
        jr      nc,.u
        sub     #20
.u:     ex      de,hl
        cp      (hl)
        ex      de,hl
        ret     nz
        or      a
        ret     z
        inc     hl
        inc     de
        jr      .c

; ---------------------------------------------------------------- folder reading

; read_dir: the folder DIRCL -> records; CF = 1: SD error
read_dir:
        ld      hl,0
        ld      (NENT),hl
        xor     a
        ld      (LFNOK),a
        ld      hl,DIRCL
        ld      de,CURCL
        ld      bc,4
        ldir
        ld      a,(DEPTH)
        or      a
        jr      z,.cl
        call    new_rec         ; ".." first
        ld      (hl),#90
        ld      de,16
        add     hl,de
        ld      (hl),'.'
        inc     hl
        ld      (hl),'.'
        inc     hl
        ld      (hl),0
.cl:    call    cl_ok
        jr      c,.done
        xor     a
        ld      (SECN),a
.sec:   call    clus_lba
        ld      hl,SECBUF
        call    sd_read
        ret     c
        ld      ix,SECBUF
        ld      b,16
.ent:   push    bc
        call    dir_entry
        pop     bc
        jr      c,.done         ; the end mark
        ld      de,32
        add     ix,de
        djnz    .ent
        ld      hl,SECN
        inc     (hl)
        ld      a,(SPC)
        cp      (hl)
        jr      nz,.sec
        call    next_cl
        ret     c
        jr      .cl
.done:  or      a
        ret

; dir_entry: IX = a 32-byte entry; CF = 1: the end of the folder
dir_entry:
        ld      a,(ix + 0)
        or      a
        scf
        ret     z
        cp      #E5
        jr      z,.reset
        ld      a,(ix + 11)
        cp      #0F
        jr      z,.lfn
        and     #0A             ; volume label, hidden
        jr      nz,.reset
        ld      a,(ix + 0)
        cp      '.'             ; . and ..
        jr      z,.reset
        ld      a,(LFNOK)       ; ._name of macOS and other dot names
        or      a
        jr      z,.nd
        ld      a,(LFNBUF)
        cp      '.'
        jr      z,.reset
.nd:    bit     4,(ix + 11)
        jr      nz,.add
        call    ext_ok
        jr      nz,.reset
.add:   call    new_rec
        jr      c,.reset        ; full: the rest is not shown
        ld      a,(ix + 11)
        and     #10
        ld      (hl),a
        inc     hl
        ex      de,hl           ; DE = record + 1
        push    ix
        pop     hl
        ld      bc,11
        ldir
        ex      de,hl
        ld      a,(ix + 26)
        ld      (hl),a
        inc     hl
        ld      a,(ix + 27)
        ld      (hl),a
        inc     hl
        ld      a,(ix + 20)
        ld      (hl),a
        inc     hl
        ld      a,(ix + 21)
        ld      (hl),a
        inc     hl              ; +16: the name
        ld      a,(LFNOK)
        or      a
        jr      z,.sfn
        ex      de,hl
        ld      hl,LFNBUF
        ld      bc,48
        ldir
        jr      .reset
.sfn:   push    ix
        pop     de
        call    fmt_sfn
.reset: xor     a
        ld      (LFNOK),a
        ret                     ; CF = 0 (XOR)

.lfn:   ld      a,(ix + 0)      ; long name part: 13 characters at (n - 1) * 13
        bit     6,a
        jr      z,.l1
        ld      hl,LFNBUF       ; the last part comes first: a new name
        ld      b,48
.z:     ld      (hl),0
        inc     hl
        djnz    .z
        ld      (LFNOK),a
.l1:    and     #1F
        dec     a
        cp      4               ; parts beyond 47 characters are not kept
        jr      nc,.lret
        ld      c,a
        add     a,a
        add     a,a
        ld      b,a
        add     a,a
        add     a,b
        add     a,c             ; * 13
        ld      e,a
        ld      d,0
        ld      hl,LFNBUF
        add     hl,de
        ex      de,hl           ; DE = where its characters go
        ld      hl,lfn_offs
        ld      b,13
.lc:    push    bc
        push    hl
        ld      c,(hl)
        ld      b,0
        push    ix
        pop     hl
        add     hl,bc
        ld      a,(hl)          ; UCS-2: A low, C high
        inc     hl
        ld      c,(hl)
        ld      b,a
        and     c
        inc     a
        jr      nz,.nff
        xor     a               ; FFFF: padding
        jr      .put
.nff:   ld      a,c
        or      a
        jr      nz,.q
        ld      a,b
        or      a
        jr      z,.put          ; 0000: the end
        cp      ' '
        jr      c,.q
        cp      127
        jr      c,.put
.q:     ld      a,'?'           ; not ASCII
.put:   ld      c,a
        ld      a,e
        cp      (LFNBUF + 47) & #FF
        jr      nc,.skip
        ld      a,c
        ld      (de),a
.skip:  inc     de
        pop     hl
        inc     hl
        pop     bc
        djnz    .lc
.lret:  or      a
        ret

lfn_offs:
        db      1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30

; ext_ok: Z = the short name at IX has an image extension
ext_ok: ld      hl,exts
.n:     ld      a,(hl)
        or      a
        jr      z,.no
        ld      a,(ix + 8)
        cp      (hl)
        inc     hl
        jr      nz,.s2
        ld      a,(ix + 9)
        cp      (hl)
        inc     hl
        jr      nz,.s1
        ld      a,(ix + 10)
        cp      (hl)
        ret     z
        inc     hl
        jr      .n
.s2:    inc     hl
.s1:    inc     hl
        jr      .n
.no:    or      1
        ret

exts:   db      "TRDSCLFDIUDITD0", 0

; ---------------------------------------------------------------- FAT32

; fat_mount: MBR (or none) and the FAT32 boot sector; CF = 1, HL = message
fat_mount:
        ld      hl,0
        ld      (LBA),hl
        ld      (LBA + 2),hl
        ld      hl,SECBUF
        call    sd_read
        ld      hl,msg_sderr
        ret     c
        call    is_fat32        ; no partition table?
        jr      z,.bpb
        ld      a,(SECBUF + #1C2)
        cp      #0B
        jr      z,.part
        cp      #0C
        jr      nz,.nofs
.part:  ld      hl,SECBUF + #1C6
        ld      de,LBA
        ld      bc,4
        ldir
        ld      hl,SECBUF
        call    sd_read
        ld      hl,msg_sderr
        ret     c
        call    is_fat32
        jr      nz,.nofs
.bpb:   ld      a,(SECBUF + #0D)
        ld      (SPC),a
        or      a
        jr      z,.nofs
        ld      b,0
.sh:    rrca                    ; log2: sectors per cluster is a power of 2
        jr      c,.shd
        inc     b
        jr      .sh
.shd:   ld      a,b
        ld      (SPCSH),a
        ld      hl,(SECBUF + #0E)   ; FAT = partition + reserved
        ld      (FATLBA),hl
        ld      hl,0
        ld      (FATLBA + 2),hl
        ld      hl,FATLBA
        ld      de,LBA
        call    add32
        ld      hl,FATLBA       ; data = FAT + copies * FAT size
        ld      de,DATALBA
        ld      bc,4
        ldir
        ld      a,(SECBUF + #10)
.nf:    push    af
        ld      hl,DATALBA
        ld      de,SECBUF + #24
        call    add32
        pop     af
        dec     a
        jr      nz,.nf
        ld      hl,SECBUF + #2C
        ld      de,ROOTCL
        ld      bc,4
        ldir
        ld      hl,#FFFF
        ld      (FATCACHE),hl
        ld      (FATCACHE + 2),hl
        or      a
        ret
.nofs:  ld      hl,msg_nofat
        scf
        ret

is_fat32:                       ; Z = "FAT32" at #52 of SECBUF
        ld      hl,SECBUF + #52
        ld      de,str_fat32
        ld      b,5
.c:     ld      a,(de)
        cp      (hl)
        ret     nz
        inc     hl
        inc     de
        djnz    .c
        ret

str_fat32:
        db      "FAT32"

add32:  ld      b,4             ; (HL) += (DE), 4 bytes
        or      a
.l:     ld      a,(de)
        adc     a,(hl)
        ld      (hl),a
        inc     hl
        inc     de
        djnz    .l
        ret

cmp4:   ld      b,4             ; Z = (HL) = (DE), 4 bytes
.l:     ld      a,(de)
        cp      (hl)
        ret     nz
        inc     hl
        inc     de
        djnz    .l
        ret

; cl_ok: CF = 1: CURCL is not a data cluster (end of the chain)
cl_ok:  ld      a,(CURCL + 3)
        and     #0F
        cp      #0F
        jr      nz,.low
        ld      a,(CURCL + 2)
        inc     a
        jr      nz,.ok
        ld      a,(CURCL + 1)
        inc     a
        jr      nz,.ok
        ld      a,(CURCL)
        cp      #F7
        ccf
        ret
.low:   ld      hl,CURCL + 1
        or      (hl)
        inc     hl
        or      (hl)
        jr      nz,.ok
        ld      a,(CURCL)
        cp      2
        ret
.ok:    or      a
        ret

; clus_lba: LBA = DATALBA + (CURCL - 2) << SPCSH + SECN
clus_lba:
        ld      hl,(CURCL)
        ld      de,(CURCL + 2)
        ld      a,d
        and     #0F
        ld      d,a
        ld      a,l
        sub     2
        ld      l,a
        ld      a,h
        sbc     a,0
        ld      h,a
        ld      a,e
        sbc     a,0
        ld      e,a
        ld      a,d
        sbc     a,0
        ld      d,a
        ld      a,(SPCSH)
        or      a
        jr      z,.ns
        ld      b,a
.sh:    add     hl,hl
        rl      e
        rl      d
        djnz    .sh
.ns:    ld      a,(SECN)
        or      l
        ld      l,a
        ld      (LBA),hl
        ld      (LBA + 2),de
        ld      hl,LBA
        ld      de,DATALBA
        jp      add32

; next_cl: CURCL = its FAT entry; CF = 1: SD error
next_cl:
        ld      hl,(CURCL)
        ld      de,(CURCL + 2)
        ld      a,l
        and     #7F
        ld      c,a             ; entry in the sector
        add     hl,hl           ; sector = CURCL >> 7
        rl      e
        rl      d
        ld      l,h
        ld      h,e
        ld      e,d
        ld      d,0
        ld      (LBA),hl
        ld      (LBA + 2),de
        push    bc
        ld      hl,LBA
        ld      de,FATLBA
        call    add32
        ld      hl,LBA
        ld      de,FATCACHE
        call    cmp4
        jr      z,.have
        ld      hl,FATBUF
        call    sd_read
        jr      c,.err
        ld      hl,LBA
        ld      de,FATCACHE
        ld      bc,4
        ldir
.have:  pop     bc
        ld      l,c
        ld      h,0
        add     hl,hl
        add     hl,hl
        ld      de,FATBUF
        add     hl,de
        ld      de,CURCL
        ld      bc,4
        ldir
        ld      a,(CURCL + 3)
        and     #0F
        ld      (CURCL + 3),a
        or      a
        ret
.err:   pop     bc
        ret

; ---------------------------------------------------------------- SD card

sd_desel:
        ld      a,3
        out     (ZC_CTL),a
        ld      a,#FF
        out     (ZC_DAT),a
        ret

; sd_cmd: HL = 6-byte frame, card selected; A = R1 (bit 7 = no answer)
sd_cmd: ld      a,#FF
        out     (ZC_DAT),a
        ld      bc,6 << 8 | ZC_DAT
        otir
        ld      b,16
.r:     in      a,(ZC_DAT)
        bit     7,a
        ret     z
        djnz    .r
        ret

; sd_cmda: A = command, DEHL = argument (CRC byte 01: CRC is off in SPI mode)
sd_cmda:
        push    hl
        ld      hl,CMDBUF
        or      #40
        ld      (hl),a
        inc     hl
        ld      (hl),d
        inc     hl
        ld      (hl),e
        inc     hl
        pop     de
        ld      (hl),d
        inc     hl
        ld      (hl),e
        inc     hl
        ld      (hl),1
        ld      hl,CMDBUF
        jr      sd_cmd

cmd0:   db      #40, 0, 0, 0, 0, #95
cmd8:   db      #48, 0, 0, 1, #AA, #87

; sd_init: CF = 1: no card
sd_init:
        call    sd_desel
        ld      b,20            ; 160 clocks deselected
.cl:    ld      a,#FF
        out     (ZC_DAT),a
        djnz    .cl
        ld      a,1
        out     (ZC_CTL),a
        ld      e,20
.c0:    push    de
        ld      hl,cmd0
        call    sd_cmd
        pop     de
        cp      1
        jr      z,.idle
        dec     e
        jr      nz,.c0
        jp      .fail
.idle:  xor     a
        ld      (SDV2),a
        ld      hl,cmd8
        call    sd_cmd
        cp      1
        jr      nz,.v1
        in      a,(ZC_DAT)
        in      a,(ZC_DAT)
        in      a,(ZC_DAT)
        in      a,(ZC_DAT)
        cp      #AA
        jr      nz,.v1
        ld      a,#40
        ld      (SDV2),a
.v1:    ld      ix,30000
.a41:   ld      a,55
        ld      de,0
        ld      hl,0
        call    sd_cmda
        ld      a,(SDV2)
        ld      d,a
        ld      e,0
        ld      hl,0
        ld      a,41
        call    sd_cmda
        or      a
        jr      z,.ready
        dec     ix
        ld      a,ixh
        or      ixl
        jr      nz,.a41
        jr      .fail
.ready: xor     a
        ld      (SDHC),a
        ld      a,(SDV2)
        or      a
        jr      z,.c16
        ld      a,58
        ld      de,0
        ld      hl,0
        call    sd_cmda
        or      a
        jr      nz,.c16
        in      a,(ZC_DAT)      ; OCR bits 31..24: bit 30 = CCS
        ld      c,a
        in      a,(ZC_DAT)
        in      a,(ZC_DAT)
        in      a,(ZC_DAT)
        ld      a,c
        and     #40
        ld      (SDHC),a
        jr      nz,.done
.c16:   ld      a,16
        ld      de,0
        ld      hl,512
        call    sd_cmda
.done:  call    sd_desel
        or      a
        ret
.fail:  call    sd_desel
        scf
        ret

; sd_read: sector LBA -> HL (512 bytes); CF = 1: failed (after new inits)
sd_read:
        ld      (RDDST),hl
        ld      a,4
        ld      (RETRY),a
.try:   call    sd_read1
        ret     nc
        call    sd_init
        ld      hl,RETRY
        dec     (hl)
        jr      nz,.try
        scf
        ret

sd_read1:
        ld      a,1
        out     (ZC_CTL),a
        ld      hl,(LBA)
        ld      de,(LBA + 2)
        ld      a,(SDHC)
        or      a
        jr      nz,.blk
        ld      d,e             ; byte address: << 9
        ld      e,h
        ld      h,l
        ld      l,0
        add     hl,hl
        rl      e
        rl      d
.blk:   ld      a,17
        call    sd_cmda
        or      a
        jr      nz,.err
        ld      hl,0
.tok:   in      a,(ZC_DAT)
        cp      #FE
        jr      z,.data
        cp      #FF
        jr      nz,.err
        dec     hl
        ld      a,h
        or      l
        jr      nz,.tok
        jr      .err
.data:  ld      hl,(RDDST)
        ld      bc,ZC_DAT       ; B = 0: 256 bytes each
        inir
        inir
        in      a,(c)           ; CRC
        in      a,(c)
        call    sd_desel
        or      a
        ret
.err:   call    sd_desel
        scf
        ret

; ---------------------------------------------------------------- texts

msg_btitle: db  "Choose an image", 0
msg_reading: db "Reading the SD card...", 0
msg_bkeys:  db  "ENTER/0 into ", 0
msg_bkeys2: db  ":  SS+A..D into that drive", 13
            db  "Q/A 7/6 move  O/P 5/8 page  DEL up  ", 1, "Back", 0
msg_sdbusy: db  "The SD card is in use by esxDOS", 13
            db  "or a program: try again later.", 13, 0
msg_sderr:  db  "SD card error.", 13, 0
msg_nofat:  db  "No FAT32 on the SD card.", 13, 0
