/* crc.h - zlib-style CRC-32 (IEEE, reflected 0xEDB88320); start with 0, feed chunks. GPLv3. */
#ifndef CRC_H
#define CRC_H
#include <stdint.h>
uint32_t crc32_update(uint32_t crc, const unsigned char *p, unsigned n);
#endif
