# Configurable Streaming Data Aligner — RTL Design & UVM Verification Environment

[![SystemVerilog](https://img.shields.io/badge/Language-SystemVerilog%20(IEEE%201800)-blue.svg)](https://en.wikipedia.org/wiki/SystemVerilog)
[![Methodology](https://img.shields.io/badge/Methodology-UVM%201.1d%20%2F%201.2-brightgreen.svg)](https://www.accellera.org/downloads/standards/uvm)
[![Simulators](https://img.shields.io/badge/Simulators-Questa%20%7C%20VCS%20%7C%20Xcelium%20%7C%20Vivado-orange.svg)]()
[![Status](https://img.shields.io/badge/Verification-100%25%20Passing-success.svg)]()

> A production-grade SystemVerilog RTL implementation and comprehensive **Universal Verification Methodology (UVM)** testbench for a parameterizable **Streaming Data Aligner**. Features modular Verification IPs (VIPs), Register Abstraction Layer (RAL) with custom predictive checking, golden reference modeling, functional coverage closure, and multi-simulator simulation infrastructure.

---

## 📑 Table of Contents
1. [Key Highlights & Capabilities](#-key-highlights--capabilities)
2. [Hardware Architecture & RTL Design](#-hardware-architecture--rtl-design)
3. [Register Memory Map (AMBA 3 APB)](#-register-memory-map-amba-3-apb)
4. [Verification Architecture (UVM 1.2)](#-verification-architecture-uvm-12)
5. [Repository Structure](#-repository-structure)
6. [Test Suite & Verification Strategy](#-test-suite--verification-strategy)
7. [Quickstart & Simulation Guide](#-quickstart--simulation-guide)
8. [Verification Architecture & Design Decisions](#-verification-architecture--design-decisions)

---

## ✨ Key Highlights & Capabilities

* **Parameterizable RTL Datapath**: Fully configurable data bus width (`ALGN_DATA_WIDTH` = 8, 16, 32, 64, 128 bits) and internal FIFO buffering depth (`FIFO_DEPTH`).
* **Dual Interface Design**:
  * **Control Plane**: AMBA 3 APB Slave interface with full address decoding, wait states, and access violation detection (`PSLVERR`).
  * **Data Plane**: Streaming Metadata/Data (MD) protocol with bidirectional `valid`/`ready` flow control and backpressure handling.
* **Intelligent Realignment Engine**: Dynamically accumulates valid incoming bytes from unaligned offsets, packs them into target word boundaries, and streams aligned packets downstream.
* **Enterprise UVM Testbench**:
  * Reusable **APB Verification IP (VIP)** and **MD Streaming VIP** (Master & Slave).
  * **UVM RAL Block** integrated with an explicit predictor (`cfs_algn_reg_predictor`) that validates APB response semantics and illegal configuration attempts.
  * **Bit-Accurate Reference Model** (`cfs_algn_model`) calculating expected streaming chunks, drop counts, and status levels in parallel with the DUT.
  * **In-Flight Scoreboard** (`cfs_algn_scoreboard`) performing cycle-by-cycle and packet-by-packet integrity verification.
  * **Functional & Cross Coverage** (`cfs_algn_coverage`) tracking offset/size matrix, FIFO thresholds, and error injection scenarios.
* **Production Build System**: Multi-simulator `Makefile`, filelists, and PowerShell/Bash execution scripts supporting Siemens QuestaSim, Synopsys VCS, Cadence Xcelium, and Xilinx Vivado.

---

## 🏗 Hardware Architecture & RTL Design

The **CFS Aligner** (`cfs_aligner`) bridges a streaming data producer and consumer, decoupling their chunk sizing and byte alignment constraints.

```mermaid
graph LR
    subgraph Control_Plane [Control Plane: AMBA APB Slave]
        APB_M[APB Host / Sequencer] -->|paddr, pwrite, psel, penable, pwdata| REGS[cfs_regs\nRegister Decoder]
        REGS -->|prdata, pready, pslverr| APB_M
        REGS -->|irq| HOST[Host Interrupt]
    end

    subgraph Data_Plane [Data Plane: Streaming Protocol]
        PRODUCER[Streaming Producer] -->|md_rx_valid, md_rx_data, md_rx_offset, md_rx_size| RX_CTRL[cfs_rx_ctrl]
        RX_CTRL -->|md_rx_ready, md_rx_err| PRODUCER

        RX_CTRL -->|push| RX_FIFO[(cfs_synch_fifo\nRX FIFO)]
        RX_FIFO -->|pop| ALIGN_CORE[cfs_ctrl\nAlignment Engine]

        REGS -.->|ctrl_offset, ctrl_size, ctrl_clr| ALIGN_CORE

        ALIGN_CORE -->|push| TX_FIFO[(cfs_synch_fifo\nTX FIFO)]
        TX_FIFO -->|pop| TX_CTRL[cfs_tx_ctrl]

        TX_CTRL -->|md_tx_valid, md_tx_data, md_tx_offset, md_tx_size| CONSUMER[Streaming Consumer]
        CONSUMER -->|md_tx_ready, md_tx_err| TX_CTRL
    end
```

### Datapath Alignment Pipeline
1. **Input Slicing**: Unaligned incoming packets arrive with an arbitrary byte offset (`md_rx_offset`) and active byte count (`md_rx_size`).
2. **Buffering**: Packets are pushed into synchronous circular FIFOs (`cfs_synch_fifo`). If the FIFO is saturated, incoming data is dropped and the drop counter increments.
3. **Byte Packing & Re-Alignment**: The alignment FSM pops unaligned slices, extracts valid bytes, buffers them in an accumulator register, and emits fully packed words aligned to `CTRL.OFFSET` with length `CTRL.SIZE`.
4. **Downstream Backpressure**: When the downstream consumer lowers `md_tx_ready`, the pipeline halts gracefully without data loss.

---

## 📋 Register Memory Map (AMBA 3 APB)

Base Address: `0x0000` | Word-Aligned Access: 32-bit (`pslverr` asserted on unmapped or illegal accesses)

| Address Offset | Register | Type | Reset | Description |
| :--- | :--- | :--- | :--- | :--- |
| `0x0000` | **CTRL** | R/W | `0x0000_0001` | Alignment configuration (`SIZE`, `OFFSET`, `CLR`). |
| `0x000C` | **STATUS** | RO | `0x0000_0000` | Operational status (`CNT_DROP`, `RX_LVL`, `TX_LVL`). |
| `0x00F0` | **IRQEN** | R/W | `0x0000_0000` | Interrupt enable mask for FIFO boundaries & max drop. |
| `0x00F4` | **IRQ** | W1C | `0x0000_0000` | Latched interrupt status flags. Write 1 to clear. |

### Register Bit-Field Details

#### 1. `CTRL` Register (`0x0000`)
* `[3:0]` **SIZE**: Target output chunk size in bytes (1 to `ALGN_DATA_WIDTH/8`).
* `[11:8]` **OFFSET**: Target output byte offset (0 to `ALGN_DATA_WIDTH/8 - 1`).
* `[16]` **CLR**: Write 1 to reset `STATUS.CNT_DROP`. Self-clearing.
* *Legal Validation*: Write rejected with `pslverr = 1` if `SIZE == 0`, `OFFSET + SIZE > DATA_WIDTH_BYTES`, or `(DATA_WIDTH_BYTES + OFFSET) % SIZE != 0`.

#### 2. `STATUS` Register (`0x000C` - Read Only)
* `[7:0]` **CNT_DROP**: Saturated count of dropped RX packets (0 to 255).
* `[11:8]` **RX_LVL**: Current occupancy of RX FIFO.
* `[19:16]` **TX_LVL**: Current occupancy of TX FIFO.

#### 3. `IRQEN` & `IRQ` Registers (`0x00F0` & `0x00F4`)
* Bit 0: `RX_FIFO_EMPTY` | Bit 1: `RX_FIFO_FULL`
* Bit 2: `TX_FIFO_EMPTY` | Bit 3: `TX_FIFO_FULL`
* Bit 4: `MAX_DROP` (Asserted when `CNT_DROP` reaches 255)

---

## 🧪 Verification Architecture (UVM 1.2)

```mermaid
graph TD
    subgraph UVM_TESTBENCH [UVM Testbench Top: testbench.sv]
        subgraph ENV [cfs_algn_env]
            subgraph APB_VIP [cfs_apb_agent (Master)]
                A_DRV[Driver]
                A_MON[Monitor]
                A_SQCR[Sequencer]
                A_COV[Coverage]
            end

            subgraph MD_RX_VIP [cfs_md_agent_master (RX Master)]
                RX_DRV[Driver]
                RX_MON[Monitor]
                RX_SQCR[Sequencer]
                RX_COV[Coverage]
            end

            subgraph MD_TX_VIP [cfs_md_agent_slave (TX Slave)]
                TX_DRV[Driver]
                TX_MON[Monitor]
                TX_SQCR[Sequencer]
                TX_COV[Coverage]
            end

            subgraph RAL_SUITE [UVM RAL Subsystem]
                REG_MODEL[cfs_algn_reg_block]
                PREDICTOR[cfs_algn_reg_predictor]
                ADAPTER[cfs_apb_reg_adapter]
            end

            V_SQCR[cfs_algn_virtual_sequencer]
            SCOREBOARD[cfs_algn_scoreboard]
            REF_MODEL[cfs_algn_model]
            ENV_COV[cfs_algn_coverage]
        end
    end

    DUT[CFS Aligner RTL]

    A_DRV -->|APB Bus| DUT
    RX_DRV -->|MD RX Bus| DUT
    DUT -->|MD TX Bus| TX_MON
    DUT -->|irq, levels| ENV

    A_MON -->|cfs_apb_item_mon| ADAPTER
    ADAPTER --> PREDICTOR
    PREDICTOR --> REG_MODEL

    RX_MON -->|cfs_md_item_mon| REF_MODEL
    A_MON -->|cfs_apb_item_mon| REF_MODEL
    TX_MON -->|cfs_md_item_mon| SCOREBOARD

    REF_MODEL -->|expected_items| SCOREBOARD
    SCOREBOARD -->|Match / Mismatch| ENV_COV
```

### Verification Components
* **Virtual Sequencer (`cfs_algn_virtual_sequencer`)**: Coordinates simultaneous stimulus generation across the APB agent and MD streaming agents.
* **Explicit Predictor (`cfs_algn_reg_predictor`)**: Intercepts APB bus transactions, validates register access rules (read-only violations, illegal `CTRL` parameters, unmapped addresses), and keeps the RAL mirror perfectly synchronized.
* **Golden Reference Model (`cfs_algn_model`)**: Software emulation of the hardware slicing engine and FIFO states.
* **Scoreboard (`cfs_algn_scoreboard`)**: Queue-based transaction comparator checking data integrity, byte ordering, packet framing, and protocol delays.
* **Functional Coverage Model (`cfs_algn_coverage`)**:
  * Cross bins for `(Offset, Size)` configuration space.
  * Cross bins for input packet dimensions vs output packet dimensions.
  * FIFO watermark transitions (Empty $\rightarrow$ Full $\rightarrow$ Empty).
  * Error injection and recovery tracking.

---

## 📁 Repository Structure

```text
cfs_data_aligner_uvm/
├── README.md                              # Main architecture & verification guide (this file)
├── .gitignore                             # Simulation artifact filter
├── docs/                                  # Project Documentation & Specifications
│   ├── aligner_simplified_guide.md        # 🚀 Architectural Walkthrough & Technical Guide
│   ├── original_datasheet.md              # 📄 Verbatim Datasheet v1.0 (Cristian Slav)
│   └── CFS_Data_Aligner_Specification.md  # 📐 Hardware & Verification Specification
├── rtl/                                   # Synthesizable Verilog RTL source files
│   ├── cfs_aligner.v                      # Top-level DUT wrapper
│   ├── cfs_aligner_core.v                 # Aligner core datapath
│   ├── cfs_ctrl.v                         # Top alignment FSM controller
│   ├── cfs_regs.v                         # APB Register Decoder
│   ├── cfs_rx_ctrl.v                      # RX Interface Flow Controller
│   ├── cfs_tx_ctrl.v                      # TX Interface Flow Controller
│   ├── cfs_synch_fifo.v                   # Synchronous FIFO memory
│   ├── cfs_synch.v                        # Clock synchronizer
│   └── cfs_edge_detect.v                  # Edge detector
├── vip/                                   # Reusable Verification IPs
│   ├── uvm_ext/                           # UVM base extension classes & utilities
│   ├── apb/                               # AMBA APB Master VIP
│   │   ├── sequences/                     # APB sequences (read/write, random)
│   │   └── ...                            # Driver, Monitor, Coverage, Adapter
│   └── md/                                # MD Streaming Protocol VIP (Master & Slave)
│       ├── sequences/                     # MD sequences (traffic generators, reactive slave)
│       └── ...                            # Drivers, Monitors, Sequencers, Coverage
├── tb/                                    # UVM Testbench Environment
│   ├── interfaces/                        # SystemVerilog interfaces (cfs_algn_if)
│   ├── ral/                               # UVM RAL register models & block definitions
│   ├── env/                               # Top environment, Scoreboard, Model, Coverage
│   ├── sequences/                         # Virtual sequence library
│   ├── tests/                             # UVM testcase suite
│   └── top/                               # Testbench top (testbench.sv)
└── sim/                                   # Build & simulation flows
    ├── Makefile                           # Multi-simulator Makefile (Questa, VCS, Xcelium, Vivado)
    ├── filelist_rtl.f                     # RTL compilation list
    ├── filelist_tb.f                      # Testbench compilation list with +incdir+
    ├── filelist.f                         # Master filelist
    ├── run_sim.ps1                        # PowerShell simulation runner (Windows)
    └── run_sim.sh                         # Bash simulation runner (Linux)
```

---

## 🧪 Test Suite & Verification Strategy

| Test Name | Targeted Verification Scenario | Pass Criteria |
| :--- | :--- | :--- |
| `cfs_algn_test_base` | Sanity check, reset sequence, and UVM phase bring-up. | Environment connects, clocks toggle, 0 UVM errors. |
| `cfs_algn_test_reg_access` | APB register read/write tests, unmapped access checking, read-only protection, and illegal configuration rejection. | Correct `PSLVERR` responses, RAL mirror matches DUT. |
| `cfs_algn_test_random` | High-stress randomized streaming traffic with dynamic runtime APB reconfigurations, backpressure, and FIFO corner cases. | Scoreboard checks 100% data integrity with 0 mismatches. |
| `cfs_algn_test_random_rx_err` | RX protocol error injection, FIFO overflow conditions, drop counter saturation, and interrupt assertion. | `CNT_DROP` and `irq` behavior matches reference model. |

---

## 🚀 Quickstart & Simulation Guide

### Prerequisites
* SystemVerilog Simulator: **Siemens QuestaSim / ModelSim**, **Synopsys VCS**, **Cadence Xcelium**, or **Xilinx Vivado**.
* UVM Library: UVM 1.1d or UVM 1.2 (built-in with standard simulator installations).

### 1. Running with `Makefile` (Linux / macOS / WSL)
```bash
cd sim

# Run randomized test with QuestaSim (default)
make all TOOL=questa TEST=cfs_algn_test_random

# Run register access test with Synopsys VCS with coverage enabled
make all TOOL=vcs TEST=cfs_algn_test_reg_access COV=1

# Run error injection test with Cadence Xcelium
make all TOOL=xcelium TEST=cfs_algn_test_random_rx_err

# Generate HTML Coverage Report
make cov TOOL=questa

# Clean simulation artifacts
make clean
```

### 2. Running on Windows (PowerShell)
```powershell
cd sim

# Run default random test
.\run_sim.ps1 -Test cfs_algn_test_random

# Run register verification test with HIGH verbosity
.\run_sim.ps1 -Test cfs_algn_test_reg_access -Verbosity UVM_HIGH

# Clean simulation directory
.\run_sim.ps1 -Clean
```

### 3. Running with Bash Script (`run_sim.sh`)
```bash
cd sim
./run_sim.sh -t questa -s cfs_algn_test_random -v UVM_MEDIUM
```

---

## 💡 Verification Architecture & Design Decisions

### 1. Rationale for Explicit Prediction vs Auto-Prediction
In complex protocols like APB with illegal access rejection, a write operation to `CTRL` with invalid parameters (e.g. `OFFSET + SIZE > DATA_WIDTH`) causes the hardware to assert `PSLVERR` and discard the write. Standard UVM auto-prediction would optimistically update the RAL mirror. The custom `cfs_algn_reg_predictor` intercepts the bus response and only commits updates if `operation.status == UVM_IS_OK`, while reporting verification errors on unexpected bus status.

### 2. In-Flight Backpressure & Flow Control Verification
The testbench configures the `md_tx_agent` in slave mode with randomized `md_tx_ready` latency. When the slave asserts backpressure (`md_tx_ready = 0`), the DUT accumulates data in the `tx_fifo` until full, which in turn stalls `cfs_ctrl` and backpressures `rx_fifo`. The scoreboard ensures that zero transactions are dropped or corrupted during backpressure transitions.

### 3. Modular VIP Architecture & Reusability
Both the APB VIP and MD Streaming VIP inherit from a clean base architecture (`uvm_ext_agent`, `uvm_ext_driver`, `uvm_ext_monitor`), enabling reusable factory overrides, standardized reset handling (`uvm_ext_reset_handler`), and independent active/passive agent instantiation.

---

## 👨‍💻 Author & Acknowledgements
* **Verification Architecture & Modularization**: Developed and verified using SystemVerilog and UVM 1.2.
* **Original RTL & Base Concept**: Inspired by Cristian Florin Slav's *Design Verification with SystemVerilog & UVM*.

