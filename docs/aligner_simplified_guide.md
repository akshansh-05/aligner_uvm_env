# The Complete Beginner-Friendly Guide & Refresher: CFS Data Aligner & UVM Verification

> **Read this if you need to understand the entire project from scratch in 10 minutes.**
> Written as a clear, step-by-step conceptual walkthrough, architecture explanation, and interview refresher.

---

## 🎯 1. The Big Picture (What does this hardware actually do?)

Imagine you have a video, networking, or sensor data stream arriving over a bus. The data bytes don't always start neatly at byte 0, and they don't always arrive in neat 4-byte words:
* In Packet A: You might get 1 byte starting at offset 2.
* In Packet B: You might get 3 bytes starting at offset 0.
* In Packet C: You might get 2 bytes starting at offset 2.

Most memory architectures (e.g., DDR, SRAM, PCIe buffers) perform poorly or fail if you write unaligned, fragmented single bytes. They want **clean, contiguous, aligned words** (e.g., 4-byte aligned words or 2-byte aligned half-words).

### The Solution: The Aligner IP
The **Aligner** sits between the data producer and the memory/downstream consumer:
1. It **buffers** the unaligned incoming packets.
2. It **extracts** only the valid bytes.
3. It **accumulates & repacks** them into the target chunk size (`CTRL.SIZE`) and target byte offset (`CTRL.OFFSET`) programmed by software over an **AMBA APB** bus.
4. It streams out clean, aligned data downstream.

```text
Incoming Unaligned Stream:  [ . | . | D0 | . ] + [ D1 | D2 | D3 | . ] + [ . | . | D4 | D5 ]
                                       │                    │                    │
                                       ▼                    ▼                    ▼
                                [Extract valid bytes: D0, D1, D2, D3, D4, D5]
                                                       │
                                 Repack to (SIZE=4, OFFSET=0)
                                                       ▼
Aligned Output Stream:      [ D0 | D1 | D2 | D3 ]  then  [ D4 | D5 | . | . ]
```

---

## ⚙️ 2. Hardware Architecture (How the RTL Works)

The design is split into **5 hardware submodules** and a **Register File**:

```mermaid
graph LR
    subgraph Control [Control Plane]
        APB[APB Bus] --> REGS[cfs_regs\nRegister File]
        REGS --> IRQ[irq pin]
    end

    subgraph Datapath [Data Plane]
        RX_IN[Incoming Stream] --> RXC[cfs_rx_ctrl\nRX Controller]
        RXC --> RXF[(cfs_synch_fifo\nRX FIFO)]
        RXF --> CORE[cfs_ctrl\nAlignment Engine]
        CORE --> TXF[(cfs_synch_fifo\nTX FIFO)]
        TXF --> TXC[cfs_tx_ctrl\nTX Controller]
        TXC --> TX_OUT[Aligned Stream Out]
    end

    REGS -.->|Config & Status| RXC & CORE & TXC & RXF & TXF
```

### 1. `cfs_regs` (Register File)
* Connected to the host CPU via **AMBA 3 APB** (`paddr`, `pwdata`, `prdata`, `pwrite`, `psel`, `penable`, `pready`, `pslverr`).
* Stores configuration registers (`CTRL`, `IRQEN`) and dynamic status (`STATUS`, `IRQ`).
* Triggers `pslverr = 1` if the CPU makes an illegal access (unmapped address, write to read-only register, or invalid alignment math).

### 2. `cfs_rx_ctrl` (RX Controller)
* Handles the input **MD (Memory Data) streaming handshake** (`valid`/`ready`).
* Validates if incoming packet combinations of `(offset, size)` are legal using the **Magic Formula**:
  $$\text{Is Legal?} \iff ((\text{ALGN\_DATA\_WIDTH}/8) + \text{offset}) \pmod{\text{size}} == 0$$
* If an illegal packet arrives, it asserts `md_rx_err = 1`, drops the packet, and increments `STATUS.CNT_DROP`.
* Pauses the sender (`md_rx_ready = 0`) when the `RX FIFO` is full (Backpressure).

### 3. `cfs_synch_fifo` (RX & TX FIFOs)
* Synchronous circular buffer (depth = `FIFO_DEPTH`, default 8).
* Tracks current fill level (`STATUS.RX_LVL` and `STATUS.TX_LVL`).
* Detects empty/full edge transitions to trigger hardware interrupts.

### 4. `cfs_ctrl` (Alignment Engine)
* Pops unaligned slices from the RX FIFO.
* Accumulates valid bytes into an internal register until `CTRL.SIZE` bytes are collected.
* Formats the output chunk with `md_tx_offset = CTRL.OFFSET` and `md_tx_size = CTRL.SIZE`, then pushes it into the TX FIFO.
* Stalls automatically if the TX FIFO is full.

### 5. `cfs_tx_ctrl` (TX Controller)
* Pops aligned packets from the TX FIFO and drives them onto the downstream MD TX interface.
* Respects downstream consumer backpressure (`md_tx_ready`).

---

## 📋 3. The 4 Registers Explained Simply

All registers are 32-bit wide, word-aligned (bottom 2 address bits `paddr[1:0]` are ignored).

### 1. `CTRL` (Offset `0x0000`, Reset `0x0000_0001`, R/W)
* **`SIZE`** `[2:0]`: Number of bytes in each aligned output packet (e.g., 1, 2, 4 bytes). *Cannot be 0!*
* **`OFFSET`** `[9:8]`: Byte position where the output packet starts (e.g., 0, 1, 2, 3).
* **`CLR`** `[16]`: Write 1 to clear the drop counter (`STATUS.CNT_DROP`). Automatically self-clears.
* **The Legal Rule**:
  1. `SIZE > 0`
  2. `OFFSET + SIZE <= (ALGN_DATA_WIDTH / 8)`
  3. `((ALGN_DATA_WIDTH / 8) + OFFSET) % SIZE == 0`
  *If violated $\rightarrow$ APB `pslverr = 1` and write is rejected!*

### 2. `STATUS` (Offset `0x000C`, Reset `0x0000_0000`, Read-Only)
* **`CNT_DROP`** `[7:0]`: Count of dropped invalid incoming packets. Saturates at 255 (`0xFF`) and stays there until cleared via `CTRL.CLR`.
* **`RX_LVL`** `[11:8]`: Current number of entries inside RX FIFO (0 to 8).
* **`TX_LVL`** `[19:16]`: Current number of entries inside TX FIFO (0 to 8).
* *Writing to STATUS is illegal $\rightarrow$ triggers `pslverr = 1`.*

### 3. `IRQEN` (Offset `0x00F0`, Reset `0x0000_0000`, R/W)
* Interrupt mask enable bits (1 = enabled, 0 = masked):
  * Bit 0: `RX_FIFO_EMPTY`
  * Bit 1: `RX_FIFO_FULL`
  * Bit 2: `TX_FIFO_EMPTY`
  * Bit 3: `TX_FIFO_FULL`
  * Bit 4: `MAX_DROP` (`CNT_DROP` reached 255)

### 4. `IRQ` (Offset `0x00F4`, Reset `0x0000_0000`, Write-1-to-Clear)
* Sticky interrupt status flags latched on 0 $\rightarrow$ 1 or transition edges.
* Write 1 to clear the bit. Writing 0 has no effect.
* The physical output pin `irq` is:
  $$\text{irq} = \bigvee_{i=0}^{4} (\text{IRQ}[i] \ \& \ \text{IRQEN}[i])$$

---

## 🧪 4. UVM Verification Architecture (From Scratch)

Here is how the testbench verifies the DUT:

```text
+-------------------------------------------------------------------------------+
| Testbench Top (tb/top/testbench.sv)                                           |
|                                                                               |
|  +-------------------------------------------------------------------------+  |
|  | UVM Test (tb/tests/cfs_algn_test_random.sv)                             |  |
|  |                                                                         |  |
|  |  +-------------------------------------------------------------------+  |  |
|  |  | UVM Environment (tb/env/cfs_algn_env.sv)                          |  |  |
|  |  |                                                                   |  |  |
|  |  |  [Virtual Sequencer]                                              |  |  |
|  |  |         │                                                         |  |  |
|  |  |         ├───► APB VIP (Driver + Monitor + Sequencer)              |  |  |
|  |  |         ├───► MD RX VIP (Driver + Monitor + Sequencer)            |  |  |
|  |  |         └───► MD TX VIP (Driver + Monitor + Sequencer)            |  |  |
|  |  |                                                                   |  |  |
|  |  |  [APB Monitor] ──► [Predictor] ──► [UVM RAL Model]                |  |  |
|  |  |                                          │                        |  |  |
|  |  |  [MD RX Monitor] ────────────────► [Golden Ref Model]             |  |  |
|  |  |                                          │ (Expected Packets)     |  |  |
|  |  |                                          ▼                        |  |  |
|  |  |  [MD TX Monitor] ────────────────► [Scoreboard]                   |  |  |
|  |  |                                          │ (Match/Mismatch)       |  |  |
|  |  |                                          ▼                        |  |  |
|  |  |                                 [Coverage Model]                  |  |  |
|  |  +-------------------------------------------------------------------+  |  |
|  +-------------------------------------------------------------------------+  |
+-------------------------------------------------------------------------------+
                                    │
                               [Interfaces]
                                    │
                         +──────────────────────+
                         | CFS Aligner RTL (DUT)|
                         +──────────────────────+
```

### Component Roles:
1. **APB VIP (`vip/apb/`)**:
   - Master agent driving configuration reads/writes to `CTRL`, `STATUS`, `IRQEN`, `IRQ`.
   - Validates APB protocol rules and error responses (`pslverr`).
2. **MD RX VIP (`vip/md/`)**:
   - Configured as **Master**. Drives randomized unaligned streaming packets with variable offsets, sizes, data, and deliberate illegal packet injection.
3. **MD TX VIP (`vip/md/`)**:
   - Configured as **Slave**. Consumes output packets and applies randomized backpressure delays (`md_tx_ready`).
4. **UVM RAL & Explicit Predictor (`tb/ral/` & `cfs_algn_reg_predictor.sv`)**:
   - Maintains the mirror of all registers.
   - The custom predictor validates whether writes were legal. If a write was rejected by the DUT (`pslverr=1`), the predictor keeps the previous mirror value.
5. **Golden Reference Model (`cfs_algn_model.sv`)**:
   - A software emulation of the aligner hardware in SystemVerilog.
   - Receives observed RX packets and APB configuration changes, slices and repacks bytes into expected TX packets, and computes expected drop counts.
6. **Scoreboard (`cfs_algn_scoreboard.sv`)**:
   - Compares actual TX transactions from `md_tx_monitor` with expected transactions from the Reference Model.
   - Flags any mismatch in data bytes, byte offset, packet size, or ordering.
7. **Coverage Collector (`cfs_algn_coverage.sv`)**:
   - Measures functional coverage across `(OFFSET, SIZE)` cross-matrix, FIFO empty/full transitions, and error injection scenarios.

---

## 🎯 5. Top 10 Interview Questions & Bulletproof Answers

### Q1: Can you walk me through your CFS Data Aligner project?
> **Answer**: "I designed and verified a parameterizable SystemVerilog Data Aligner that receives unaligned streaming data over a custom Memory Data (MD) protocol and repacks it into aligned words based on runtime APB configurations. On the verification side, I built an enterprise-grade UVM 1.2 testbench featuring reusable APB and MD VIPs, a UVM RAL register model with an explicit predictor for illegal access checking, a bit-accurate golden reference model, an in-flight scoreboard, and functional coverage models."

### Q2: Why did you use an Explicit Predictor instead of auto-prediction in RAL?
> **Answer**: "Because the hardware actively rejects illegal configurations with an APB `pslverr` (for instance, when `OFFSET + SIZE > DATA_WIDTH` or when attempting to write to read-only `STATUS`). Standard UVM auto-prediction assumes every write succeeds and updates the mirror immediately. Our custom explicit predictor checks `operation.status == UVM_IS_OK` before updating the mirror, correctly preserving the previous register value on rejected accesses."

### Q3: How did you verify flow control and backpressure?
> **Answer**: "The MD TX VIP was instantiated in slave mode with configurable response sequences (`cfs_md_sequence_slave_response`). By randomizing the `ready` assertion latency, the slave simulated a busy memory bus. This forced the DUT's TX FIFO to fill up, stalled the alignment FSM, and in turn backed up the RX FIFO. The scoreboard verified that during full backpressure, not a single valid byte was corrupted, duplicated, or dropped."

### Q4: How is data dropped and how did you verify that behavior?
> **Answer**: "Data is dropped under two conditions: (1) if an incoming packet has an illegal `(offset, size)` combination violating the alignment formula, or (2) if the RX FIFO is full and cannot accept incoming data. When dropped, `md_rx_err` is asserted, and the hardware `STATUS.CNT_DROP` saturates at 255. In the testbench, our reference model independently tracks drops, and our `cfs_algn_test_random_rx_err` test injects bad packets to verify saturation and interrupt triggering on `MAX_DROP`."

### Q5: How did you structure your VIPs for reusability?
> **Answer**: "Both the APB VIP and MD VIP inherit from a base layer (`vip/uvm_ext/`) that implements standardized agent configurations, factory overrides, coverage collectors, and reset handlers. The MD VIP can operate polymorphically as either an active Master (producer) or reactive Slave (consumer) via configuration object flags."

### Q6: What is the 'Magic Formula' for legal data alignment?
> **Answer**: "$((\text{ALGN\_DATA\_WIDTH}/8) + \text{offset}) \pmod{\text{size}} == 0$. For a 32-bit bus (4 bytes), if offset is 2 and size is 2, $(4 + 2) \% 2 = 0$ (legal). But if offset is 1 and size is 2, $(4 + 1) \% 2 = 1$ (illegal). This ensures valid byte slices tile cleanly across word boundaries without partial byte wraps."

### Q7: How did you verify the interrupt generation logic?
> **Answer**: "The DUT has 5 sticky interrupt sources (RX empty/full, TX empty/full, Max Drop). The testbench verifies that interrupts are edge-triggered (e.g. FIFO level transitioning from 1 to 0 or MAX-1 to MAX), that they latch into `IRQ`, that they are masked appropriately by `IRQEN`, that writing 1 to `IRQ` clears the flag, and that the top-level `irq` pin reflects the bitwise equation."

### Q8: What test scenarios make up your test suite?
> **Answer**:
> 1. `cfs_algn_test_base`: Sanity bring-up and reset.
> 2. `cfs_algn_test_reg_access`: Exhaustive APB register read/write, unmapped address checking, and RO/WO permission verification.
> 3. `cfs_algn_test_random`: Constrained-random high-volume streaming data with dynamic runtime APB re-configuration and randomized slave backpressure.
> 4. `cfs_algn_test_random_rx_err`: Error injection to verify drop counting, saturation, and interrupt handling.

### Q9: How do you handle simulation resets mid-test?
> **Answer**: "We implemented a custom `uvm_ext_reset_handler` interface. When reset is asserted, the testbench drops active phase objections, clears pending sequence queues, flushes the scoreboard FIFOs, resets the RAL mirror, and re-synchronizes the reference model."

### Q10: How do you run the testbench on different simulators?
> **Answer**: "We created a unified `sim/Makefile` with targets for Siemens QuestaSim (`make all TOOL=questa`), Synopsys VCS (`make all TOOL=vcs`), Cadence Xcelium (`make all TOOL=xcelium`), and Xilinx Vivado, alongside a Windows PowerShell runner (`run_sim.ps1`)."
