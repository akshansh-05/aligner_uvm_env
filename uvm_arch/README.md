# UVM Testbench Architecture

This directory contains the structural architecture of the **UVM 1.2 Verification Environment** for the Configurable Streaming Data Aligner.

---

## 🏛 Testbench Block Hierarchy

![UVM Testbench Architecture](uvm_tb_architecture.png)

---

## 🔍 Component Breakdown & Data Flow

### 1. **Testbench Top & Tests**
* **`testbench.sv`**: SystemVerilog top-level wrapper instantiating the DUT (`cfs_aligner`), clock/reset generation, interface instances (`cfs_apb_if`, `cfs_md_if` RX/TX), and binding interfaces into `uvm_config_db`.
* **`Test(s)`**: Directs test execution, configures environmental parameters, and starts top-level virtual sequences.

### 2. **Verification IPs (Agents)**
* **`RX Agent` (Master Mode)**:
  * **Driver**: Drives unaligned streaming transactions onto the DUT's `md_rx` interface.
  * **Monitor**: Collects observed input transactions and broadcasts them via analysis ports to the **Golden Reference Model** and **Scoreboard**.
  * **Coverage**: Tracks input packet dimensions, offsets, and timing.
* **`APB Agent` (Master Mode)**:
  * **Driver**: Drives APB3 read/write cycles to the register interface.
  * **Monitor**: Collects APB bus transfers and feeds them to the **Predictor** and **Register Model**.
* **`TX Agent` (Slave Mode)**:
  * **Driver**: Consumes aligned transactions from the DUT's `md_tx` interface and injects randomized backpressure delays (`md_tx_ready`).
  * **Monitor**: Observes output packets and broadcasts them to the **Scoreboard**.

### 3. **RAL, Predictor & Reference Model**
* **`Predictor` (`cfs_algn_reg_predictor`)**: Intercepts monitored APB transactions, checks for access violations (`pslverr`), and updates the **Register Model** (`cfs_algn_reg_block`) mirror.
* **`Model` (`cfs_algn_model`)**: Software reference model containing the register model. Simulates hardware alignment logic, byte packing, drop counter calculations, and FIFO watermarks to produce golden expected transactions.

### 4. **Scoreboard & Coverage**
* **`Scoreboard` (`cfs_algn_scoreboard`)**: Compares incoming monitor transactions against expected transactions from the reference model. Performs cycle-accurate data integrity and ordering checks.
* **`Coverage` (`cfs_algn_coverage`)**: Measures cross-coverage between register settings, FIFO fill levels, and streaming packet parameters.
