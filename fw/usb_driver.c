#include "usb_driver.h"

/* USB PID definitions (byte = (~pid << 4) | pid) */
#define PID_OUT   0xE1u
#define PID_IN    0x69u
#define PID_SETUP 0x2Du
#define PID_DATA0 0xC3u
#define PID_DATA1 0x4Bu
#define PID_ACK   0xD2u
#define PID_NAK   0x5Au

static const uint8_t dev_desc[18] = {
    18, 0x01, 0x10, 0x01, /* bLength, bDescriptorType=DEVICE, bcdUSB=1.10 */
    0x02, 0x00, 0x00, 64, /* CDC Class, bMaxPacketSize0=64 */
    0x09, 0x12, 0x01, 0x00, /* idVendor=0x1209, idProduct=0x0001 */
    0x00, 0x01, 0x00, 0x00, 0x00, 1
};

static const uint8_t cfg_desc[9] = {
    9, 0x02, 9, 0x00, 1, 1, 0, 0x80, 50
};

static uint8_t  pending_addr = 0;
static uint8_t  last_token_pid = 0;
static uint8_t  in_reply_buf[68];
static uint16_t in_reply_len = 0;
static uint8_t  data1_toggle = 1;

static uint16_t usb_crc16(const uint8_t *data, uint16_t len) {
    uint16_t crc = 0xFFFFu;
    for (uint16_t i = 0; i < len; i++) {
        crc ^= data[i];
        for (int b = 0; b < 8; b++) {
            crc = (crc & 1u) ? ((crc >> 1) ^ 0xA001u) : (crc >> 1);
        }
    }
    return (uint16_t)(~crc);
}

static void usb_send_packet(const uint8_t *pkt, uint8_t len) {
    while (USB_STATUS & 0x1u) {}
    uint8_t words = (uint8_t)((len + 3u) >> 2);
    for (uint8_t i = 0; i < words; i++) {
        uint32_t w = 0;
        for (uint8_t b = 0; b < 4; b++) {
            uint8_t idx = (uint8_t)(i * 4u + b);
            if (idx < len) {
                w |= ((uint32_t)pkt[idx]) << (b * 8u);
            }
        }
        USB_BUF_WORD(i) = w;
    }
    USB_TX_LEN = len;
    USB_CTRL   = 0x5u; /* pullup_en=1, tx_start=1 */
}

static void usb_send_pid(uint8_t pid) {
    usb_send_packet(&pid, 1u);
}

static void usb_prepare_in_data(const uint8_t *payload, uint16_t len) {
    if (len > 64u) len = 64u;
    in_reply_buf[0] = data1_toggle ? PID_DATA1 : PID_DATA0;
    for (uint16_t i = 0; i < len; i++) {
        in_reply_buf[1u + i] = payload[i];
    }
    uint16_t crc = usb_crc16(payload, len);
    in_reply_buf[1u + len] = (uint8_t)(crc & 0xFFu);
    in_reply_buf[2u + len] = (uint8_t)(crc >> 8);
    in_reply_len = (uint16_t)(3u + len);
}

void usb_init(void) {
    USB_DEV_ADDR = 0u;
    USB_CTRL     = 0x4u; /* pullup_en=1 */
}

void usb_poll(void) {
    if (!(USB_STATUS & 0x2u)) {
        return;
    }

    uint8_t rx_len = (uint8_t)(USB_RX_LEN & 0xFFu);
    static uint8_t rx_pkt[256];
    uint8_t words = (uint8_t)((rx_len + 3u) >> 2);
    for (uint8_t i = 0; i < words; i++) {
        uint32_t w = USB_BUF_WORD(i);
        rx_pkt[i * 4u + 0u] = (uint8_t)(w & 0xFFu);
        rx_pkt[i * 4u + 1u] = (uint8_t)((w >> 8) & 0xFFu);
        rx_pkt[i * 4u + 2u] = (uint8_t)((w >> 16) & 0xFFu);
        rx_pkt[i * 4u + 3u] = (uint8_t)((w >> 24) & 0xFFu);
    }
    USB_CTRL = 0x6u; /* pullup_en=1, rx_ack=1 */

    if (rx_len == 0) return;

    uint8_t pid = rx_pkt[0];
    if (pid == PID_SETUP || pid == PID_OUT) {
        last_token_pid = pid;
    } else if (pid == PID_IN) {
        uint8_t addr = (uint8_t)(rx_pkt[1] & 0x7Fu);
        if (addr == (uint8_t)(USB_DEV_ADDR & 0x7Fu)) {
            if (in_reply_len > 0) {
                usb_send_packet(in_reply_buf, (uint8_t)in_reply_len);
                in_reply_len = 0;
                if (pending_addr) {
                    USB_DEV_ADDR = pending_addr;
                    pending_addr = 0;
                }
            } else {
                usb_send_pid(PID_NAK);
            }
        }
    } else if ((pid == PID_DATA0 || pid == PID_DATA1) && rx_len >= 11u && last_token_pid == PID_SETUP) {
        usb_send_pid(PID_ACK);
        uint8_t bRequest = rx_pkt[2];
        uint16_t wValue  = (uint16_t)(rx_pkt[3] | ((uint16_t)rx_pkt[4] << 8));
        uint16_t wLength = (uint16_t)(rx_pkt[7] | ((uint16_t)rx_pkt[8] << 8));
        data1_toggle = 1;

        if (bRequest == 0x05u) { /* SET_ADDRESS */
            pending_addr = (uint8_t)(wValue & 0x7Fu);
            usb_prepare_in_data(0, 0);
        } else if (bRequest == 0x06u) { /* GET_DESCRIPTOR */
            uint8_t desc_type = (uint8_t)(wValue >> 8);
            if (desc_type == 0x01u) {
                usb_prepare_in_data(dev_desc, wLength < 18u ? wLength : 18u);
            } else if (desc_type == 0x02u) {
                usb_prepare_in_data(cfg_desc, wLength < 9u ? wLength : 9u);
            }
        } else if (bRequest == 0x09u) { /* SET_CONFIGURATION */
            usb_prepare_in_data(0, 0);
        }
        last_token_pid = 0;
    } else if ((pid == PID_DATA0 || pid == PID_DATA1) && last_token_pid == PID_OUT) {
        usb_send_pid(PID_ACK);
        last_token_pid = 0;
    }
}
