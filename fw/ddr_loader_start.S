    .section .text.start
    .globl _start
_start:
    li   sp, 0x7F800000        # stack, above the loader
    call loader_main
1:  j    1b                     # loader_main should never return