#ifndef ETH_DRIVER_H
#define ETH_DRIVER_H

#include <stdint.h>

#define ETH_BASE       0x10001000u
#define ETH_CTRL       (*(volatile uint32_t *)(ETH_BASE + 0x000u))
#define ETH_STATUS     (*(volatile uint32_t *)(ETH_BASE + 0x004u))
#define ETH_TX_LEN     (*(volatile uint32_t *)(ETH_BASE + 0x008u))
#define ETH_RX_LEN     (*(volatile uint32_t *)(ETH_BASE + 0x00Cu))
#define ETH_MDIO_CTRL  (*(volatile uint32_t *)(ETH_BASE + 0x010u))
#define ETH_MDIO_DATA  (*(volatile uint32_t *)(ETH_BASE + 0x014u))
#define ETH_BUF_WORD(i) (*(volatile uint32_t *)(ETH_BASE + 0x800u + ((uint32_t)(i) << 2)))

void     eth_init(uint8_t phy_addr);
uint16_t eth_mdio_read(uint8_t phy_addr, uint8_t reg_addr);
void     eth_mdio_write(uint8_t phy_addr, uint8_t reg_addr, uint16_t val);
int      eth_send_frame(const uint8_t *frame, uint16_t len);
int      eth_poll_and_reply(const uint8_t mac[6], const uint8_t ip[4]);

#endif
