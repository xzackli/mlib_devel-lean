from .yellow_block import YellowBlock
from .yellow_block_typecodes import *
from memory import Register
from constraints import RawConstraint

class sw_reg(YellowBlock):
    def initialize(self):
        '''
        This function is called by YellowBlocks __init__ method.
        We could override __init__ here, but this seems a little
        bit more user friendly.
        '''
        self.typecode = TYPECODE_SWREG
        self.platform_support = 'all'
        bus_clk = 'axil_clk' if self.platform.mmbus_architecture[0] == 'AXI4-Lite' else 'wb_clk'
        self.requires.append(bus_clk)
        if not hasattr(self, 'init_val'):
            self.init_val = 0
        if self.blk['io_dir'] == 'To Processor':
            self.add_source('wb_register_simulink2ppc')
        elif self.blk['io_dir'] == 'From Processor':
            # Older peripheral files can contain a literal hex string.
            if isinstance(self.init_val, str):
                self.init_val = int(self.init_val, 16)
            self.add_source('wb_register_ppc2simulink')

    def modify_top(self,top):
        if self.blk['io_dir'] == 'To Processor':
            if self.platform.mmbus_architecture[0] == 'AXI4-Lite':
                # Inst a module that sits on clock crossing boundary
                module = 'cdc_synchroniser'
                top.add_axi4lite_interface(regname=self.unique_name, mode='r', nbytes=4, typecode=self.typecode)
                inst = top.get_instance(entity=module, name=self.fullname)
                inst.add_parameter('G_BUS_WIDTH', value=32)
                inst.add_port('IP_CLK',       signal='axil_clk', parent_sig=False)
                inst.add_port('IP_RESET',     signal='axil_rst', parent_sig=False)                
                inst.add_port('IP_BUS_VALID', signal='1\'b1', parent_sig=False)
                inst.add_port('IP_BUS',       signal=self.exact_gateway_name('user_data_in'), width=32, parent_sig=True)
                inst.add_port('OP_BUS',       signal='%s_%s_in' % (self.blocktype, self.unique_name), width=32, parent_sig=True)
            else:
                module = 'wb_register_simulink2ppc'
                inst = top.get_instance(entity=module, name=self.fullname)
                inst.add_wb_interface(regname=self.unique_name, mode='r', nbytes=4, typecode=self.typecode)
                inst.add_port('user_clk', signal='user_clk', parent_sig=False)
                inst.add_port('user_data_in', signal=self.exact_gateway_name('user_data_in'), width=32)
        elif self.blk['io_dir'] == 'From Processor':
            if self.platform.mmbus_architecture[0] == 'AXI4-Lite':
                # Inst a module that sits on clock crossing boundary
                module = 'cdc_synchroniser'
                top.add_axi4lite_interface(regname=self.unique_name, mode='rw', nbytes=4, default_val=self.init_val, typecode=self.typecode)
                inst = top.get_instance(entity=module, name=self.fullname)
                inst.add_parameter('G_BUS_WIDTH', value=32)
                inst.add_parameter('G_OP_INITIAL_VAL', value="32'h%x" % self.init_val)
                inst.add_port('IP_CLK',       signal='user_clk', parent_sig=False)
                inst.add_port('IP_RESET',     signal='user_rst', parent_sig=False)
                inst.add_port('IP_BUS_VALID', signal='%s_%s_out_we' % (self.blocktype, self.unique_name), parent_sig=False)
                inst.add_port('OP_BUS',       signal=self.exact_gateway_name('user_data_out'), width=32, parent_sig=True)
                inst.add_port('IP_BUS',       signal='%s_%s_out'%(self.blocktype, self.unique_name), width=32, parent_sig=True)

            else:
                module = 'wb_register_ppc2simulink'
                inst = top.get_instance(entity=module, name=self.fullname)
                inst.add_parameter('INIT_VAL', "32'h%x"%self.init_val)
                inst.add_wb_interface(regname=self.unique_name, mode='rw', nbytes=4, typecode=self.typecode)
                inst.add_port('user_clk', signal='user_clk', parent_sig=False)
                inst.add_port('user_data_out', signal=self.exact_gateway_name('user_data_out'), width=32)

    def gen_constraints(self):
        if self.blk['io_dir'] == 'From Processor' and self.platform.mmbus_architecture[0] != 'AXI4-Lite':
            rate_mhz = float(getattr(self.platform, 'user_clk_rate', 100.0) or 100.0)
            user_period_ns = (1000.0 / rate_mhz) if rate_mhz > 0.0 else 10.0
            max_delay_ns = max(1.0, min(8.0, user_period_ns))
            return [
                RawConstraint(
                    'set_max_delay -datapath_only -from [get_cells -quiet {%s/cdc_data_reg[*]}] -to [get_cells -quiet {%s/user_data_out_reg_reg[*]}] %.3f'
                    % (self.fullname, self.fullname, max_delay_ns)
                ),
                RawConstraint(
                    'set_false_path -from [get_cells -quiet {%s/req_toggle_reg}] -to [get_cells -quiet {%s/req_sync1_reg}]'
                    % (self.fullname, self.fullname)
                ),
                RawConstraint(
                    'set_false_path -from [get_cells -quiet {%s/seen_toggle_reg}] -to [get_cells -quiet {%s/ack_sync1_reg}]'
                    % (self.fullname, self.fullname)
                ),
            ]
        return []
