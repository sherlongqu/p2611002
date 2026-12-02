typedef unsigned int u32;
#define RXTX   (*(volatile u32 *)0xF0001000)
#define TXFULL (*(volatile u32 *)0xF0001004)
#define RXEMPTY (*(volatile u32 *)0xF0001008)
#define EV_EN  (*(volatile u32 *)0xF0001014)

int main(void)
{
    __asm__ volatile ("csrci mstatus, 8" ::: "memory");
    EV_EN = 0;
    /* announce */
    while (TXFULL & 1) ;
    RXTX = 'E';
    for (;;) {
        while (RXEMPTY & 1)
            ;
        u32 b = RXTX & 0xFF;
        while (TXFULL & 1)
            ;
        RXTX = b;
    }
    return 0;
}