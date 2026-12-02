typedef unsigned int u32;
#define RXTX   (*(volatile u32 *)0xF0001000)
#define TXFULL (*(volatile u32 *)0xF0001004)

static void pc(char c) { while (TXFULL & 1) ; RXTX = (u32)(unsigned char)c; }
static void ph(u32 v)
{
    const char *d = "0123456789abcdef";
    int i;
    for (i = 28; i >= 0; i -= 4) pc(d[(v >> i) & 0xF]);
}
static void delay(void) { for (volatile int i = 0; i < 2000000; i++) ; }

int main(void)
{
    __asm__ volatile ("csrci mstatus, 8" ::: "memory");
    for (;;) {
        u32 misa = 0, mstatus = 0, mhartid = 0;
        __asm__ volatile ("csrr %0, misa"    : "=r"(misa));
        __asm__ volatile ("csrr %0, mstatus" : "=r"(mstatus));
        __asm__ volatile ("csrr %0, mhartid" : "=r"(mhartid));
        pc('|'); pc('m'); pc('i'); pc('s'); pc('a'); pc('='); ph(misa);
        pc(' '); pc('m'); pc('s'); pc('t'); pc('='); ph(mstatus);
        pc(' '); pc('h'); pc('i'); pc('d'); pc('='); ph(mhartid);
        pc(' '); pc('S'); pc((misa & (1u << 18)) ? 'Y' : 'N');
        pc('|'); pc('\n');
        delay();
    }
    return 0;
}