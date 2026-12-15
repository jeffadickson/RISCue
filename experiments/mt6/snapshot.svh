// MT6-011. The rotation command matches dispatch. The read result is
// discarded by the continuation on a hit, and is the MT4 mask on a miss.
wire mt67_snapshot=mt3_write && s.w.csr_addr==12'h7e4;
wire mt67_bad=mt67_snapshot && (active!=0 || mt3_pending || s.mie_global ||
    !mt4_live || |s.w.csr_value[30:0] || !s.w.e.rd_we || s.w.e.rd==0);
wire mt67_ready=mt67_snapshot && !mt67_bad;
