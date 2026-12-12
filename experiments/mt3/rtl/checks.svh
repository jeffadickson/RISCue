// Prevent bootstrap writes from overriding a committed scheduling result.
// 0x7c9 is readable only in the kernel with a result pending.
if (mt3_invalid ||
    (mt3_write && s.w.csr_addr>=12'h7c0 && s.w.csr_addr<=12'h7c5 &&
     (launched || mt3_pending)) ||
    ((mt3_priority || mt3_dispatch) && active!=0) ||
    (mt3_consume && selected!=mt3_previous)) n.fatal=1;
if (mt3_write && s.w.csr_addr==12'h7c2 &&
    (s.w.csr_value==0 || s.w.csr_value[3:0]!=0)) n.fatal=1;
if (mt3_write && s.w.csr_addr==12'h7c1 && selected!=0 &&
    !(has_sp[selected] && has_gp[selected] && has_tp[selected])) n.fatal=1;
