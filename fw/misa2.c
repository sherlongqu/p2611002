typedef unsigned int u32;
#define RXTX   (*(volatile u32 *)0xF0001000)
#define TXFULL (*(volatile u32 *)0xF0001004)

static void pc(char c) { while (TXFULL & 1) ; RXTX = (u32)(unsigned char)c; }
static void delay(void) { for (volatile int i = 0; i < 3000000; i++) ; }

int main(void)
{
    __asm__ volatile ("csrci mstatus, 8" ::: "memory");
    for (;;) {
        u32 misa = 0;
        __asm__ volatile ("csrr %0, misa" : "=r"(misa));
        pc('[');
        pc((misa & (1u << 18)) ? 'S' : '-');   /* supervisor mode */
        pc((misa & (1u << 12)) ? 'M' : '-');   /* machine mode   */
        pc((misa & (1u <<  8)) ? 'I' : '-');   /* base integer   */
        pc((misa & (1u <<  0)) ? 'A' : '-');   /* atomics        */
        pc((misa & (1u <<  2)) ? 'C' : '-');   /* compressed     */
        pc((misa & (1u <<  4)) ? 'F' : '-');   /* float          */
        pc((misa & (1u << 20)) ? 'U' : '-');   /* user mode      */
        pc(']');
        delay();
    }
    return 0;
}