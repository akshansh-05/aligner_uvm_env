# ==============================================================================
# Makefile: Multi-Simulator Simulation & Coverage Flow for CFS Data Aligner UVM
# Supported Simulators: Siemens QuestaSim, Synopsys VCS, Cadence Xcelium, Vivado
# ==============================================================================

# Default settings
TOOL        ?= questa
TEST        ?= cfs_algn_test_random
SEED        ?= random
VERBOSITY   ?= UVM_MEDIUM
TOP         ?= testbench
WAVE        ?= 0
COV         ?= 0

# Directory definitions
SIM_DIR     := $(shell pwd)
WORK_DIR    := $(SIM_DIR)/work
LOG_DIR     := $(SIM_DIR)/logs

# ------------------------------------------------------------------------------
# Help Target
# ------------------------------------------------------------------------------
.PHONY: help
help:
	@echo "======================================================================="
	@echo " CFS Data Aligner UVM Simulation Flow"
	@echo "======================================================================="
	@echo " Usage: make [target] [TOOL=questa|vcs|xcelium|vivado] [TEST=<testname>]"
	@echo "                      [SEED=<random|1234>] [VERBOSITY=<UVM_NONE|LOW|MEDIUM|HIGH>]"
	@echo "                      [COV=0|1] [WAVE=0|1]"
	@echo ""
	@echo " Targets:"
	@echo "   all       : Compile design & testbench and run simulation"
	@echo "   build     : Compile design and testbench only"
	@echo "   run       : Execute simulation with specified TEST"
	@echo "   cov       : Generate functional coverage report (HTML)"
	@echo "   wave      : Open waveform viewer for generated VCD/FSDB/WLF"
	@echo "   clean     : Remove all temporary build & simulation artifacts"
	@echo ""
	@echo " Available Tests in cfs_algn_test_pkg:"
	@echo "   - cfs_algn_test_base"
	@echo "   - cfs_algn_test_reg_access"
	@echo "   - cfs_algn_test_random"
	@echo "   - cfs_algn_test_random_rx_err"
	@echo ""
	@echo " Examples:"
	@echo "   make all TOOL=questa TEST=cfs_algn_test_random"
	@echo "   make all TOOL=vcs TEST=cfs_algn_test_reg_access COV=1"
	@echo "   make all TOOL=xcelium TEST=cfs_algn_test_random_rx_err"
	@echo "======================================================================="

# ------------------------------------------------------------------------------
# Dispatcher Targets
# ------------------------------------------------------------------------------
.PHONY: all build run

all: build run

build: build_$(TOOL)
run: run_$(TOOL)

# ------------------------------------------------------------------------------
# 1. Siemens QuestaSim / ModelSim Flow
# ------------------------------------------------------------------------------
VLOG_FLAGS  := -sv -timescale "1ns/1ps" +acc=all -f filelist.f
VSIM_FLAGS  := -c -do "run -all; quit -f" +UVM_TESTNAME=$(TEST) +UVM_VERBOSITY=$(VERBOSITY)
ifeq ($(SEED), random)
    VSIM_FLAGS += -sv_seed random
else
    VSIM_FLAGS += -sv_seed $(SEED)
endif
ifeq ($(COV), 1)
    VLOG_FLAGS += +cover=bcefsx
    VSIM_FLAGS += -coverage -coverstore $(WORK_DIR)/cov_db
endif

build_questa:
	@mkdir -p $(LOG_DIR) $(WORK_DIR)
	vlib $(WORK_DIR)
	vmap work $(WORK_DIR)
	vlog -work $(WORK_DIR) $(VLOG_FLAGS) -l $(LOG_DIR)/compile.log

run_questa:
	@mkdir -p $(LOG_DIR)
	vsim -lib $(WORK_DIR) $(VSIM_FLAGS) $(TOP) -l $(LOG_DIR)/sim_$(TEST).log

# ------------------------------------------------------------------------------
# 2. Synopsys VCS Flow
# ------------------------------------------------------------------------------
VCS_FLAGS   := -sverilog -ntb_opts uvm -timescale=1ns/1ps -debug_access+all -kdb -f filelist.f -l $(LOG_DIR)/compile.log
VCS_SIM_FLAGS := +UVM_TESTNAME=$(TEST) +UVM_VERBOSITY=$(VERBOSITY) -l $(LOG_DIR)/sim_$(TEST).log
ifeq ($(SEED), random)
    VCS_SIM_FLAGS += +ntb_random_seed_automatic
else
    VCS_SIM_FLAGS += +ntb_random_seed=$(SEED)
endif
ifeq ($(COV), 1)
    VCS_FLAGS += -cm line+cond+fsm+tgl+branch+assert
    VCS_SIM_FLAGS += -cm line+cond+fsm+tgl+branch+assert -cm_dir $(WORK_DIR)/simv.vdb
endif

build_vcs:
	@mkdir -p $(LOG_DIR) $(WORK_DIR)
	vcs $(VCS_FLAGS) -o $(WORK_DIR)/simv

run_vcs:
	@mkdir -p $(LOG_DIR)
	$(WORK_DIR)/simv $(VCS_SIM_FLAGS)

# ------------------------------------------------------------------------------
# 3. Cadence Xcelium Flow
# ------------------------------------------------------------------------------
XRUN_FLAGS  := -64bit -sv -uvm -timescale 1ns/1ps -access +rwc -f filelist.f \
               +UVM_TESTNAME=$(TEST) +UVM_VERBOSITY=$(VERBOSITY) \
               -xmlibdirname $(WORK_DIR)/xcelium.d -l $(LOG_DIR)/sim_$(TEST).log
ifeq ($(SEED), random)
    XRUN_FLAGS += -svseed random
else
    XRUN_FLAGS += -svseed $(SEED)
endif
ifeq ($(COV), 1)
    XRUN_FLAGS += -coverage all -covoverwrite
endif

build_xcelium:
	@echo "Xcelium runs unified compile and elaboration."

run_xcelium:
	@mkdir -p $(LOG_DIR) $(WORK_DIR)
	xrun $(XRUN_FLAGS)

# ------------------------------------------------------------------------------
# 4. Xilinx Vivado (xsim) Flow
# ------------------------------------------------------------------------------
build_vivado:
	@mkdir -p $(LOG_DIR) $(WORK_DIR)
	xvlog -sv -f filelist.f -L uvm -log $(LOG_DIR)/compile.log
	xelab $(TOP) -s $(TOP)_sim -L uvm -log $(LOG_DIR)/elab.log

run_vivado:
	@mkdir -p $(LOG_DIR)
	xsim $(TOP)_sim -R --testplusarg UVM_TESTNAME=$(TEST) --testplusarg UVM_VERBOSITY=$(VERBOSITY) -log $(LOG_DIR)/sim_$(TEST).log

# ------------------------------------------------------------------------------
# Coverage Reports
# ------------------------------------------------------------------------------
.PHONY: cov
cov:
ifeq ($(TOOL), questa)
	vcover report -html -output $(WORK_DIR)/cov_html $(WORK_DIR)/cov_db
	@echo "Coverage report generated at $(WORK_DIR)/cov_html/index.html"
else ifeq ($(TOOL), vcs)
	urg -dir $(WORK_DIR)/simv.vdb -format both -report $(WORK_DIR)/urgReport
	@echo "Coverage report generated at $(WORK_DIR)/urgReport/dashboard.html"
else ifeq ($(TOOL), xcelium)
	imc -load $(WORK_DIR)/cov_work/scope/test -html -out $(WORK_DIR)/cov_html
	@echo "Coverage report generated at $(WORK_DIR)/cov_html/index.html"
endif

# ------------------------------------------------------------------------------
# Waveform Viewer
# ------------------------------------------------------------------------------
.PHONY: wave
wave:
ifeq ($(TOOL), questa)
	vsim -view vsim.wlf
else ifeq ($(TOOL), vcs)
	dve -vpd vcdplus.vpd &
else
	gtkwave dump.vcd &
endif

# ------------------------------------------------------------------------------
# Clean
# ------------------------------------------------------------------------------
.PHONY: clean
clean:
	@rm -rf work logs *.log *.jou *.pb *.wlf *.vcd *.vpd *.fsdb *.vdb urgReport cov_html xcelium.d .simvision xsim.dir DVEfiles
	@echo "Cleaned all build, simulation, log, and coverage artifacts."
