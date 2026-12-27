# plant.py <rtl dir> <out dir>: plants one bug at a time in a copy of the RTL; prints name and configuration (d, s)
import sys,shutil
R,O=sys.argv[1:3]
C='five_sipp_esr_core.sv'; S='common/five_sipp_esr_csr.sv'; P='common/five_sipp_esr_pmp.sv'
B=[('epc_irq','s',C,"tq_epc   <= ex_trap ? idex_pc  : ex_next_pc;","tq_epc   <= idex_pc;"),
('mprv','s',S,"(U_MODE && mstatus[17]) ? (mstatus[12:11]==2'b11) : (priv==2'b11)","(priv==2'b11)"),
('tor_end','s',P,"(aw >= pa_prev) && (aw < pa)","(aw >= pa_prev) && (aw <= pa)"),
('irq_prio','d',S,"(mip[3]  & mie[3])  ? 4'd3  : 4'd7","(mip[7]  & mie[7])  ? 4'd7  : 4'd3"),
('vector','d',S,"{26'd0, irq_cause, 2'b00}","{25'd0, irq_cause, 3'b000}"),
('instret_trap','d',C,"wire ex_retire  = ex_v && !md_stall && !to_debug_now && !mem_beat_stall &&\n                    !ex_trap;","wire ex_retire  = ex_v && !md_stall && !to_debug_now && !mem_beat_stall;"),
('tw','s',C,"wfi_priv_fault  = priv_low && mstatus_tw &&","wfi_priv_fault  = 1'b0 && mstatus_tw &&"),
('pmp_second','s',C,"wire [XLEN-1:0] ls_chk = pmp_b2 ? {ls_next, 2'b00} : ls_addr;","wire [XLEN-1:0] ls_chk = ls_addr;"),
('mret_mpie','s',S,"mstatus[MIE_BIT]  <= mstatus[MPIE_BIT];","mstatus[MIE_BIT]  <= 1'b1;"),
('sc_always','d',C,"wire             sc_ok   = resv_valid &&","wire             sc_ok   = 1'b1 &&")]
for n,c,f,a,b in B:
    s=open(f'{R}/{f}').read()
    if s.count(a)!=1: print('NOT_PLANTED',n,s.count(a),file=sys.stderr); continue
    shutil.copytree(R,f'{O}/{n}',dirs_exist_ok=True); open(f'{O}/{n}/{f}','w').write(s.replace(a,b)); print(n,c)
