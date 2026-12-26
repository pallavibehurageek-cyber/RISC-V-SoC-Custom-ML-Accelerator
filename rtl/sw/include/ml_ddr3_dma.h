// ml_ddr3_dma.h - driver for the fixed-size 4x4 DDR3 matrix DMA.
//
// The DMA reads two packed 4x4 INT8 matrices from DDR3, loads the active APB
// 4x4 Q4.4 MAC accelerator, waits for completion, then writes sixteen INT32
// results to DDR3.
//
// The three DDR3 buffer bases must be 16-byte aligned and inside the
// 0x1000_0000 .. 0x1FFF_FFFF external memory window.

#ifndef ML_DDR3_DMA_H
#define ML_DDR3_DMA_H

#include <stdint.h>

#define ML_DDR3_DMA_BASE       0x50000200u
#define ML_DDR3_DMA_CTRL       (*(volatile uint32_t *)(ML_DDR3_DMA_BASE + 0x00u))
#define ML_DDR3_DMA_STATUS     (*(volatile uint32_t *)(ML_DDR3_DMA_BASE + 0x04u))
#define ML_DDR3_DMA_SRC_A      (*(volatile uint32_t *)(ML_DDR3_DMA_BASE + 0x08u))
#define ML_DDR3_DMA_SRC_B      (*(volatile uint32_t *)(ML_DDR3_DMA_BASE + 0x0Cu))
#define ML_DDR3_DMA_DST_C      (*(volatile uint32_t *)(ML_DDR3_DMA_BASE + 0x10u))
#define ML_DDR3_DMA_CYCLES     (*(volatile uint32_t *)(ML_DDR3_DMA_BASE + 0x14u))

#define ML_DDR3_DMA_START      (1u << 0)
#define ML_DDR3_DMA_BUSY       (1u << 0)
#define ML_DDR3_DMA_DONE       (1u << 1)
#define ML_DDR3_DMA_ERROR      (1u << 2)

#define ML_DDR3_BASE           0x10000000u
#define ML_DDR3_MATRIX_A_BASE  (ML_DDR3_BASE + 0x00u)
#define ML_DDR3_MATRIX_B_BASE  (ML_DDR3_BASE + 0x10u)
#define ML_DDR3_MATRIX_C_BASE  (ML_DDR3_BASE + 0x20u)

// Returns 0 on success, -1 on timeout, or -2 on a DMA/AXI address error.
static inline int ml_ddr3_dma_run(uint32_t src_a,
                                  uint32_t src_b,
                                  uint32_t dst_c,
                                  uint32_t timeout_cycles)
{
    uint32_t status;

    ML_DDR3_DMA_SRC_A = src_a;
    ML_DDR3_DMA_SRC_B = src_b;
    ML_DDR3_DMA_DST_C = dst_c;

    // Start is a write-one command. The hardware clears BUSY when writeback
    // has completed and leaves DONE set until the next operation.
    ML_DDR3_DMA_CTRL = ML_DDR3_DMA_START;

    while (timeout_cycles != 0u) {
        status = ML_DDR3_DMA_STATUS;
        if ((status & ML_DDR3_DMA_BUSY) == 0u)
            break;
        --timeout_cycles;
    }

    status = ML_DDR3_DMA_STATUS;
    if ((status & ML_DDR3_DMA_BUSY) != 0u)
        return -1;
    if (((status & ML_DDR3_DMA_DONE) == 0u) ||
        ((status & ML_DDR3_DMA_ERROR) != 0u))
        return -2;

    return 0;
}

#endif
