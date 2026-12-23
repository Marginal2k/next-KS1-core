; RAM of the SD card browser (browse.asm), in the manager's RAM page

SDHC    equ     #9E90           ; 0 = byte addresses (SDSC), else block numbers
SDV2    equ     #9E91           ; #40: the card answered CMD8 (HCS for ACMD41)
RETRY   equ     #9E92
SPCSH   equ     #9E93           ; log2 of sectors per cluster
SPC     equ     #9E94           ; sectors per cluster
SECN    equ     #9E95           ; sector within the cluster
LFNOK   equ     #9E96           ; a long name is in LFNBUF
LASTK   equ     #9E97           ; key repeat: the key held
REPW    equ     #9E98           ; key repeat: the next delay (2)
NENT    equ     #9E9A           ; entries in the list (2)
CURS    equ     #9E9C           ; cursor (2)
TOP     equ     #9E9E           ; first entry on the screen (2)
DEPTH   equ     #9EA0           ; folders below the root
PATHLEN equ     #9EA1
RDDST   equ     #9EA2           ; sd_read destination (2)
GAP     equ     #9EA4           ; sort (2 each)
SI      equ     #9EA6
SJ      equ     #9EA8
SJG     equ     #9EAA
STMP    equ     #9EAC
BMAGIC  equ     #9EAE           ; "BR": the browser state below is valid (2)
LBA     equ     #9EB0           ; sector to read (4)
FATLBA  equ     #9EB4           ; first FAT sector (4)
DATALBA equ     #9EB8           ; sector of cluster 2 (4)
ROOTCL  equ     #9EBC           ; root folder cluster (4)
FATCACHE equ    #9EC0           ; sector in FATBUF (4)
CURCL   equ     #9EC4           ; cluster being read (4)
DIRCL   equ     #9EC8           ; the folder shown (4)
CARDID  equ     #9ECC           ; DATALBA of the card the state belongs to (4)
CMDBUF  equ     #9ED0           ; SD command frame (6)

LFNBUF  equ     #9F00           ; 48 bytes, 47 characters + 0 (must not cross a 256 boundary)
CMPBUF  equ     #9F40           ; sort key (64)
LINETMP equ     #AE80           ; new disk line (512)
SECBUF  equ     #A000           ; 512
FATBUF  equ     #A200           ; 512
IDX     equ     #A400           ; sorted list: record numbers (2 x MAXENT)
DIRSTK  equ     #AC00           ; per level: cluster 4, cursor 2, top 2, path length 1 (16 bytes)
PATH    equ     #AD00           ; "/DIR/SUB" short names (PATHMAX + 1)
PATHMAX equ     100
MAXDEPTH equ    15
MAXENT  equ     1024            ; records: 64 bytes, 256 per SRAM page at #C000
