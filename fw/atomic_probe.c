typedef unsigned int u32;
#define RXTX   (*(volatile u32 *)0xF0001000)
#define TXFULL (*(volatile u32 *)0xF0001004)

static void pc(char c) { while (TXFULL & 1) ; RXTX = (u32)(unsigned char)c; }

static u32 word = 0;

int main(void)
{
    __asm__ volatile ("csrci mstatus, 8" ::: "memory");
    pc('M');                       /* baseline: plain store works */

    /* atomics (A extension): OpenSBI's boot lottery uses amoadd.w */
    u32 old = 0;
    __asm__ volatile ("amoadd.w %0, %1, (%2)" : "=r"(old) : "r"(1), "r"(&word) : "memory");
    if (old == 1) pc('A'); else pc('a');

    /* LR/SC pair */
    u32 res = 0;
    __asm__ volatile ("1: lr.w %0, (%2)\n"
                      "   addi %0, %0, 1\n"
                      "   sc.w %1, %0, (%2)\n" : "=&r"(res), "=&r"(old) : "r"(&word) : "memory");
    pc(old == 0 ? 'S' : 's');

    /* misa read */
    u32 misa = 0;
    __asm__ volatile ("csrr %0, misa" : "=r"(misa));
    pc('I');
    (void)misa;
    for (;;) { pc('.'); }
    return 0;
}