from .yellow_block import YellowBlock
from constraints import ClockConstraint, ClockGroupConstraint, PortConstraint, RawConstraint
from yaml_config import DECIMAL_WIDTH
from decimal import Decimal, InvalidOperation
from os import path, environ as env


def _matches_width(value, expected):
    text = str(value).strip()
    try:
        if text.lstrip('+-').lower().startswith(('0x', '0b')):
            return int(text, 0) == expected
        return bool(DECIMAL_WIDTH.fullmatch(text)) and Decimal(text) == expected
    except (InvalidOperation, ValueError):
        return False


class ddr4(YellowBlock):
    def initialize(self):
        try:
            # MIG's bit width (dqs width, 16-bit * 4 parallel DDR chips)
            mig_bitwidth = self.platform.conf["ddr4"]["bitwidth"]
            # TODO supporting other platforms will require more parameters be moved to the
            # the platform's YAML file (e.g., memory part, clock speeds, number of DDR banks)
        except KeyError:
            self.logger.error("Missing `ddr4: width` parameter in YAML file")
            raise

        self.ddr_clk = 'ddr4_ui_clk'
        # MIG UI c0_ddr4_app_addr[29:0] is 30 bits of 8-byte column addresses (8 GiB MIG space; RFSoC 4x2 populates 4 GiB).
        # Because ddr4_isov shifts user_addr left by 3 (app_addr = cmd_fifo_tdest << 3) to index 64-byte (512-bit) UI bursts,
        # valid non-aliasing burst user_addr values are <= 27 bits wide (user_addr[25:0] for 4 GiB on RFSoC 4x2; user_addr[26:0]
        # for 8 GiB). The Simulink gateway port remains 30 bits wide for interface compatibility.
        self.addr_width = 30
        # The mask carries a dynamic address, so check actual transactions in
        # the wrapper simulation too. Optional metadata describes useful bits.
        burst_bits = self.addr_width - 3
        if 'user_addr_width' in self.blk and not any(
                _matches_width(self.blk['user_addr_width'], n) for n in range(1, burst_bits + 1)):
            raise ValueError("DDR4 user_addr_width must be 1..27 bits (64-byte bursts)")
        self.bank_id = 0 # only support one "bank" of PL DDR

        data_width = self.blk['width']
        if not (_matches_width(data_width, 512) and _matches_width(mig_bitwidth, 64)):
            raise ValueError(
                "DDR4 requires a 512-bit user width and a 64-bit MIG width "
                f"(got {data_width!r} and {mig_bitwidth!r})"
            )

        self.data_width = 512
        self.ddr_mig_bitwidth = 64
        self.dq_dbi_width = self.ddr_mig_bitwidth // 8

        self.add_source('ddr4/ddr4_isov.sv')

    def modify_top(self,top):
        inst = top.get_instance('ddr4_isov', self.fullname+'_inst')

        inst.add_port('user_clk',       'user_clk')
        inst.add_port('sys_rst',        'sys_rst')
        inst.add_port('user_addr',      self.gateway_name('ddr4_addr'),          width=self.addr_width)
        inst.add_port('user_valid',     self.gateway_name('ddr4_vld'))
        inst.add_port('user_cmd',       self.gateway_name('ddr4_cmd'),           width=3)
        inst.add_port('user_cmd_ready', self.gateway_name('ddr4_user_cmd_ready'))
        inst.add_port('user_wr_data',   self.gateway_name('ddr4_din'),           width=self.data_width)
        inst.add_port('user_wr_mask',   self.gateway_name('ddr4_din_mask'),      width=self.ddr_mig_bitwidth)
        inst.add_port('user_rd_tdata',  self.gateway_name('ddr4_dout'),          width=self.data_width)
        inst.add_port('user_rd_tvalid', self.gateway_name('ddr4_out_vld'))
        inst.add_port('user_rd_tready', self.gateway_name('ddr4_user_rd_ready'))
        inst.add_port('ddr_fifo_ready', self.gateway_name('ddr4_ddr_fifo_ready'))

        # ddr4 physical layer connections
        inst.add_port('ddr4_c0_sys_clk_n', self.fullname + '_c0_sys_clk_n',  parent_port=True, dir='in')
        inst.add_port('ddr4_c0_sys_clk_p', self.fullname + '_c0_sys_clk_p',  parent_port=True, dir='in')
        inst.add_port('ddr4_dm_dbi_n',     self.fullname + '_ddr4_dm_dbi_n', width=self.dq_dbi_width, parent_port=True, dir='inout') # inout wire  [5 : 0] c0_ddr4_dm_dbi_n
        inst.add_port('ddr4_dq',           self.fullname + '_ddr4_dq',       width=self.ddr_mig_bitwidth, parent_port=True, dir='inout') # inout wire  [47 : 0] c0_ddr4_dq
        inst.add_port('ddr4_dqs_c',        self.fullname + '_ddr4_dqs_c',    width=self.dq_dbi_width, parent_port=True, dir='inout') # inout wire  [5 : 0] c0_ddr4_dqs_c
        inst.add_port('ddr4_dqs_t',        self.fullname + '_ddr4_dqs_t',    width=self.dq_dbi_width, parent_port=True, dir='inout') # inout wire  [5 : 0] c0_ddr4_dqs_t
        inst.add_port('ddr4_act_n',        self.fullname + '_ddr4_act_n',    parent_port=True, dir='out')                        # output wire [0 : 0] c0_ddr4_act_n
        inst.add_port('ddr4_adr',          self.fullname + '_ddr4_adr',      width=17, parent_port=True, dir='out')              # output wire [16 : 0] c0_ddr4_adr
        inst.add_port('ddr4_ba',           self.fullname + '_ddr4_ba',       width=2,  parent_port=True, dir='out')              # output wire [1 : 0] c0_ddr4_ba
        inst.add_port('ddr4_bg',           self.fullname + '_ddr4_bg',       parent_port=True, dir='out')                        # output wire [0 : 0] c0_ddr4_bg
        inst.add_port('ddr4_ck_c',         self.fullname + '_ddr4_ck_c',     parent_port=True, dir='out')                        # output wire [0 : 0] c0_ddr4_ck_c
        inst.add_port('ddr4_ck_t',         self.fullname + '_ddr4_ck_t',     parent_port=True, dir='out')                        # output wire [0 : 0] c0_ddr4_ck_t
        inst.add_port('ddr4_cke',          self.fullname + '_ddr4_cke',      parent_port=True, dir='out')                        # output wire [0 : 0] c0_ddr4_cke
        inst.add_port('ddr4_cs_n',         self.fullname + '_ddr4_cs_n',     parent_port=True, dir='out')                        # output wire [0 : 0] c0_ddr4_cs_n
        inst.add_port('ddr4_odt',          self.fullname + '_ddr4_odt',      parent_port=True, dir='out')                        # output wire [0 : 0] c0_ddr4_odt
        inst.add_port('ddr4_reset_n',      self.fullname + '_ddr4_reset_n',  parent_port=True, dir='out')


    def gen_constraints(self):
        cons= []
        ramid = f'ddr4_{self.bank_id}'
        cons.append(PortConstraint(self.fullname + '_c0_sys_clk_n',  ramid + '_sys_clk_n', iogroup_index=0))
        cons.append(PortConstraint(self.fullname + '_c0_sys_clk_p',  ramid + '_sys_clk_p', iogroup_index=0))
        cons.append(PortConstraint(self.fullname + '_ddr4_dm_dbi_n', ramid + '_dm_dbi_n',  port_index=range(self.dq_dbi_width), iogroup_index=range(self.dq_dbi_width)))
        cons.append(PortConstraint(self.fullname + '_ddr4_dq',       ramid + '_dq',        port_index=range(self.ddr_mig_bitwidth), iogroup_index=range(self.ddr_mig_bitwidth)))
        cons.append(PortConstraint(self.fullname + '_ddr4_dqs_c',    ramid + '_dqs_c',     port_index=range(self.dq_dbi_width), iogroup_index=range(self.dq_dbi_width)))
        cons.append(PortConstraint(self.fullname + '_ddr4_dqs_t',    ramid + '_dqs_t',     port_index=range(self.dq_dbi_width), iogroup_index=range(self.dq_dbi_width)))
        cons.append(PortConstraint(self.fullname + '_ddr4_act_n',    ramid + '_act_n',     iogroup_index=0))
        cons.append(PortConstraint(self.fullname + '_ddr4_adr',      ramid + '_adr',       port_index=range(17), iogroup_index=range(17)))
        cons.append(PortConstraint(self.fullname + '_ddr4_ba',       ramid + '_ba',        port_index=range(2),  iogroup_index=range(2)))
        cons.append(PortConstraint(self.fullname + '_ddr4_bg',       ramid + '_bg',        iogroup_index=0))
        cons.append(PortConstraint(self.fullname + '_ddr4_ck_c',     ramid + '_ck_c',      iogroup_index=0))
        cons.append(PortConstraint(self.fullname + '_ddr4_ck_t',     ramid + '_ck_t',      iogroup_index=0))
        cons.append(PortConstraint(self.fullname + '_ddr4_cke',      ramid + '_cke',       iogroup_index=0))
        cons.append(PortConstraint(self.fullname + '_ddr4_cs_n',     ramid + '_cs_n',      iogroup_index=0))
        cons.append(PortConstraint(self.fullname + '_ddr4_odt',      ramid + '_odt',       iogroup_index=0))
        cons.append(PortConstraint(self.fullname + '_ddr4_reset_n',  ramid + '_reset_n',   iogroup_index=0))
        cons.append(ClockGroupConstraint('pl_clk_mmcm', f'-of_objects [get_nets {self.ddr_clk}]', 'asynchronous'))

        return cons


    def gen_tcl_cmds(self):
        tcl_cmds = {}
        tcl_cmds['pre_synth'] = []
        tcl_cmds['pre_synth'] += [f'create_ip -name ddr4 -vendor xilinx.com -library ip -version 2.2 -module_name ddr4_core']
        # ddr4 ip core configuration
        tcl_cmds['pre_synth'] += ['set_property -dict [list \\']
        # TODO supporting DDR4 on other platforms will require these properties (memory part, clock period, latencies) be part of the platforms YAML file
        tcl_cmds['pre_synth'] += ['CONFIG.C0.DDR4_CasLatency {17} CONFIG.C0.DDR4_DataWidth {64} CONFIG.C0.DDR4_InputClockPeriod {4998} \\']
        tcl_cmds['pre_synth'] += ['CONFIG.C0.DDR4_MemoryPart {MT40A1G16RC-062E} CONFIG.C0.DDR4_TimePeriod {833} \\']
        tcl_cmds['pre_synth'] += ['] [get_ips %s]' % 'ddr4_core']

        return tcl_cmds

