typedef unsigned int u32;
#define RXTX   (*(volatile u32 *)0xF0001000)
#define TXFULL (*(volatile u32 *)0xF0001004)

int main(void)
{
    __asm__ volatile ("csrci mstatus, 8" ::: "memory");
    for (;;) {
        while (TXFULL & 1) ;
        RXTX = 'S';                 /* SBI handoff reached this code */
    }
    return 0;
}