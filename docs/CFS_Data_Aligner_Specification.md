# Hardware Specification: CFS Data Aligner & Verification Architecture

## 1. Overview & Motivation

In high-throughput data processing subsystems (e.g., networking, video processing, DMA engines, and cryptographic accelerators), streaming data often arrives in arbitrary chunk sizes, unaligned byte boundaries, or with variable packet offsets.

The **CFS Data Aligner** is a high-performance hardware block designed to:
1. Accept streaming data packets across an **MD (Metadata/Media Data)** protocol interface with variable byte offsets and sizes.
2. Buffer unaligned data in synchronous FIFOs.
3. Slice, re-align, and pack continuous valid bytes according to runtime configuration programmed via an **AMBA 3 APB** slave interface.
4. Stream out aligned data packets with precise offset and size formatting downstream.
5. Track dropped packets and system level FIFO occupancy metrics, raising configurable hardware interrupts on critical boundary conditions.

---

## 2. Top-Level Hardware Block Diagram

```mermaid
graph LR
    subgraph Control Plane [Control Plane - APB Interface]
        APB_M[APB Master] -->|paddr, pwrite, psel, penable, pwdata| REGS[cfs_regs\nRegister Block]
        REGS -->|prdata, pready, pslverr| APB_M
        REGS -->|irq| CPU[Host CPU / PIC]
    end

    subgraph Data Plane [Data Plane - Streaming Interfaces]
        RX_SRC[Data Producer] -->|md_rx_valid, md_rx_data, md_rx_offset, md_rx_size| RX_CTRL[cfs_rx_ctrl\nRX Controller]
        RX_CTRL -->|md_rx_ready, md_rx_err| RX_SRC

        RX_CTRL -->|push_data| RX_FIFO[(cfs_synch_fifo\nRX FIFO)]
        RX_FIFO -->|pop_data| ALGN_CORE[cfs_ctrl\nAlignment Engine]

        REGS -.->|ctrl_offset, ctrl_size, ctrl_clr| ALGN_CORE

        ALGN_CORE -->|push_data| TX_FIFO[(cfs_synch_fifo\nTX FIFO)]
        TX_FIFO -->|pop_data| TX_CTRL[cfs_tx_ctrl\nTX Controller]

        TX_CTRL -->|md_tx_valid, md_tx_data, md_tx_offset, md_tx_size| TX_DST[Data Consumer]
        TX_DST -->|md_tx_ready, md_tx_err| TX_CTRL
    end
```

---

## 3. Parameterization

The module is fully parameterizable across synthesis and simulation:

| Parameter | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `ALGN_DATA_WIDTH` | Integer | `32` | Width of the streaming data bus in bits (must be a multiple of 8, e.g. 8, 16, 32, 64, 128). |
| `FIFO_DEPTH` | Integer | `8` | Storage depth of internal RX and TX synchronous FIFOs. |
| `APB_ADDR_WIDTH` | Integer | `16` | Address bus width for APB control interface. |
| `APB_DATA_WIDTH` | Integer | `32` | Data bus width for APB control interface. |
| `STATUS_CNT_DROP_WIDTH` | Integer | `8` | Bit width of dropped packet counter (saturates at $2^{8}-1 = 255$). |
| `STATUS_RX_LVL_WIDTH` | Integer | `4` | Bit width for reporting RX FIFO fill level ($clog2(FIFO\_DEPTH)+1$). |
| `STATUS_TX_LVL_WIDTH` | Integer | `4` | Bit width for reporting TX FIFO fill level ($clog2(FIFO\_DEPTH)+1$). |

---

## 4. Signal Interfaces

### 4.1 System Signals
* `clk` (Input): Master system clock (100 MHz nominal).
* `reset_n` (Input): Active-low asynchronous/synchronous system reset.

### 4.2 APB Control Interface (AMBA 3 APB)
| Signal | Direction | Width | Description |
| :--- | :--- | :--- | :--- |
| `paddr` | Input | `[15:0]` | APB byte address. |
| `psel` | Input | `1` | APB peripheral select. |
| `penable` | Input | `1` | APB strobe / enable phase. |
| `pwrite` | Input | `1` | 1 = Write access, 0 = Read access. |
| `pwdata` | Input | `[31:0]` | Write data bus. |
| `pready` | Output | `1` | Slave ready indicator (active high). |
| `prdata` | Output | `[31:0]` | Read data bus. |
| `pslverr` | Output | `1` | Slave error flag (asserted on illegal access). |

### 4.3 MD RX Streaming Interface (Input)
| Signal | Direction | Width | Description |
| :--- | :--- | :--- | :--- |
| `md_rx_valid` | Input | `1` | Asserted when valid data is presented by producer. |
| `md_rx_data` | Input | `[ALGN_DATA_WIDTH-1:0]` | Input data chunk. |
| `md_rx_offset` | Input | `[$clog2(ALGN_DATA_WIDTH/8)-1:0]` | Byte offset of first valid byte within `md_rx_data`. |
| `md_rx_size` | Input | `[$clog2(ALGN_DATA_WIDTH/8):0]` | Number of contiguous valid bytes in `md_rx_data`. |
| `md_rx_ready` | Output | `1` | Handshake signal indicating DUT can accept data. |
| `md_rx_err` | Output | `1` | Error notification back to producer (e.g. FIFO overflow / drop). |

### 4.4 MD TX Streaming Interface (Output)
| Signal | Direction | Width | Description |
| :--- | :--- | :--- | :--- |
| `md_tx_valid` | Output | `1` | Asserted when valid aligned data is ready for consumer. |
| `md_tx_data` | Output | `[ALGN_DATA_WIDTH-1:0]` | Aligned output data chunk. |
| `md_tx_offset` | Output | `[$clog2(ALGN_DATA_WIDTH/8)-1:0]` | Byte offset of aligned output. Matches `CTRL.OFFSET`. |
| `md_tx_size` | Output | `[$clog2(ALGN_DATA_WIDTH/8):0]` | Number of valid bytes. Matches `CTRL.SIZE`. |
| `md_tx_ready` | Input | `1` | Consumer ready indicator for backpressure flow control. |
| `md_tx_err` | Input | `1` | Downstream error signal. |

### 4.5 Interrupt Interface
* `irq` (Output): Active-high level interrupt signal generated on enabled status events.

---

## 5. Register Memory Map & Bit-Field Definitions

The register block is located at standard word-aligned offsets. Unaligned access or accessing unmapped addresses triggers `pslverr = 1`.

```text
+-----------------------+-----------------------------------------------+
| Address Offset        | Register Name                                 |
+-----------------------+-----------------------------------------------+
| 0x0000                | CTRL   - Alignment Control Register           |
| 0x000C                | STATUS - Operational Status Register          |
| 0x00F0                | IRQEN  - Interrupt Enable Register            |
| 0x00F4                | IRQ    - Interrupt Status & Clear Register    |
+-----------------------+-----------------------------------------------+
```

### 5.1 CTRL Register (Offset: `0x0000`, Reset: `0x0000_0001`, R/W)

| Bits | Field | Type | Reset | Description |
| :--- | :--- | :--- | :--- | :--- |
| `[3:0]` | `SIZE` | R/W | `0x1` | Target output chunk size in bytes (1 to `ALGN_DATA_WIDTH/8`). |
| `[7:4]` | `RESERVED` | RO | `0x0` | Read as 0. |
| `[11:8]` | `OFFSET` | R/W | `0x0` | Target output byte offset (0 to `ALGN_DATA_WIDTH/8 - 1`). |
| `[15:12]` | `RESERVED` | RO | `0x0` | Read as 0. |
| `[16]` | `CLR` | WO | `0x0` | Write 1 to clear the dropped packets counter (`STATUS.CNT_DROP`). Auto-clears. |
| `[31:17]` | `RESERVED` | RO | `0x0` | Read as 0. |

> [!IMPORTANT]
> **CTRL Legal Configuration Constraints**:
> A write to `CTRL` will be **rejected** with `pslverr = 1` and 1 wait state if any of the following rules are violated:
> 1. $\text{SIZE} > 0$ (Size cannot be zero).
> 2. $((\text{ALGN\_DATA\_WIDTH}/8) + \text{OFFSET}) \pmod{\text{SIZE}} == 0$ (Offset + Data Width must be divisible by Size).
> 3. $\text{OFFSET} + \text{SIZE} \le (\text{ALGN\_DATA\_WIDTH}/8)$ (Offset + Size cannot exceed bus byte capacity).

### 5.2 STATUS Register (Offset: `0x000C`, Reset: `0x0000_0000`, RO)

| Bits | Field | Type | Reset | Description |
| :--- | :--- | :--- | :--- | :--- |
| `[7:0]` | `CNT_DROP` | RO | `0x0` | Number of dropped RX packets. Saturates at `0xFF`. Cleared by writing 1 to `CTRL.CLR`. |
| `[11:8]` | `RX_LVL` | RO | `0x0` | Current fill level of the RX FIFO (0 to `FIFO_DEPTH`). |
| `[15:12]` | `RESERVED` | RO | `0x0` | Read as 0. |
| `[19:16]` | `TX_LVL` | RO | `0x0` | Current fill level of the TX FIFO (0 to `FIFO_DEPTH`). |
| `[31:20]` | `RESERVED` | RO | `0x0` | Read as 0. |

*Any write attempt to `STATUS` results in `pslverr = 1`.*

### 5.3 IRQEN Register (Offset: `0x00F0`, Reset: `0x0000_0000`, R/W)

| Bits | Field | Type | Reset | Description |
| :--- | :--- | :--- | :--- | :--- |
| `[0]` | `RX_FIFO_EMPTY` | R/W | `0` | Enable interrupt when RX FIFO transitions to Empty. |
| `[1]` | `RX_FIFO_FULL` | R/W | `0` | Enable interrupt when RX FIFO transitions to Full. |
| `[2]` | `TX_FIFO_EMPTY` | R/W | `0` | Enable interrupt when TX FIFO transitions to Empty. |
| `[3]` | `TX_FIFO_FULL` | R/W | `0` | Enable interrupt when TX FIFO transitions to Full. |
| `[4]` | `MAX_DROP` | R/W | `0` | Enable interrupt when `STATUS.CNT_DROP` reaches 255 (0xFF). |
| `[31:5]` | `RESERVED` | RO | `0` | Read as 0. |

### 5.4 IRQ Register (Offset: `0x00F4`, Reset: `0x0000_0000`, W1C / R)

| Bits | Field | Type | Reset | Description |
| :--- | :--- | :--- | :--- | :--- |
| `[0]` | `RX_FIFO_EMPTY` | W1C | `0` | Asserted when RX FIFO empty edge occurs. Write 1 to clear. |
| `[1]` | `RX_FIFO_FULL` | W1C | `0` | Asserted when RX FIFO full edge occurs. Write 1 to clear. |
| `[2]` | `TX_FIFO_EMPTY` | W1C | `0` | Asserted when TX FIFO empty edge occurs. Write 1 to clear. |
| `[3]` | `TX_FIFO_FULL` | W1C | `0` | Asserted when TX FIFO full edge occurs. Write 1 to clear. |
| `[4]` | `MAX_DROP` | W1C | `0` | Asserted when `CNT_DROP` reaches max (0xFF). Write 1 to clear. |
| `[31:5]` | `RESERVED` | RO | `0` | Read as 0. |

---

## 6. Core Alignment Algorithm & Slicing Logic

The alignment datapath operates as follows:
1. **Input Slicing**: When an unaligned packet is popped from `rx_fifo`, only bytes from index `unaligned_offset` to `unaligned_offset + unaligned_size - 1` are marked valid.
2. **Byte Assembly**: The core accumulates valid bytes into an internal assembly register.
3. **Aligned Emission**: Once `ctrl_size` contiguous bytes are collected, an aligned packet is constructed:
   $$\text{md\_tx\_data}[\text{ctrl\_offset} \times 8 + \text{ctrl\_size} \times 8 - 1 : \text{ctrl\_offset} \times 8] = \text{assembled\_bytes}$$
   with `md_tx_offset = ctrl_offset` and `md_tx_size = ctrl_size`.
4. **Backpressure**: If `tx_fifo` is full, the alignment engine stalls and halts popping from `rx_fifo`. If `rx_fifo` is full when new RX data arrives, incoming packets are dropped and `STATUS.CNT_DROP` is incremented.

---

## 7. UVM Verification Architecture

```mermaid
graph TD
    subgraph UVM_ENV [cfs_algn_env]
        subgraph VIP_APB [cfs_apb_agent]
            APB_DRV[cfs_apb_driver]
            APB_MON[cfs_apb_monitor]
            APB_SQCR[uvm_ext_sequencer]
            APB_COV[cfs_apb_coverage]
        end

        subgraph VIP_RX [cfs_md_agent_master (RX)]
            RX_DRV[cfs_md_driver_master]
            RX_MON[cfs_md_monitor]
            RX_SQCR[cfs_md_sequencer_master]
            RX_COV[cfs_md_coverage]
        end

        subgraph VIP_TX [cfs_md_agent_slave (TX)]
            TX_DRV[cfs_md_driver_slave]
            TX_MON[cfs_md_monitor]
            TX_SQCR[cfs_md_sequencer_slave]
            TX_COV[cfs_md_coverage]
        end

        subgraph RAL_BLOCK [UVM RAL Model & Predictor]
            RAL[cfs_algn_reg_block]
            PRED[cfs_algn_reg_predictor]
            ADAPT[cfs_apb_reg_adapter]
        end

        SCOREBOARD[cfs_algn_scoreboard]
        MODEL[cfs_algn_model]
        TOP_COV[cfs_algn_coverage]
    end

    APB_MON -->|apb_item_mon| ADAPT
    ADAPT --> PRED
    PRED --> RAL

    RX_MON -->|md_item_mon| MODEL
    TX_MON -->|md_item_mon| SCOREBOARD
    MODEL -->|expected_tx_item| SCOREBOARD
    APB_MON -->|apb_item_mon| MODEL
    TOP_COV -.-> SCOREBOARD
```

### 7.1 Scoreboard & Reference Model Details
* **Golden Reference Model (`cfs_algn_model`)**: Maintains software shadow FIFOs, tracks current `CTRL` settings, performs bit-accurate byte realignment and drop calculations, and sends predicted transactions to the scoreboard.
* **Scoreboard (`cfs_algn_scoreboard`)**: Compares every observed TX transaction on `md_tx_agent` against the reference model queue in FIFO order, checking `data`, `offset`, `size`, timing, and error flags.
* **Functional Coverage (`cfs_algn_coverage`)**:
  * Cross coverage of `CTRL.OFFSET` $\times$ `CTRL.SIZE`.
  * Cross coverage of input packet size $\times$ output packet size $\times$ offset.
  * FIFO empty/full threshold transitions.
  * Backpressure states and saturation of drop counter.
  * Error injection and recovery sequences.
