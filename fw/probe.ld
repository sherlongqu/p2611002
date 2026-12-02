OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS { . = 0x40400000; .text : { *(.text.start) *(.text*) } .rodata : { *(.rodata*) } .data : { *(.data*) } .bss : { *(.bss*) } }
