`ifndef CFS_ALGN_COVERAGE_SV
    `define CFS_ALGN_COVERAGE_SV

    `uvm_analysis_imp_decl(_in_split_info)

    class cfs_algn_coverage extends uvm_component implements uvm_ext_reset_handler;
        covergroup split_info with function sample(cfs_algn_split_info info);
            option.per_instance = 1;

            ctrl_offset : coverpoint info.ctrl_offset {
                option.comment = "Value of `CTRL.OFFSET`";
                bins values[] = {[0:3]};
            }

            ctrl_size : coverpoint info.ctrl_size {
                option.comment = "Value of `CTRL.SIZE`";
                bins values[] = {[1:4]};
            }
            md_offset : coverpoint info.md_offset {
                option.comment = "Value of the MD transaction offset";
                bins values[] = {[0:3]};
            }
            md_size : coverpoint info.md_size {
                option.comment = "Value of the MD transaction size";
                bins values[] = {[1:4]};
            }
            num_bytes_needed : coverpoint info.num_bytes_needed {
                option.comment = "Number of bytes needed during the split";
                bins values[] = {[1:3]};
            }

            all : cross ctrl_offset, ctrl_size, md_offset, md_size, num_bytes_needed {
                ignore_bins ignore_ctrl =   (binsof(ctrl_offset) intersect {0} && binsof(ctrl_size) intersect {3}) ||
                                            (binsof(ctrl_offset) intersect {1} && binsof(ctrl_size) intersect {2, 3, 4}) ||
                                            (binsof(ctrl_offset) intersect {2} && binsof(ctrl_size) intersect {3, 4}) ||
                                            (binsof(ctrl_offset) intersect {3} && binsof(ctrl_size) intersect {2, 3, 4});

                // TODO: Other combinations should be ignored from this cross
            }
        endgroup // split_info

        // Analysis implementation port for the split information from the model
        uvm_analysis_imp_in_split_info#(cfs_algn_split_info, cfs_algn_coverage) port_in_split_info;

        `uvm_component_utils(cfs_algn_coverage)
        
        function new(string name = "", uvm_component parent);
            super.new(name, parent);

            port_in_split_info = new("port_in_split_info", this);

            split_info = new();
            split_info.set_inst_name($sformatf("%0s_%0s", get_full_name(), "split_info"));
        endfunction // new()

        virtual function void handle_reset(uvm_phase phase);
                        
        endfunction // handle_reset()

        virtual function void write_in_split_info(cfs_algn_split_info info);
            split_info.sample(info);            
        endfunction // write_in_split_info()

        // Function to print the coverage information
        virtual function string coverage2string();
            string result = {
                $sformatf("\nsplit_info         : %03.2f%%", split_info.get_inst_coverage()),
                $sformatf("\nctrl_offset        : %03.2f%%", split_info.ctrl_offset.get_inst_coverage()),
                $sformatf("\nctrl_size          : %03.2f%%", split_info.ctrl_size.get_inst_coverage()),
                $sformatf("\nmd_offset          : %03.2f%%", split_info.md_offset.get_inst_coverage()),
                $sformatf("\nmd_size            : %03.2f%%", split_info.md_size.get_inst_coverage()),
                $sformatf("\nnum_bytes_needed   : %03.2f%%", split_info.num_bytes_needed.get_inst_coverage()),
                $sformatf("\nall                : %03.2f%%", split_info.all.get_inst_coverage())
            };
            
            return result;
        endfunction // coverage2string()

        virtual function void report_phase(uvm_phase phase);
            super.report_phase(phase);

            `uvm_info("COVERAGE", $sformatf("Coverage: %0s", coverage2string()), UVM_DEBUG)            
        endfunction // report_phase()
    endclass // cfs_algn_coverage
`endif // CFS_ALGN_COVERAGE_SV
