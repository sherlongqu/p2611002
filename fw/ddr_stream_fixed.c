/* Minimal fixed-address DDR streamer: copy N bytes from the console to ADDR.
   No header, no CRC, no prints - the simplest thing that can possibly work. */
typedef unsigned int u32;
typedef unsigned char u8;

#define RXTX    (*(volatile u32 *)0xF0001000)
#define TXFULL  (*(volatile u32 *)0xF0001004)
#define RXEMPTY (*(volatile u32 *)0xF0001008)
#define EV_EN   (*(volatile u32 *)0xF0001014)

#ifndef LEN
#define LEN 4096
#endif
#ifndef ADDR
#define ADDR 0x48000000u
#endif
#ifndef ENTRY
#define ENTRY 0x40000000u
#endif

int main(void)
{
    volatile u8 *dst = (volatile u8 *)ADDR;
    u32 i;

    __asm__ volatile ("csrci mstatus, 8" ::: "memory");
    EV_EN = 0;

    while (TXFULL & 1) ;
    RXTX = 'R';                      /* ready */

    for (i = 0; i < LEN; i++) {
        while (RXEMPTY & 1)
            ;
        dst[i] = (u8)(RXTX & 0xFF);
    }

    while (TXFULL & 1) ;
    RXTX = 'J';                      /* jumping */

    ((void (*)(void))ENTRY)();
    for (;;)
        ;
}