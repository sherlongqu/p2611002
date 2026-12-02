/*
 * Bare-metal DDR3 streaming loader for the XC7K325T LiteX SoC.
 *
 * The BIOS serial boot costs a round trip per frame and stalls past ~1.2 MB,
 * while the raw JTAG link sustains 36 KiB/s. This loader skips the protocol:
 * it is uploaded once (a few KB), then the host simply streams bytes that are
 * written straight into DDR3.
 *
 * Wire format, little endian:
 *     u32 magic 0x4C443352 ("2DRL")
 *     u32 length
 *     u32 load address
 *     u32 expected crc32 of the payload (0 = skip the check)
 *     payload
 *
 * Runs at 0x7F000000 so the payload can go to 0x40000000 without overwriting it.
 */

typedef unsigned int u32;
typedef unsigned char u8;

#define UART_RXTX   (*(volatile u32 *)0xF0001000)
#define UART_TXFULL (*(volatile u32 *)0xF0001004)
#define UART_RXEMPTY (*(volatile u32 *)0xF0001008)
#define UART_EV_ENABLE (*(volatile u32 *)0xF0001014)
#define UART_EV_PENDING (*(volatile u32 *)0xF0001010)

static u32 crc_table[16];

static void putc_raw(char c)
{
    /* Silent by design: the host must not have to drain our output while it is
       streaming, and a print blocked on a full transmit FIFO would stop us from
       consuming the stream. */
    (void)c;
}

static void puts_raw(const char *s)
{
    while (*s)
        putc_raw(*s++);
}

static void put_hex(u32 v)
{
    const char *d = "0123456789abcdef";
    int i;
    puts_raw("0x");
    for (i = 28; i >= 0; i -= 4)
        putc_raw(d[(v >> i) & 0xF]);
}

static u8 getc_raw(void)
{
    while (UART_RXEMPTY & 1)
        ;
    return (u8)(UART_RXTX & 0xFF);
}

static u32 get_u32(void)
{
    u32 v = 0;
    int i;
    for (i = 0; i < 4; i++)
        v |= ((u32)getc_raw()) << (8 * i);
    return v;
}

static void crc_init(void)
{
    u32 i, j, c;
    for (i = 0; i < 16; i++) {
        c = i;
        for (j = 0; j < 4; j++)
            c = (c >> 1) ^ (0xEDB88320u & (0u - (c & 1u)));
        crc_table[i] = c;
    }
}

static u32 crc32_byte(u32 crc, u8 b)
{
    return (crc >> 8) ^ crc_table[(crc ^ b) & 0xF];
}

int loader_main(void)
{
    u32 magic, length, addr, want_crc, crc = 0xFFFFFFFFu;
    u32 i;
    volatile u8 *dst;

    /* The BIOS leaves the UART receive interrupt enabled and its trap vector
       installed; taking an interrupt per byte derails this loader, so turn
       interrupts off and mask the UART event before touching the stream. */
    __asm__ volatile ("csrci mstatus, 8" ::: "memory");
    UART_EV_ENABLE = 0;
    UART_EV_PENDING = 1;

    crc_init();
    puts_raw("LOADER: alive\n");

    /* Scan for the magic instead of assuming it is the first thing in the
       stream: the console can still hold bytes typed before the jump. */
    magic = 0;
    for (;;) {
        u8 b = getc_raw();
        magic = (magic >> 8) | ((u32)b << 24);
        if (magic == 0x4C443352u)
            break;
    }
    puts_raw("LOADER: synced\n");
    length = get_u32();
    addr   = get_u32();
    want_crc = get_u32();

    puts_raw("LOADER: ");
    put_hex(length);
    puts_raw(" bytes -> ");
    put_hex(addr);
    puts_raw("\n");

    dst = (volatile u8 *)addr;
    for (i = 0; i < length; i++) {
        u8 b = getc_raw();
        dst[i] = b;
        crc = crc32_byte(crc, b);
    }
    crc ^= 0xFFFFFFFFu;

    if (want_crc && crc != want_crc) {
        puts_raw("LOADER: crc mismatch ");
        put_hex(crc);
        puts_raw(" != ");
        put_hex(want_crc);
        puts_raw("\n");
        return 1;
    }
    puts_raw("LOADER: ok, jumping to ");
    put_hex(addr);
    puts_raw("\n");

    ((void (*)(void))addr)();
    return 0;
}
