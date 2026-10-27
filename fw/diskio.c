// diskio.c - FatFs media access layer: volume -> SD chip select (board_cfg.h)
#include "ff.h"
#include "diskio.h"
#include "sd.h"
#include "board_cfg.h"


DSTATUS disk_initialize(BYTE pdrv)
{
    return pdrv < BOARD_VOLUMES && sd_init(board_vols[pdrv].cs) == 0 ? 0 : STA_NOINIT;
}

DSTATUS disk_status(BYTE pdrv)
{
    return pdrv < BOARD_VOLUMES && sd_ready(board_vols[pdrv].cs) ? 0 : STA_NOINIT;
}

DRESULT disk_read(BYTE pdrv, BYTE *buff, LBA_t sector, UINT count)
{
    return sd_read(board_vols[pdrv].cs, sector, buff, count) ? RES_ERROR : RES_OK;
}

DRESULT disk_write(BYTE pdrv, const BYTE *buff, LBA_t sector, UINT count)
{
    return sd_write(board_vols[pdrv].cs, sector, buff, count) ? RES_ERROR : RES_OK;
}

DRESULT disk_ioctl(BYTE pdrv, BYTE cmd, void *buff)
{
    switch (cmd) {
    case CTRL_SYNC:        return sd_sync(board_vols[pdrv].cs) ? RES_ERROR : RES_OK;
    case GET_SECTOR_SIZE:  *(WORD *)buff = 512; return RES_OK;
    case GET_BLOCK_SIZE:   *(DWORD *)buff = 1; return RES_OK;
    default:               return RES_PARERR;
    }
}
