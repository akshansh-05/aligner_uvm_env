# Aligner Datasheet – v1.0
**Author**: Cristian Slav (CFS Vision)

---

## Table of Contents
1. [Overview](#1-overview)
   - [1.1 Block Diagram](#11-block-diagram)
2. [Interface](#2-interface)
3. [Registers](#3-registers)
   - [3.1 Control Register (CTRL)](#31-control-register)
   - [3.2 Status Register (STATUS)](#32-status-register)
   - [3.3 Interrupt Requests Enable Register (IRQEN)](#33-interrupt-requests-enable-register)
   - [3.4 Interrupt Requests Register (IRQ)](#34-interrupt-requests-register)
4. [Functionality](#4-functionality)
   - [4.1 Data Alignment](#41-data-alignment)
   - [4.2 Flow Control](#42-flow-control)
     - [4.2.1 RX Controller](#421-rx-controller)
     - [4.2.2 RX FIFO](#422-rx-fifo)
     - [4.2.3 Controller](#423-controller)
     - [4.2.4 TX FIFO](#424-tx-fifo)
     - [4.2.5 TX Controller](#425-tx-controller)
   - [4.3 Register Access](#43-register-access)
   - [4.4 Interrupt Requests](#44-interrupt-requests)

---

## 1. Overview

The **Aligner** module takes in an unaligned stream of data and outputs it as an aligned stream of data based on its configuration.

Its purpose is to optimize writes in memory by performing only the writes best suited for the type of memory used in the system.

### 1.1 Block Diagram

```mermaid
graph TD
    subgraph Aligner [Aligner Module]
        REGS[Register File]
        RXC[RX Controller] --> RXF[(RX FIFO)]
        RXF --> CTRL[Controller]
        CTRL --> TXF[(TX FIFO)]
        TXF --> TXC[TX Controller]

        RXC <--> REGS
        RXF <--> REGS
        CTRL <--> REGS
        TXF <--> REGS
        TXC <--> REGS
    end

    APB[APB Master] <--> REGS
    RX_IN[Unaligned Stream In] --> RXC
    TXC --> TX_OUT[Aligned Stream Out]
    REGS --> IRQ_PIN[irq Output]
```

---

## 2. Interface

The Aligner module has several parameters which give it enough flexibility to be used in a wide variety of systems:

### Table 1: Aligner Parameters
| Name | Default Value | Description |
| :--- | :---: | :--- |
| `ALGN_DATA_WIDTH` | `32` | Width, in bits, of the data bus through which the Aligner receives unaligned data (`md_rx_data` bus) and sends aligned data (`md_tx_data` bus). The value must be a power of 2. The minimum legal value for this parameter is 8. |
| `FIFO_DEPTH` | `8` | The depth of the two FIFOs used to handle the received and transmit stream of information. |

### Interface Types
The aligner module uses two types of interfaces:
1. **A standard AMBA 3 APB** for accessing the registers.
2. **Two interfaces using the same custom MD (Memory Data) protocol**:
   - An RX interface through which the Aligner receives the unaligned data.
   - A TX interface through which the Aligner sends the aligned data.

### Table 2: Aligner Interface Signals
| Signal Name | Width | Dir. | Description |
| :--- | :---: | :---: | :--- |
| `clk` | 1 | IN | Clock signal on which the entire module is working. |
| `reset_n` | 1 | IN | Reset signal – active low. |
| `psel` | 1 | IN | APB select. |
| `penable` | 1 | IN | APB enable. |
| `pwrite` | 1 | IN | APB write (1 = write, 0 = read). |
| `paddr` | 16 | IN | APB address. Bits `paddr[1:0]` are ignored and always treated as equal to `2'b00`. This means that all accesses are treated as word (4 bytes) aligned. |
| `pwdata` | 32 | IN | APB write data. |
| `pready` | 1 | OUT | APB ready. |
| `prdata` | 32 | OUT | APB read data. |
| `pslverr` | 1 | OUT | APB slave error. |
| `md_rx_valid` | 1 | IN | MD RX valid. Once it becomes high, it must stay high until `md_rx_ready` becomes high. |
| `md_rx_data` | `ALGN_DATA_WIDTH` | IN | MD RX data. It is valid while `md_rx_valid` is high. It must remain constant until `md_rx_ready` becomes high. |
| `md_rx_offset` | $\max(1, \log_2(\frac{\text{ALGN\_DATA\_WIDTH}}{8}))$ | IN | MD RX offset. It represents the offset, in bytes, on the `md_rx_data` bus, from which the valid data starts. Valid while `md_rx_valid` is high. Must remain constant until `md_rx_ready` becomes high.<br>**Legal rule**: $((\text{ALGN\_DATA\_WIDTH} / 8) + \text{offset}) \pmod{\text{size}} == 0$. |
| `md_rx_size` | $\log_2(\frac{\text{ALGN\_DATA\_WIDTH}}{8}) + 1$ | IN | MD RX size. It represents the size, in bytes, of the valid data from the `md_rx_data` bus. Value 0 is illegal – must never be used. Valid while `md_rx_valid` is high. Must remain constant until `md_rx_ready` becomes high.<br>**Legal rule**: $((\text{ALGN\_DATA\_WIDTH} / 8) + \text{offset}) \pmod{\text{size}} == 0$. |
| `md_rx_ready` | 1 | OUT | MD RX ready. |
| `md_rx_err` | 1 | OUT | MD RX error. Valid only when both `md_rx_valid` and `md_rx_ready` are high. Can be high only when `md_rx_valid` and `md_rx_ready` are high. |
| `md_tx_valid` | 1 | OUT | MD TX valid. Once it becomes high, it must stay high until `md_tx_ready` becomes high. |
| `md_tx_data` | `ALGN_DATA_WIDTH` | OUT | MD TX data. Valid while `md_tx_valid` is high. Must remain constant until `md_tx_ready` becomes high. |
| `md_tx_offset` | $\max(1, \log_2(\frac{\text{ALGN\_DATA\_WIDTH}}{8}))$ | OUT | MD TX offset. Represents the byte offset from which the valid data starts on `md_tx_data`. Valid while `md_tx_valid` is high. Must remain constant until `md_tx_ready` becomes high. Legal rule: $((\text{ALGN\_DATA\_WIDTH} / 8) + \text{offset}) \pmod{\text{size}} == 0$. |
| `md_tx_size` | $\log_2(\frac{\text{ALGN\_DATA\_WIDTH}}{8}) + 1$ | OUT | MD TX size. Represents the size, in bytes, of valid data. Value 0 is illegal. Valid while `md_tx_valid` is high. Must remain constant until `md_tx_ready` becomes high. Legal rule: $((\text{ALGN\_DATA\_WIDTH} / 8) + \text{offset}) \pmod{\text{size}} == 0$. |
| `md_tx_ready` | 1 | IN | MD TX ready. |
| `md_tx_err` | 1 | IN | MD TX error. Valid only when both `md_tx_valid` and `md_tx_ready` are high. Can be high only when `md_tx_valid` and `md_tx_ready` are high. |
| `irq` | 1 | OUT | Interrupt request. All the interrupt requests are ORed into this one-bit output signal. |

---

## 3. Registers

The Aligner module has several control and status registers accessible through the APB interface.

**The following rules govern the scenarios in which the Aligner must return an APB error (`pslverr = 1`):**
* Any access to a location on which no register is mapped must return an APB error.
* Any write access to a full read-only register must return an APB error.
* Any read access from a full write-only register must return an APB error.
* Illegal write access to the Control register.

### Table 3: Registers
| Mnemonic | Offset | Name |
| :--- | :---: | :--- |
| `CTRL` | `0x0000` | Control Register |
| `STATUS` | `0x000C` | Status Register |
| `IRQEN` | `0x00F0` | Interrupt Requests Enable Register |
| `IRQ` | `0x00F4` | Interrupt Requests Register |

### Table 4: Register Field Access Types
| Access | Description |
| :--- | :--- |
| **RW** | **Readable-Writable**: A register field with this access type can be read and written. |
| **RO** | **Read-Only**: A write attempt to such a register field will not change its value. |
| **WO** | **Write-Only**: A read attempt will always return value 0. |
| **W1C** | **Write-1-Clear**: Can be read. Writing 1 clears the register field; writing 0 has no effect. |

---

### 3.1 Control Register (`CTRL`, Offset `0x0000`)
The Control register contains configuration fields required in order to control the Aligner functionality.

```text
Bit Layout:
31                                17 16 15      10 9   8 7         3 2    0
+-----------------------------------+--+----------+-----+-----------+------+
|             reserved              |CL| reserved | OFF | reserved  | SIZE |
|               (RO)                |R |   (RO)   | SET |   (RO)    | (RW) |
|                                   |WO|          | (RW)|           |      |
+-----------------------------------+--+----------+-----+-----------+------+
```

### Table 5: Control Register Fields
| Mnemonic | Bit Offset | Size | Access | Reset | Description |
| :--- | :---: | :---: | :---: | :---: | :--- |
| `SIZE` | 0 | 3 | RW | 1 | Size, in bytes, of the aligned data.<br>• Trying to write value 0 in this field will return an APB error.<br>• Trying to write an illegal combination of (`SIZE`, `OFFSET`) will return an APB error. |
| `reserved` | 3 | 5 | RO | 0 | Reserved field. |
| `OFFSET` | 8 | 2 | RW | 0 | Offset, in bytes, of the aligned data.<br>• Trying to write an illegal combination of (`SIZE`, `OFFSET`) will return an APB error. |
| `reserved` | 10 | 6 | RO | 0 | Reserved field. |
| `CLR` | 16 | 1 | WO | 0 | Clear the status counter (`CNT_DROP`) when writing 1. Writing 0 has no effect. A read will always return value 0. |
| `reserved` | 17 | 15 | RO | 0 | Reserved field. |

---

### 3.2 Status Register (`STATUS`, Offset `0x000C`)
The Status register contains status information about the state in which the Aligner is at some moment in time.

```text
Bit Layout:
31                 20 19      16 15        12 11       8 7             0
+--------------------+----------+------------+----------+---------------+
|      reserved      |  TX_LVL  |  reserved  |  RX_LVL  |   CNT_DROP    |
|        (RO)        |   (RO)   |    (RO)    |   (RO)   |     (RO)      |
+--------------------+----------+------------+----------+---------------+
```

### Table 6: Status Register Fields
| Mnemonic | Bit Offset | Size | Access | Reset | Description |
| :--- | :---: | :---: | :---: | :---: | :--- |
| `CNT_DROP` | 0 | 8 | RO | 0 | Number of unaligned accesses which are dropped. Once it reaches the maximum value (`0xFF`), the counter will not wrap. |
| `RX_LVL` | 8 | 4 | RO | 0 | Fill level of the RX FIFO. |
| `reserved` | 12 | 4 | RO | 0 | Reserved field. |
| `TX_LVL` | 16 | 4 | RO | 0 | Fill level of the TX FIFO. |
| `reserved` | 20 | 12 | RO | 0 | Reserved field. |

---

### 3.3 Interrupt Requests Enable Register (`IRQEN`, Offset `0x00F0`)
The Interrupt Requests Enable register contains fields to enable each individual interrupt.

```text
Bit Layout:
31                                                          5     4     3     2     1     0
+------------------------------------------------------------+-----+-----+-----+-----+-----+
|                          reserved                          | MAX | TX_ | TX_ | RX_ | RX_ |
|                            (RO)                            |DROP |FULL |EMPTY|FULL |EMPTY|
|                                                            | (RW)| (RW)| (RW)| (RW)| (RW)|
+------------------------------------------------------------+-----+-----+-----+-----+-----+
```

### Table 7: Interrupt Requests Enable Register Fields
| Mnemonic | Bit Offset | Size | Access | Reset | Description |
| :--- | :---: | :---: | :---: | :---: | :--- |
| `RX_FIFO_EMPTY` | 0 | 1 | RW | 0 | Enable `IRQ.RX_FIFO_EMPTY` in the `irq` output. |
| `RX_FIFO_FULL` | 1 | 1 | RW | 0 | Enable `IRQ.RX_FIFO_FULL` in the `irq` output. |
| `TX_FIFO_EMPTY` | 2 | 1 | RW | 0 | Enable `IRQ.TX_FIFO_EMPTY` in the `irq` output. |
| `TX_FIFO_FULL` | 3 | 1 | RW | 0 | Enable `IRQ.TX_FIFO_FULL` in the `irq` output. |
| `MAX_DROP` | 4 | 1 | RW | 0 | Enable `IRQ.MAX_DROP` in the `irq` output. |
| `reserved` | 5 | 27 | RO | 0 | Reserved field. |

---

### 3.4 Interrupt Requests Register (`IRQ`, Offset `0x00F4`)
The Interrupt Requests register contains the state of each available interrupt.

```text
Bit Layout:
31                                                          5     4     3     2     1     0
+------------------------------------------------------------+-----+-----+-----+-----+-----+
|                          reserved                          | MAX | TX_ | TX_ | RX_ | RX_ |
|                            (RO)                            |DROP |FULL |EMPTY|FULL |EMPTY|
|                                                            |(W1C)|(W1C)|(W1C)|(W1C)|(W1C)|
+------------------------------------------------------------+-----+-----+-----+-----+-----+
```

### Table 8: Interrupt Requests Register Fields
| Mnemonic | Bit Offset | Size | Access | Reset | Description |
| :--- | :---: | :---: | :---: | :---: | :--- |
| `RX_FIFO_EMPTY` | 0 | 1 | W1C | 0 | RX FIFO became empty (sticky). If cleared while RX FIFO is still empty, the interrupt will not be set immediately. It will be set again once the RX FIFO becomes empty (e.g. `STATUS.RX_LVL` transitions from 1 to 0). |
| `RX_FIFO_FULL` | 1 | 1 | W1C | 0 | RX FIFO became full (sticky). If cleared while RX FIFO is still full, the interrupt will not be set immediately. It will be set again once the RX FIFO becomes full (e.g. `STATUS.RX_LVL` transitions from MAX-1 to MAX). |
| `TX_FIFO_EMPTY` | 2 | 1 | W1C | 0 | TX FIFO became empty (sticky). If cleared while TX FIFO is still empty, the interrupt will not be set immediately. It will be set again once the TX FIFO becomes empty (e.g. `STATUS.TX_LVL` transitions from 1 to 0). |
| `TX_FIFO_FULL` | 3 | 1 | W1C | 0 | TX FIFO became full (sticky). If cleared while TX FIFO is still full, the interrupt will not be set immediately. It will be set again once the TX FIFO becomes full (e.g. `STATUS.TX_LVL` transitions from MAX-1 to MAX). |
| `MAX_DROP` | 4 | 1 | W1C | 0 | `STATUS.CNT_DROP` reached its maximum value (sticky). If cleared while `STATUS.CNT_DROP` is still MAX, interrupt will not be set immediately. It will be set again once `STATUS.CNT_DROP` becomes MAX (e.g. transitions from MAX-1 to MAX). |
| `reserved` | 5 | 27 | RO | 0 | Reserved field. |

---

## 4. Functionality

### 4.1 Data Alignment
The role of the Aligner module is to take an unaligned stream of data and send it out as an aligned stream of data based on the `CTRL.SIZE` and `CTRL.OFFSET` register fields.

#### Examples (`ALGN_DATA_WIDTH = 32`):
1. **`CTRL.SIZE = 1`, `CTRL.OFFSET = 0`**: Gathers all valid input bytes and streams them out as single byte transfers at offset 0.
2. **`CTRL.SIZE = 1`, `CTRL.OFFSET = 2`**: Streams out single bytes positioned at byte offset 2.
3. **`CTRL.SIZE = 2`, `CTRL.OFFSET = 2`**: Accumulates 2 valid bytes and emits 2-byte words starting at offset 2.
4. **`CTRL.SIZE = 4`, `CTRL.OFFSET = 0`**: Accumulates 4 valid bytes and emits full 4-byte aligned words at offset 0.

### 4.2 Flow Control
The flow of information comes from the RX interface, passes through the Aligner, and goes out on the TX interface. Inside the Aligner, it passes through all the submodules:

#### 4.2.1 RX Controller
* **Backpressure**: Controls backpressure on the RX interface via `md_rx_ready`. When RX FIFO is full, `md_rx_ready = 0`. When RX FIFO has room, `md_rx_ready = 1`.
* **Legal Transfer Validation**: Determines if an incoming transfer is legal:
  $$((\text{ALGN\_DATA\_WIDTH} / 8) + \text{offset}) \pmod{\text{size}} == 0$$
  If not satisfied, RX Controller responds with error (`md_rx_err = 1`) and increments `STATUS.CNT_DROP` (saturating at max value).
* Generates interrupt request when `STATUS.CNT_DROP` reaches maximum value.

#### 4.2.2 RX FIFO
* Buffers incoming data traffic until Controller is ready to align new data.
* Fill level reflected in `STATUS.RX_LVL`.
* Generates interrupt requests on empty and full transitions.

#### 4.2.3 Controller
* Performs actual data alignment based on `CTRL.SIZE` and `CTRL.OFFSET`.
* Takes data out of RX FIFO when available, aligns it, and pushes into TX FIFO.
* Stalls if TX FIFO is full.

#### 4.2.4 TX FIFO
* Buffers outgoing data traffic until TX Controller is ready to send it out on MD TX interface.
* Fill level reflected in `STATUS.TX_LVL`.
* Generates interrupt requests on empty and full transitions.

#### 4.2.5 TX Controller
* Takes data out of the TX FIFO and drives it onto the MD TX interface following the MD protocol handshake.

### 4.3 Register Access
* Accessible via standard AMBA 3 APB.
* Synchronization may introduce wait states (maximum legal wait states: 5).
* Address bits `paddr[1:0]` are ignored (all accesses are 32-bit word aligned).
* APB error (`pslverr = 1`) is returned on:
  1. Access to unmapped location.
  2. Write access to `STATUS` register (read-only).
  3. Write access to `CTRL` with illegal (`CTRL.OFFSET`, `CTRL.SIZE`) combinations or `SIZE = 0`.

### 4.4 Interrupt Requests
All interrupts are pulse-generated on transitions and latched in `IRQ`. The `irq` output pin is generated by:

$$\text{irq} = (\text{IRQ}[0] \ \& \ \text{IRQEN}[0]) \ | \ (\text{IRQ}[1] \ \& \ \text{IRQEN}[1]) \ | \ (\text{IRQ}[2] \ \& \ \text{IRQEN}[2]) \ | \ (\text{IRQ}[3] \ \& \ \text{IRQEN}[3]) \ | \ (\text{IRQ}[4] \ \& \ \text{IRQEN}[4])$$

```mermaid
graph LR
    E0[Drop counter became max] --> IRQ0[IRQ.MAX_DROP]
    E1[TX FIFO became full] --> IRQ1[IRQ.TX_FIFO_FULL]
    E2[TX FIFO became empty] --> IRQ2[IRQ.TX_FIFO_EMPTY]
    E3[RX FIFO became full] --> IRQ3[IRQ.RX_FIFO_FULL]
    E4[RX FIFO became empty] --> IRQ4[IRQ.RX_FIFO_EMPTY]

    IRQ0 & EN0[IRQEN.MAX_DROP] --> AND0((AND))
    IRQ1 & EN1[IRQEN.TX_FIFO_FULL] --> AND1((AND))
    IRQ2 & EN2[IRQEN.TX_FIFO_EMPTY] --> AND2((AND))
    IRQ3 & EN3[IRQEN.RX_FIFO_FULL] --> AND3((AND))
    IRQ4 & EN4[IRQEN.RX_FIFO_EMPTY] --> AND4((AND))

    AND0 & AND1 & AND2 & AND3 & AND4 --> OR0((OR))
    OR0 --> IRQ_PIN[irq Output]
```
