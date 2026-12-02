typedef unsigned int u32;
#define RXTX   (*(volatile u32 *)0xF0001000)
#define TXFULL (*(volatile u32 *)0xF0001004)

static void putc_(char c) { while (TXFULL & 1) ; RXTX = (u32)(unsigned char)c; }

int main(void)
{
    __asm__ volatile ("csrci mstatus, 8" ::: "memory");

    /* Does the hart implement PMP? OpenSBI configures it at boot. */
    u32 a0 = 0, a1 = 0;
    __asm__ volatile ("csrw pmpaddr0, %0" :: "r"(0x12345678u) : "memory");
    __asm__ volatile ("csrr %0, pmpaddr0" : "=r"(a0));
    __asm__ volatile ("csrw pmpcfg0, %0" :: "r"(0u) : "memory");
    __asm__ volatile ("csrr %0, pmpcfg0" : "=r"(a1));

    if (a0 == 0x12345678u) {
        putc_('P'); putc_('M'); putc_('P'); putc_(' '); putc_('O'); putc_('K'); putc_('\n');
    } else {
        putc_('N'); putc_('O'); putc_(' '); putc_('P'); putc_('M'); putc_('P'); putc_('\n');
    }
    for (;;) { putc_('.'); }
    return 0;
}