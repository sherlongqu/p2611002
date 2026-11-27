#include "eth_driver.h"

static uint16_t read_be16(const uint8_t *p) {
    return (uint16_t)(((uint16_t)p[0] << 8) | p[1]);
}

static void write_be16(uint8_t *p, uint16_t v) {
    p[0] = (uint8_t)(v >> 8);
    p[1] = (uint8_t)(v & 0xFFu);
}

static uint16_t ip_checksum(const uint8_t *buf, uint16_t len) {
    uint32_t sum = 0;
    for (uint16_t i = 0; i + 1 < len; i += 2) {
        sum += read_be16(&buf[i]);
    }
    if (len & 1u) {
        sum += (uint32_t)buf[len - 1] << 8;
    }
    while (sum >> 16) {
        sum = (sum & 0xFFFFu) + (sum >> 16);
    }
    return (uint16_t)(~sum);
}

uint16_t eth_mdio_read(uint8_t phy_addr, uint8_t reg_addr) {
    while (ETH_MDIO_CTRL & (1u << 31)) {}
    ETH_MDIO_CTRL = ((uint32_t)reg_addr & 0x1Fu)
                  | (((uint32_t)phy_addr & 0x1Fu) << 5)
                  | (1u << 10)  /* read */
                  | (1u << 11); /* start */
    while (ETH_MDIO_CTRL & (1u << 31)) {}
    return (uint16_t)(ETH_MDIO_DATA & 0xFFFFu);
}

void eth_mdio_write(uint8_t phy_addr, uint8_t reg_addr, uint16_t val) {
    while (ETH_MDIO_CTRL & (1u << 31)) {}
    ETH_MDIO_DATA = val;
    ETH_MDIO_CTRL = ((uint32_t)reg_addr & 0x1Fu)
                  | (((uint32_t)phy_addr & 0x1Fu) << 5)
                  | (0u << 10)  /* write */
                  | (1u << 11); /* start */
    while (ETH_MDIO_CTRL & (1u << 31)) {}
}

void eth_init(uint8_t phy_addr) {
    ETH_CTRL = 0x0u; /* assert PHY reset */
    for (volatile uint32_t i = 0; i < 50000u; i++) {}
    ETH_CTRL = 0x4u; /* release PHY reset */
    for (volatile uint32_t i = 0; i < 50000u; i++) {}
    /* Soft-reset PHY via BMCR (reg 0) */
    eth_mdio_write(phy_addr, 0u, 0x9140u);
}

int eth_send_frame(const uint8_t *frame, uint16_t len) {
    if (len == 0 || len > 1514) {
        return -1;
    }
    while (ETH_STATUS & 0x1u) {}

    uint16_t words = (len + 3u) >> 2;
    for (uint16_t i = 0; i < words; i++) {
        uint32_t w = 0;
        for (uint16_t b = 0; b < 4; b++) {
            uint16_t idx = (uint16_t)(i * 4u + b);
            if (idx < len) {
                w |= ((uint32_t)frame[idx]) << (b * 8u);
            }
        }
        ETH_BUF_WORD(i) = w;
    }

    ETH_TX_LEN = len;
    ETH_CTRL   = 0x5u; /* phy_rst_n=1, tx_start=1 */
    return 0;
}

int eth_poll_and_reply(const uint8_t mac[6], const uint8_t ip[4]) {
    uint32_t st = ETH_STATUS;
    if (!(st & 0x2u)) {
        return 0;
    }
    if (st & 0x4u) {
        ETH_CTRL = 0x6u; /* rx_ack=1, phy_rst_n=1 */
        return -1;
    }

    uint16_t rx_len = (uint16_t)(ETH_RX_LEN & 0x7FFu);
    if (rx_len > 1518u) {
        rx_len = 1518u;
    }

    static uint8_t pkt[1520];
    uint16_t words = (rx_len + 3u) >> 2;
    for (uint16_t i = 0; i < words; i++) {
        uint32_t w = ETH_BUF_WORD(i);
        pkt[i * 4u + 0u] = (uint8_t)(w & 0xFFu);
        pkt[i * 4u + 1u] = (uint8_t)((w >> 8) & 0xFFu);
        pkt[i * 4u + 2u] = (uint8_t)((w >> 16) & 0xFFu);
        pkt[i * 4u + 3u] = (uint8_t)((w >> 24) & 0xFFu);
    }
    ETH_CTRL = 0x6u; /* rx_ack=1, phy_rst_n=1 */

    if (rx_len < 42u) {
        return 1;
    }

    uint16_t ethertype = read_be16(&pkt[12]);

    /* ARP Request -> ARP Reply */
    if (ethertype == 0x0806u && read_be16(&pkt[20]) == 0x0001u) {
        if (pkt[38] == ip[0] && pkt[39] == ip[1] && pkt[40] == ip[2] && pkt[41] == ip[3]) {
            for (int i = 0; i < 6; i++) {
                pkt[i]      = pkt[6 + i]; /* dst MAC */
                pkt[6 + i]  = mac[i];     /* src MAC */
                pkt[32 + i] = pkt[22 + i];
                pkt[22 + i] = mac[i];
            }
            write_be16(&pkt[20], 0x0002u); /* ARP reply */
            for (int i = 0; i < 4; i++) {
                pkt[38 + i] = pkt[28 + i];
                pkt[28 + i] = ip[i];
            }
            eth_send_frame(pkt, 42u);
        }
    }
    /* IPv4 ICMP Echo Request -> Echo Reply */
    else if (ethertype == 0x0800u && pkt[23] == 1u && pkt[34] == 8u) {
        if (pkt[30] == ip[0] && pkt[31] == ip[1] && pkt[32] == ip[2] && pkt[33] == ip[3]) {
            uint16_t ip_tot_len = read_be16(&pkt[16]);
            if (14u + ip_tot_len <= rx_len && ip_tot_len >= 28u) {
                for (int i = 0; i < 6; i++) {
                    pkt[i]     = pkt[6 + i];
                    pkt[6 + i] = mac[i];
                }
                for (int i = 0; i < 4; i++) {
                    pkt[30 + i] = pkt[26 + i];
                    pkt[26 + i] = ip[i];
                }
                pkt[34] = 0u; /* Echo Reply */
                write_be16(&pkt[24], 0u);
                write_be16(&pkt[24], ip_checksum(&pkt[14], 20u));
                write_be16(&pkt[36], 0u);
                write_be16(&pkt[36], ip_checksum(&pkt[34], (uint16_t)(ip_tot_len - 20u)));
                eth_send_frame(pkt, (uint16_t)(14u + ip_tot_len));
            }
        }
    }

    return 1;
}
