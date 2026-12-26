#include <stdint.h>
#include "include/ml_ddr3_dma.h"

#define UART_TX_DATA (*((volatile uint32_t *)0x50000100u))
#define UART_STATUS  (*((volatile uint32_t *)0x50000104u))

static void uart_putc(char c)
{
    while (UART_STATUS & 1u) {
        // Wait for the transmitter to become available.
    }
    UART_TX_DATA = (uint8_t)c;
}

static void uart_print(const char *text)
{
    while (*text != '\0') {
        uart_putc(*text++);
    }
}

static void uart_print_hex32(uint32_t value)
{
    static const char hex[] = "0123456789ABCDEF";

    for (int shift = 28; shift >= 0; shift -= 4) {
        uart_putc(hex[(value >> shift) & 0xFu]);
    }
}

int main(void)
{
    volatile uint32_t *ddr = (volatile uint32_t *)ML_DDR3_BASE;
    volatile uint32_t *result =
        (volatile uint32_t *)ML_DDR3_MATRIX_C_BASE;

    uart_print("\r\nDDR3 4x4 matrix DMA test\r\n");

    // Two packed 4x4 INT8 matrices:
    // A contains sixteen Q4.4 values of 1.0 (0x10).
    // B contains sixteen Q4.4 values of 2.0 (0x20).
    // Four 32-bit writes fill one 128-bit DDR3 line per matrix.
    for (int i = 0; i < 4; ++i) {
        ddr[i]     = 0x10101010u;
        ddr[4 + i] = 0x20202020u;
    }

    uart_print("Starting DDR3 DMA...\r\n");

    int rc = ml_ddr3_dma_run(
        ML_DDR3_MATRIX_A_BASE,
        ML_DDR3_MATRIX_B_BASE,
        ML_DDR3_MATRIX_C_BASE,
        2000000u
    );

    if (rc == -1) {
        uart_print("DMA timeout\r\n");
    } else if (rc == -2) {
        uart_print("DMA or DDR3 address error\r\n");
    } else {
        uart_print("DMA complete. Results (hex):\r\n");
        for (int i = 0; i < 16; ++i) {
            uart_print_hex32(result[i]);
            uart_putc((i & 3) == 3 ? '\r' : ' ');
            if ((i & 3) == 3)
                uart_putc('\n');
        }
        uart_print("DMA cycles: ");
        uart_print_hex32(ML_DDR3_DMA_CYCLES);
        uart_print("\r\n");
    }

    while (1) {
        // Keep the bare-metal application alive for UART inspection.
    }

    return 0;
}
