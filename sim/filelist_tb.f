// ==============================================================================
// File:        filelist_tb.f
// Description: Testbench & VIP Filelist for CFS Data Aligner UVM Environment
// ==============================================================================

+incdir+../rtl
+incdir+../vip/uvm_ext
+incdir+../vip/apb
+incdir+../vip/apb/sequences
+incdir+../vip/md
+incdir+../vip/md/sequences
+incdir+../tb/interfaces
+incdir+../tb/ral
+incdir+../tb/env
+incdir+../tb/sequences
+incdir+../tb/tests
+incdir+../tb/top

// Interfaces
../tb/interfaces/cfs_algn_if.sv
../vip/apb/cfs_apb_if.sv
../vip/md/cfs_md_if.sv

// Packages
../vip/uvm_ext/uvm_ext_pkg.sv
../vip/apb/cfs_apb_pkg.sv
../vip/md/cfs_md_pkg.sv
../tb/ral/cfs_algn_reg_pkg.sv
../tb/env/cfs_algn_pkg.sv
../tb/tests/cfs_algn_test_pkg.sv

// Top Testbench
../tb/top/testbench.sv
