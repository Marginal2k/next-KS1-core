; ks1.cfg: the settings that the DS1307 has no room for (included by mgr.asm):
; the joystick kinds (#E3) and both KeyJoy sets. The file is one 512-byte
; sector, /MACHINES/PENTAGON/KS1.CFG, shipped with the core and listed in
; core.cfg (resource=ks1.cfg,24): the Next firmware loads it into SRAM page
; CFGPG at power-up. The core then calls the manager once without a key
; (#07EF bit 0 = 0) and boot_apply takes it from there. S in Settings or on
; the KeyJoy page writes the sector back over the file's first cluster: the
; file exists and keeps its size, so the FAT is never touched.
;
;   0  "KS1C"   4  version 1   5  #E3   6..29  KJMAP (2 x 12)
;   30  the manager's theme (0 Classic, 1 Dark)   31  its font (0 Rebound,
;   1 our own)   rest 0

CFGPG   equ     24              ; SRAM page of the resource
CFGVER  equ     1
FNPTR   equ     #9EE0           ; find_ent: the name (2)

; boot_apply: the power-up call (no screen, no keys): ks1.cfg -> #E3 and
; the core's KeyJoy map; without a valid file the default sets
boot_apply:
        xor     a
        ld      (KJMAG),a       ; RAM after power-up: anything
        ld      (THEME),a
        ld      (FONTN),a
        ld      a,#80 | CFGPG
        WIN_OUT
        ld      hl,#C000
        ld      de,cf_magic
        ld      b,4
.m:     ld      a,(de)
        cp      (hl)
        jr      nz,.none
        inc     hl
        inc     de
        djnz    .m
        ld      a,(hl)          ; version
        cp      CFGVER
        jr      nz,.none
        inc     hl
        inc     hl              ; (#E3 below)
        ld      de,KJMAP
        ld      bc,2 * NKJ
        ldir
        ld      a,'K'
        ld      (KJMAG),a
        ld      a,(#C000 + 30)
        ld      (THEME),a
        ld      a,(#C000 + 31)
        ld      (FONTN),a
        ld      a,(#C005)
        ld      e,a
        ld      a,#E3
        call    cfg_wr
.none:  xor     a
        WIN_OUT
        jp      kj_init         ; defaults if no file; the map to the core

; cfg_file: writes ks1.cfg; HL = the message to show
cfg_file:
        M04_IN
        bit     3,a             ; esxDOS or the program is using the card
        ld      hl,msg_cfbusy
        ret     nz
        call    sd_init
        ld      hl,msg_cferr
        ret     c
        call    fat_mount
        ld      hl,msg_cferr
        ret     c
        ld      hl,ROOTCL
        ld      de,CURCL
        ld      bc,4
        ldir
        ld      hl,cf_path
.dir:   push    hl
        call    find_ent
        pop     hl
        jr      c,.nf
        ld      de,11
        add     hl,de
        ld      a,(hl)
        or      a
        jr      nz,.dir
        call    cl_ok           ; an empty file has no cluster
        jr      c,.nf
        xor     a
        ld      (SECN),a
        call    clus_lba
        ld      hl,SECBUF       ; the sector
        ld      de,SECBUF + 1
        ld      bc,511
        ld      (hl),0
        ldir
        ld      hl,cf_magic
        ld      de,SECBUF
        ld      bc,4
        ldir
        ld      a,CFGVER
        ld      (de),a
        inc     de
        push    de
        ld      a,#E3
        call    cfg_rd
        pop     de
        ld      (de),a
        inc     de
        ld      hl,KJMAP
        ld      bc,2 * NKJ
        ldir
        ld      a,(THEME)
        ld      (de),a
        inc     de
        ld      a,(FONTN)
        ld      (de),a
        ld      hl,SECBUF
        call    sd_write
        ld      hl,msg_cferr
        ret     c
        ld      hl,msg_cfok
        ret
.nf:    ld      hl,msg_cfnf
        ret

; find_ent: the 8.3 name at HL (11 bytes) in the folder from CURCL;
; CF = 0: found, CURCL = its first cluster; CF = 1: not there or SD error
find_ent:
        ld      (FNPTR),hl
.cl:    call    cl_ok
        ret     c
        xor     a
        ld      (SECN),a
.sec:   call    clus_lba
        ld      hl,SECBUF
        call    sd_read
        ret     c
        ld      ix,SECBUF
        ld      b,16
.ent:   ld      a,(ix + 0)
        or      a
        scf
        ret     z               ; the end of the folder
        cp      #E5
        jr      z,.nx
        ld      a,(ix + 11)
        cp      #0F             ; long name part
        jr      z,.nx
        and     #08             ; volume label
        jr      nz,.nx
        push    bc
        push    ix
        pop     de
        ld      hl,(FNPTR)
        ld      b,11
.c:     ld      a,(de)
        cp      (hl)
        jr      nz,.ne
        inc     de
        inc     hl
        djnz    .c
        pop     bc
        ld      a,(ix + 26)
        ld      (CURCL),a
        ld      a,(ix + 27)
        ld      (CURCL + 1),a
        ld      a,(ix + 20)
        ld      (CURCL + 2),a
        ld      a,(ix + 21)
        ld      (CURCL + 3),a
        or      a
        ret
.ne:    pop     bc
.nx:    ld      de,32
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

; sd_write: HL (512 bytes) -> sector LBA; CF = 1: failed
sd_write:
        ld      (RDDST),hl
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
.blk:   ld      a,24
        call    sd_cmda
        or      a
        jr      nz,.err
        ld      a,#FF
        out     (ZC_DAT),a
        ld      a,#FE           ; data token
        out     (ZC_DAT),a
        ld      hl,(RDDST)
        ld      bc,ZC_DAT       ; B = 0: 256 bytes each
        otir
        otir
        ld      a,#FF           ; CRC (off in SPI mode)
        out     (c),a
        out     (c),a
        ld      b,8
.rsp:   in      a,(c)           ; data response: xxx0 0101 = accepted
        cp      #FF
        jr      nz,.got
        djnz    .rsp
.got:   and     #1F
        cp      5
        jr      nz,.err
        ld      e,16            ; busy (0) while the card writes
        ld      hl,0
.bz:    in      a,(c)
        inc     a
        jr      z,.ok
        dec     hl
        ld      a,h
        or      l
        jr      nz,.bz
        dec     e
        jr      nz,.bz
.err:   call    sd_desel
        scf
        ret
.ok:    call    sd_desel
        or      a
        ret

cf_magic:   db  "KS1C"
cf_path:    db  "MACHINES   ", "PENTAGON   ", "KS1     CFG", 0
msg_cfok:   db  "ks1.cfg saved.", 0
msg_cfbusy: db  "SD in use: ks1.cfg not saved.", 0
msg_cferr:  db  "SD error: ks1.cfg not saved.", 0
msg_cfnf:   db  "No /machines/pentagon/ks1.cfg", 0
