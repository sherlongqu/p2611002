#ifndef USB_DRIVER_H
#define USB_DRIVER_H

#include <stdint.h>

#define USB_BASE        0x10002000u
#define USB_CTRL        (*(volatile uint32_t *)(USB_BASE + 0x000u))
#define USB_STATUS      (*(volatile uint32_t *)(USB_BASE + 0x004u))
#define USB_TX_LEN      (*(volatile uint32_t *)(USB_BASE + 0x008u))
#define USB_RX_LEN      (*(volatile uint32_t *)(USB_BASE + 0x00Cu))
#define USB_DEV_ADDR    (*(volatile uint32_t *)(USB_BASE + 0x010u))
#define USB_BUF_WORD(i) (*(volatile uint32_t *)(USB_BASE + 0x800u + ((uint32_t)(i) << 2)))

void usb_init(void);
void usb_poll(void);

#endif
