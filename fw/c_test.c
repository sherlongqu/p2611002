typedef unsigned int u32;
#define RXTX   (*(volatile u32 *)0xF0001000)
#define TXFULL (*(volatile u32 *)0xF0001004)
static void pc(char c) { while (TXFULL & 1) ; RXTX = (u32)(unsigned char)c; }
static void delay(void) { for (volatile int i = 0; i < 3000000; i++) ; }
int main(void)
{
    __asm__ volatile ("csrci mstatus, 8" ::: "memory");
    for (;;) { pc('C'); pc('O'); pc('K'); pc('\n'); delay(); }
    return 0;
}