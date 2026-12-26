// ============================================================================
// five_sipp_es_csr.sv — M+S+U CSR file with trap/delegation, PMP CSRs, HPM counters.
//
// CSRs implemented:
//   M-mode: mstatus, misa, medeleg, mideleg, mie, mtvec, mscratch, mepc,
//           mcause, mtval, mip, mcycle/h, minstret/h, mhartid, mvendorid, marchid
//   S-mode: sstatus, sie, stvec, sscratch, sepc, scause, stval, sip, satp(=0)
//   PMP   : pmpcfg0..1 (4 bytes each), pmpaddr0..7
//   HPM   : mhpmcounter3..mhpmcounter6 (incremented every instret)
//
// Trap routing
//   should_deleg = (priv != M) && (cause delegated in medeleg / mideleg)
//   if should_deleg → S-mode trap; else M-mode trap.
// ============================================================================

`default_nettype none

module five_sipp_es_csr
  import five_sipp_es_pkg::*;
#(parameter HART_ID = 0)
(
  input  wire logic        clk, rst,

  // EX-stage CSR read/write
  input  wire logic        csr_we,
  input  wire logic [11:0] csr_addr,
  input  wire logic [2:0]  csr_op,
  input  wire logic [31:0] csr_wdata,
  output logic [31:0] csr_rdata,
  output logic        csr_illegal,

  // Trap interface
  input  wire logic        trap_en,
  input  wire logic [31:0] trap_cause,
  input  wire logic [31:0] trap_pc,
  input  wire logic [31:0] trap_tval,
  output logic [31:0] tvec_out,

  // MRET / SRET
  input  wire logic        mret_en,
  input  wire logic        sret_en,
  output logic [31:0] epc_out,         // muxed: mepc on MRET, sepc on SRET, tvec on trap (caller chooses)

  // External interrupts
  input  wire logic        mtip, msip, meip,
  input  wire logic        seip,             // external S-mode (PLIC routed to S)
  output logic        int_pending,
  output logic [31:0] int_cause,
  output logic        wfi_wake,         // some interrupt is pending AND enabled in mie
  output logic        tvm_out, tsr_out, tw_out,   // mstatus.TVM / TSR / TW

  // ----- CLIC (Core-Local Interrupt Controller) interface -----
  input  wire logic        clic_irq,         // CLIC offers a (level-gated) interrupt
  input  wire logic [3:0]  clic_id,          // its id
  input  wire logic [7:0]  clic_level,       // its level
  output logic [7:0]  mil_out,          // core's current running interrupt level
  output logic [31:0] mtvt_out,         // CLIC vector-table base (mtvt CSR)
  // The core asserts clic_trap_en for one accept cycle, passing the accepted
  // id/level so the CSR can push the level stack and latch mepc/mcause.
  input  wire logic        clic_trap_en,
  input  wire logic [3:0]  clic_trap_id,
  input  wire logic [7:0]  clic_trap_level,

  // Counters: +1 when an instruction leaves EX without a trap (every trap is
  // resolved in EX, so it is then certain to retire).
  input  wire logic        instret_inc,

  // PMP outputs to PMP unit
  // (packed: Icarus 12 does not propagate unpacked-array output ports)
  output logic [PMP_N-1:0][7:0]  pmpcfg_out,
  output logic [PMP_N-1:0][31:0] pmpaddr_out,

  // Privilege
  output priv_t       data_priv_out,   // privilege of loads/stores (mstatus.MPRV)
  output logic        pmp_active,      // the PMP can deny a load/store right now
  output logic        mie_out,         // mstatus.MIE
  output priv_t       priv_out
);

  // --------------------------------------------------------------------------
  // CSR address map
  // --------------------------------------------------------------------------
  localparam ADDR_SSTATUS    = 12'h100;
  localparam ADDR_SIE        = 12'h104;
  localparam ADDR_STVEC      = 12'h105;
  localparam ADDR_SSCRATCH   = 12'h140;
  localparam ADDR_SEPC       = 12'h141;
  localparam ADDR_SCAUSE     = 12'h142;
  localparam ADDR_STVAL      = 12'h143;
  localparam ADDR_SIP        = 12'h144;
  localparam ADDR_SATP       = 12'h180;

  localparam ADDR_MSTATUS    = 12'h300;
  localparam ADDR_MISA       = 12'h301;
  localparam ADDR_MEDELEG    = 12'h302;
  localparam ADDR_MIDELEG    = 12'h303;
  localparam ADDR_MIE        = 12'h304;
  localparam ADDR_MTVEC      = 12'h305;
  localparam ADDR_MTVT       = 12'h307;   // CLIC vector-table base
  localparam ADDR_MSCRATCH   = 12'h340;
  localparam ADDR_MEPC       = 12'h341;
  localparam ADDR_MCAUSE     = 12'h342;
  localparam ADDR_MTVAL      = 12'h343;
  localparam ADDR_MIP        = 12'h344;

  localparam ADDR_PMPCFG0    = 12'h3A0;
  localparam ADDR_PMPCFG1    = 12'h3A1;
  localparam ADDR_PMPADDR0   = 12'h3B0;

  localparam ADDR_MCYCLE     = 12'hB00;
  localparam ADDR_MINSTRET   = 12'hB02;
  localparam ADDR_MHPM3      = 12'hB03;
  localparam ADDR_MHPM6      = 12'hB06;
  localparam ADDR_MCYCLEH    = 12'hB80;
  localparam ADDR_MINSTRETH  = 12'hB82;
  localparam ADDR_MHPM3H     = 12'hB83;
  localparam ADDR_MHPM6H     = 12'hB86;

  localparam ADDR_SCOUNTEREN = 12'h106;
  localparam ADDR_MCOUNTEREN = 12'h306;
  localparam ADDR_CYCLE      = 12'hC00;
  localparam ADDR_INSTRET    = 12'hC02;
  localparam ADDR_CYCLEH     = 12'hC80;
  localparam ADDR_INSTRETH   = 12'hC82;

  localparam ADDR_MHARTID    = 12'hF14;
  localparam ADDR_MVENDORID  = 12'hF11;
  localparam ADDR_MARCHID    = 12'hF12;
  localparam ADDR_MIMPID     = 12'hF13;

  // mstatus writable mask
  //   bit  1 SIE
  //   bit  3 MIE
  //   bit  5 SPIE
  //   bit  7 MPIE
  //   bit  8 SPP   (1 bit)
  //   bit [12:11] MPP
  //   bit 19 MXR   — ignored (no MMU) but writable; SUM is read-only 0
  //   bit 20 TVM, bit 21 TW, bit 22 TSR (enforced in five_sipp_es_core)
  //   bit 17 MPRV  (loads/stores use the privilege in MPP)
  localparam logic [31:0] MSTATUS_WMASK   = 32'h007A_19AA;
  // sstatus view bits
  localparam logic [31:0] SSTATUS_RMASK   = 32'h0008_0122;
  localparam logic [31:0] SSTATUS_WMASK   = 32'h0008_0122;

  // MISA: RV32IMAC + S + U = bit30(MXL=1), bit20(U), bit18(S), bit12(M),
  // bit8(I), bit2(C), bit0(A).  misa is read-only: C is always enabled.
  localparam logic [31:0] MISA_VAL  = 32'h4014_1105;

  // --------------------------------------------------------------------------
  // CSR registers
  // --------------------------------------------------------------------------
  logic [31:0] mstatus_r;
  logic [31:0] medeleg_r;
  logic [31:0] mideleg_r;
  logic [31:0] mie_r;
  logic [31:0] mtvec_r;
  logic [31:0] mtvt_r;                 // CLIC vector-table base
  logic [31:0] mscratch_r;
  logic [31:0] mepc_r;
  logic [31:0] mcause_r;
  logic [31:0] mtval_r;

  logic [31:0] stvec_r;
  logic [31:0] sscratch_r;
  logic [31:0] sepc_r;
  logic [31:0] scause_r;
  logic [31:0] stval_r;

  // counter enables for S/U-mode: only CY (bit 0) and IR (bit 2) exist
  logic [2:0]  mcounteren_r, scounteren_r;
  localparam logic [2:0] COUNTEREN_MASK = 3'b101;

  logic [63:0] mcycle_r;
  logic [63:0] minstret_r;
  logic [63:0] mhpm3_r;        // HPM events 3..6 (we count instret here)
  logic [63:0] mhpm4_r;
  logic [63:0] mhpm5_r;
  logic [63:0] mhpm6_r;

  logic [7:0]  pmpcfg_r  [0:PMP_N-1];
  logic [31:0] pmpaddr_r [0:PMP_N-1];

  priv_t       priv_r;

  // --------------------------------------------------------------------------
  // CLIC running-interrupt-level stack.
  //   mil_r        = current running interrupt level (0 = thread/no handler)
  //   mil_stack_r  = saved levels for nesting; sp points at next free slot.
  // On a CLIC accept we push mil_r and set mil_r = accepted level; on MRET we
  // pop.  Depth 8 is far more nesting than any test needs.
  // --------------------------------------------------------------------------
  localparam int MIL_DEPTH = 8;
  logic [7:0]  mil_r;
  logic [7:0]  mil_stack_r [0:MIL_DEPTH-1];
  logic [3:0]  mil_sp_r;               // stack pointer (points to next free)
  assign mil_out = mil_r;

  // --------------------------------------------------------------------------
  // mip wire from input signals
  //   bit  1 SSIP, 3 MSIP, 5 STIP, 7 MTIP, 9 SEIP, 11 MEIP
  // --------------------------------------------------------------------------
  //   SSIP (bit 1) and STIP (bit 5) are software-writable: M-mode through mip,
  //   S-mode SSIP through sip when delegated.  (Previously they were hard-wired
  //   to 0, so a supervisor software interrupt could never be raised.)
  logic [31:0] mip_comb;
  logic [31:0] mip_sw_r;
  localparam logic [31:0] MIP_SW_MASK = 32'h0000_0022;
  always_comb begin
    mip_comb = mip_sw_r & MIP_SW_MASK;
    mip_comb[3]  = msip;
    mip_comb[7]  = mtip;
    mip_comb[9]  = seip;
    mip_comb[11] = meip;
  end

  // --------------------------------------------------------------------------
  // CSR read — returns value BEFORE applying any write this cycle
  // --------------------------------------------------------------------------
  logic [31:0] sstatus_r;
  always_comb sstatus_r = mstatus_r & SSTATUS_RMASK;

  // counter visible at the current privilege: S needs mcounteren, U needs both
  wire [2:0] cnt_ok = {3{priv_r == PRIV_M}} |
                      (mcounteren_r & ({3{priv_r == PRIV_S}} | scounteren_r));

  logic [31:0] sie_r, sip_r;
  always_comb sie_r = mie_r       & mideleg_r;
  always_comb sip_r = mip_comb    & mideleg_r;

  always_comb begin
    csr_illegal = 1'b0;
    case (csr_addr)
      ADDR_SSTATUS  : csr_rdata = sstatus_r;
      ADDR_SIE      : csr_rdata = sie_r;
      ADDR_STVEC    : csr_rdata = stvec_r;
      ADDR_SSCRATCH : csr_rdata = sscratch_r;
      ADDR_SEPC     : csr_rdata = sepc_r;
      ADDR_SCAUSE   : csr_rdata = scause_r;
      ADDR_STVAL    : csr_rdata = stval_r;
      ADDR_SIP      : csr_rdata = sip_r;
      ADDR_SATP     : csr_rdata = 32'h0;

      ADDR_MSTATUS  : csr_rdata = mstatus_r;
      ADDR_MISA     : csr_rdata = MISA_VAL;
      ADDR_MEDELEG  : csr_rdata = medeleg_r;
      ADDR_MIDELEG  : csr_rdata = mideleg_r;
      ADDR_MIE      : csr_rdata = mie_r;
      ADDR_MTVEC    : csr_rdata = mtvec_r;
      ADDR_MTVT     : csr_rdata = mtvt_r;
      ADDR_MSCRATCH : csr_rdata = mscratch_r;
      ADDR_MEPC     : csr_rdata = mepc_r;
      ADDR_MCAUSE   : csr_rdata = mcause_r;
      ADDR_MTVAL    : csr_rdata = mtval_r;
      ADDR_MIP      : csr_rdata = mip_comb;

      ADDR_PMPCFG0  : csr_rdata = {pmpcfg_r[3], pmpcfg_r[2], pmpcfg_r[1], pmpcfg_r[0]};
      ADDR_PMPCFG1  : csr_rdata = {pmpcfg_r[7], pmpcfg_r[6], pmpcfg_r[5], pmpcfg_r[4]};

      12'h3B0       : csr_rdata = pmpaddr_r[0];
      12'h3B1       : csr_rdata = pmpaddr_r[1];
      12'h3B2       : csr_rdata = pmpaddr_r[2];
      12'h3B3       : csr_rdata = pmpaddr_r[3];
      12'h3B4       : csr_rdata = pmpaddr_r[4];
      12'h3B5       : csr_rdata = pmpaddr_r[5];
      12'h3B6       : csr_rdata = pmpaddr_r[6];
      12'h3B7       : csr_rdata = pmpaddr_r[7];

      ADDR_MCYCLE   : csr_rdata = mcycle_r[31:0];
      ADDR_MCYCLEH  : csr_rdata = mcycle_r[63:32];
      ADDR_MINSTRET : csr_rdata = minstret_r[31:0];
      ADDR_MINSTRETH: csr_rdata = minstret_r[63:32];
      ADDR_MHPM3    : csr_rdata = mhpm3_r[31:0];
      ADDR_MHPM3H   : csr_rdata = mhpm3_r[63:32];
      12'hB04       : csr_rdata = mhpm4_r[31:0];
      12'hB84       : csr_rdata = mhpm4_r[63:32];
      12'hB05       : csr_rdata = mhpm5_r[31:0];
      12'hB85       : csr_rdata = mhpm5_r[63:32];
      ADDR_MHPM6    : csr_rdata = mhpm6_r[31:0];
      ADDR_MHPM6H   : csr_rdata = mhpm6_r[63:32];

      ADDR_MCOUNTEREN: csr_rdata = {29'h0, mcounteren_r};
      ADDR_SCOUNTEREN: csr_rdata = {29'h0, scounteren_r};
      // Zicntr: read-only views, enabled per privilege level. `time` is not
      // implemented: it traps, so that firmware can emulate it from the CLINT.
      ADDR_CYCLE    : begin csr_rdata = mcycle_r[31:0];    csr_illegal = !cnt_ok[0]; end
      ADDR_CYCLEH   : begin csr_rdata = mcycle_r[63:32];   csr_illegal = !cnt_ok[0]; end
      ADDR_INSTRET  : begin csr_rdata = minstret_r[31:0];  csr_illegal = !cnt_ok[2]; end
      ADDR_INSTRETH : begin csr_rdata = minstret_r[63:32]; csr_illegal = !cnt_ok[2]; end

      ADDR_MHARTID  : csr_rdata = 32'(HART_ID);
      ADDR_MVENDORID: csr_rdata = 32'h0;
      ADDR_MARCHID  : csr_rdata = 32'h0;
      ADDR_MIMPID   : csr_rdata = 32'h0001_0000;  // 'five_sipp_es v1'

      default       : begin
        csr_rdata = 32'h0;
        // Implemented as read-only zero; everything else does not exist and traps.
        csr_illegal = !((csr_addr == 12'h10A) ||                                   // senvcfg
                        (csr_addr == 12'h30A) ||                                   // menvcfg
                        (csr_addr == 12'h310) || (csr_addr == 12'h31A) ||          // mstatush, menvcfgh
                        (csr_addr == 12'h320) ||                                   // mcountinhibit
                        (csr_addr >= 12'h323 && csr_addr <= 12'h33F) ||            // mhpmevent3..31
                        (csr_addr >= 12'hB07 && csr_addr <= 12'hB1F) ||            // mhpmcounter7..31
                        (csr_addr >= 12'hB87 && csr_addr <= 12'hB9F) ||
                        (csr_addr == 12'h3A2) || (csr_addr == 12'h3A3) ||          // pmpcfg2..3
                        (csr_addr >= 12'h3B8 && csr_addr <= 12'h3BF) ||            // pmpaddr8..15
                        (csr_addr >= 12'h7A0 && csr_addr <= 12'h7A3) ||            // tselect, tdata1..3: no triggers
                        (csr_addr == 12'hF15));                                    // mconfigptr
      end
    endcase
  end

  // Effective write data and the new value after applying CSR op
  logic [31:0] wdata_eff, csr_new;
  always_comb begin
    wdata_eff = (csr_op[2]) ? {27'b0, csr_wdata[4:0]} : csr_wdata;
    case (csr_op)
      CSR_RW,  CSR_RWI : csr_new = wdata_eff;
      CSR_RS,  CSR_RSI : csr_new = csr_rdata | wdata_eff;
      CSR_RC,  CSR_RCI : csr_new = csr_rdata & ~wdata_eff;
      default          : csr_new = csr_rdata;
    endcase
  end

  // --------------------------------------------------------------------------
  // Delegation decision
  //   For exceptions: medeleg bit indexed by cause[4:0] determines S-mode delivery.
  //   For interrupts: mideleg bit at cause[3:0] does the same.
  // --------------------------------------------------------------------------
  logic        is_int;
  logic [4:0]  cause_idx_exc;
  logic [3:0]  cause_idx_int;
  logic        deleg_to_s;

  always_comb begin
    is_int        = trap_cause[31];
    cause_idx_exc = trap_cause[4:0];
    cause_idx_int = trap_cause[3:0];
    if (priv_r == PRIV_M) begin
      deleg_to_s = 1'b0;
    end else if (is_int) begin
      deleg_to_s = mideleg_r[cause_idx_int];
    end else begin
      deleg_to_s = medeleg_r[cause_idx_exc];
    end
  end

  // --------------------------------------------------------------------------
  // tvec/epc outputs for the pipeline
  // --------------------------------------------------------------------------
  logic [31:0] mtvec_base, stvec_base;
  always_comb mtvec_base = {mtvec_r[31:2], 2'b00};
  always_comb stvec_base = {stvec_r[31:2], 2'b00};

  always_comb begin
    if (trap_en) begin
      if (deleg_to_s) begin
        if (stvec_r[1:0] == 2'b01 && is_int)
          tvec_out = stvec_base + {24'h0, cause_idx_int, 2'b00};
        else
          tvec_out = stvec_base;
      end else begin
        if (mtvec_r[1:0] == 2'b01 && is_int)
          tvec_out = mtvec_base + {24'h0, cause_idx_int, 2'b00};
        else
          tvec_out = mtvec_base;
      end
    end else begin
      tvec_out = mtvec_base;   // not really used unless trap_en
    end
  end

  // EPC output selected by the pipeline based on mret_en / sret_en
  always_comb begin
    if      (mret_en) epc_out = mepc_r;
    else if (sret_en) epc_out = sepc_r;
    else              epc_out = 32'h0;
  end

  // --------------------------------------------------------------------------
  // Interrupt detection — M-mode interrupts (MIE bits & enable), and S-mode
  // interrupts when current priv ≤ S.
  // --------------------------------------------------------------------------
  logic [31:0] m_active, s_active;
  always_comb begin
    m_active = mip_comb & mie_r & ~mideleg_r;
    s_active = mip_comb & mie_r &  mideleg_r;
  end

  logic m_globally_enabled, s_globally_enabled;
  always_comb begin
    // M-mode interrupts always taken when priv<M, or when priv==M and MIE=1
    m_globally_enabled = (priv_r != PRIV_M) || mstatus_r[3];
    // S-mode interrupts taken when priv<S, or when priv==S and SIE=1
    s_globally_enabled = (priv_r == PRIV_U) ||
                         ((priv_r == PRIV_S) && mstatus_r[1]);
  end

  always_comb begin
    int_pending = 1'b0;
    int_cause   = 32'h0;
    // Standard priority MEI > MSI > MTI > SEI > SSI > STI within each level
    // (an M-level SSIP/STIP/SEIP used to set int_pending with cause 0).
    if (m_globally_enabled && (|m_active)) begin
      int_pending = 1'b1;
      if      (m_active[11]) int_cause = CAUSE_INT_MEXT;
      else if (m_active[3])  int_cause = CAUSE_INT_MSW;
      else if (m_active[7])  int_cause = CAUSE_INT_MTIMER;
      else if (m_active[9])  int_cause = CAUSE_INT_SEXT;
      else if (m_active[1])  int_cause = CAUSE_INT_SSW;
      else                   int_cause = CAUSE_INT_STIMER;
    end else if (s_globally_enabled && (|s_active)) begin
      int_pending = 1'b1;
      if      (s_active[9])  int_cause = CAUSE_INT_SEXT;
      else if (s_active[1])  int_cause = CAUSE_INT_SSW;
      else                   int_cause = CAUSE_INT_STIMER;
    end
  end

  // WFI resumes when any interrupt is pending and enabled in mie, regardless
  // of the global xIE bits or delegation (privileged spec, WFI).
  assign wfi_wake = |(mip_comb & mie_r);
  assign tvm_out  = mstatus_r[20];
  assign tsr_out  = mstatus_r[22];
  assign tw_out   = mstatus_r[21];

  assign priv_out = priv_r;
  assign mie_out  = mstatus_r[3];
  assign data_priv_out = mstatus_r[17] ? priv_t'(mstatus_r[12:11]) : priv_r;
  // M-mode accesses are only restricted by locked entries, so without one there is
  // nothing to look up.
  always_comb begin
    pmp_active = (data_priv_out != PRIV_M);
    for (int k = 0; k < PMP_N; k++) pmp_active |= pmpcfg_r[k][7];
  end
  assign mtvt_out = {mtvt_r[31:6], 6'b000000};   // 64-byte aligned base

  // --------------------------------------------------------------------------
  // PMP outputs
  // --------------------------------------------------------------------------
  generate
    genvar gi;
    for (gi = 0; gi < PMP_N; gi = gi + 1) begin : pmp_out_gen
      assign pmpcfg_out [gi] = pmpcfg_r [gi];
      assign pmpaddr_out[gi] = pmpaddr_r[gi];
    end
  endgenerate

  // --------------------------------------------------------------------------
  wire [7:0] pmp_cfg_above   = (csr_addr[2:0] == 3'd7) ? 8'h0 : pmpcfg_r[csr_addr[2:0] + 3'd1];
  wire       pmp_addr_locked = pmpcfg_r[csr_addr[2:0]][7] ||
                               (pmp_cfg_above[7] && pmp_cfg_above[4:3] == PMP_TOR);

  // Sequential
  // --------------------------------------------------------------------------
  integer pi;
  integer si;
  always_ff @(posedge clk) begin
    if (rst) begin
      mstatus_r   <= 32'h0000_1800;   // MPP = M after reset
      medeleg_r   <= 32'h0;
      mideleg_r   <= 32'h0;
      mie_r       <= 32'h0;
      mip_sw_r    <= 32'h0;
      mtvec_r     <= 32'h0;
      mtvt_r      <= 32'h0;
      mil_r       <= 8'h0;
      mil_sp_r    <= 4'h0;
      for (si = 0; si < MIL_DEPTH; si = si + 1) mil_stack_r[si] <= 8'h0;
      mscratch_r  <= 32'h0;
      mepc_r      <= 32'h0;
      mcause_r    <= 32'h0;
      mtval_r     <= 32'h0;
      stvec_r     <= 32'h0;
      sscratch_r  <= 32'h0;
      sepc_r      <= 32'h0;
      scause_r    <= 32'h0;
      stval_r     <= 32'h0;
      mcycle_r    <= 64'h0;
      minstret_r  <= 64'h0;
      mhpm3_r     <= 64'h0;
      mhpm4_r     <= 64'h0;
      mhpm5_r     <= 64'h0;
      mhpm6_r     <= 64'h0;
      mcounteren_r <= 3'b0;
      scounteren_r <= 3'b0;
      priv_r      <= PRIV_M;
      for (pi = 0; pi < PMP_N; pi = pi + 1) begin
        pmpcfg_r [pi] <= 8'h0;
        pmpaddr_r[pi] <= 32'h0;
      end
    end else begin
      mcycle_r <= mcycle_r + 64'h1;
      // An explicit write of minstret/minstreth suppresses the increment of
      // the writing instruction (the write below takes effect instead).
      if (instret_inc && !(csr_we && (csr_addr == ADDR_MINSTRET ||
                                      csr_addr == ADDR_MINSTRETH))) begin
        minstret_r <= minstret_r + 64'h1;
        mhpm3_r    <= mhpm3_r    + 64'h1;
        mhpm4_r    <= mhpm4_r    + 64'h1;
        mhpm5_r    <= mhpm5_r    + 64'h1;
        mhpm6_r    <= mhpm6_r    + 64'h1;
      end

      // ---- CLIC interrupt accept (hardware-vectored, level-preemptive) ----
      // Highest priority: enters an M-mode trap, but ALSO pushes the running
      // interrupt level so nesting/preemption unwinds correctly on MRET.
      if (clic_trap_en) begin
        mepc_r           <= {trap_pc[31:1], 1'b0};
        // mcause: interrupt bit set, low bits carry the CLIC id.
        mcause_r         <= {1'b1, 23'h0, clic_trap_level[7:4], clic_trap_id};
        mstatus_r[7]     <= mstatus_r[3];    // MPIE = MIE
        mstatus_r[3]     <= 1'b0;            // MIE  = 0
        mstatus_r[12:11] <= priv_r;          // MPP  = previous priv
        priv_r           <= PRIV_M;
        // push current level, adopt the accepted level
        if (mil_sp_r < MIL_DEPTH[3:0]) begin
          mil_stack_r[mil_sp_r] <= mil_r;
          mil_sp_r              <= mil_sp_r + 4'h1;
        end
        mil_r            <= clic_trap_level;
      end
      // ---- Trap entry (priority) ----
      else if (trap_en) begin
        if (deleg_to_s) begin
          // S-mode trap
          sepc_r              <= {trap_pc[31:1], 1'b0};
          scause_r            <= trap_cause;
          stval_r             <= trap_tval;
          mstatus_r[5]        <= mstatus_r[1];   // SPIE = SIE
          mstatus_r[1]        <= 1'b0;           // SIE  = 0
          mstatus_r[8]        <= priv_r[0];      // SPP  = previous priv (LSB; S=1,U=0)
          priv_r              <= PRIV_S;
        end else begin
          // M-mode trap
          mepc_r              <= {trap_pc[31:1], 1'b0};
          mcause_r            <= trap_cause;
          mtval_r             <= trap_tval;
          mstatus_r[7]        <= mstatus_r[3];   // MPIE = MIE
          mstatus_r[3]        <= 1'b0;           // MIE  = 0
          mstatus_r[12:11]    <= priv_r;         // MPP  = previous priv
          priv_r              <= PRIV_M;
        end
      end
      // ---- MRET ----
      else if (mret_en) begin
        mstatus_r[3]     <= mstatus_r[7];        // MIE  = MPIE
        mstatus_r[7]     <= 1'b1;                // MPIE = 1
        mstatus_r[12:11] <= 2'b00;               // MPP  = U
        if (mstatus_r[12:11] != 2'b11) mstatus_r[17] <= 1'b0;   // MPRV = 0 below M
        priv_r           <= priv_t'(mstatus_r[12:11]);
        // pop the CLIC running-level stack (restore the preempted handler's
        // level, or 0 = thread mode when the stack is empty).
        if (mil_sp_r != 4'h0) begin
          mil_sp_r <= mil_sp_r - 4'h1;
          mil_r    <= mil_stack_r[mil_sp_r - 4'h1];
        end else begin
          mil_r    <= 8'h0;
        end
      end
      // ---- SRET ----
      else if (sret_en) begin
        mstatus_r[1]     <= mstatus_r[5];        // SIE  = SPIE
        mstatus_r[5]     <= 1'b1;                // SPIE = 1
        mstatus_r[8]     <= 1'b0;                // SPP  = U
        mstatus_r[17]    <= 1'b0;                // MPRV = 0 (never returns to M)
        priv_r           <= priv_t'({1'b0, mstatus_r[8]});
      end
      // ---- Normal CSR write ----
      else if (csr_we) begin
        case (csr_addr)
          ADDR_MSTATUS  : begin
            mstatus_r <= (mstatus_r & ~MSTATUS_WMASK) | (csr_new & MSTATUS_WMASK);
            // MPP is WARL: the reserved mode 2'b10 leaves it unchanged
            if (csr_new[12:11] == 2'b10) mstatus_r[12:11] <= mstatus_r[12:11];
          end
          ADDR_SSTATUS  : mstatus_r <= (mstatus_r & ~SSTATUS_WMASK) |
                                       (csr_new   &  SSTATUS_WMASK);
          ADDR_MEDELEG  : medeleg_r <= csr_new & 32'h0000_B3FF;   // exception causes 0..11 (some)
          ADDR_MIDELEG  : mideleg_r <= csr_new & 32'h0000_0222;   // SSW, STIM, SEXT bits
          ADDR_MIE      : mie_r     <= csr_new & 32'h0000_0AAA;   // S/M soft/timer/ext
          ADDR_MTVEC    : mtvec_r   <= {csr_new[31:2], csr_new[1:0] & 2'b01};
          ADDR_MTVT     : mtvt_r    <= {csr_new[31:6], 6'b000000};
          ADDR_MSCRATCH : mscratch_r <= csr_new;
          ADDR_MEPC     : mepc_r    <= {csr_new[31:1], 1'b0};
          ADDR_MCAUSE   : mcause_r  <= csr_new;
          ADDR_MTVAL    : mtval_r   <= csr_new;
          ADDR_SIE      : mie_r     <= (mie_r & ~mideleg_r) | (csr_new & mideleg_r);
          ADDR_MIP      : mip_sw_r  <= csr_new & MIP_SW_MASK;
          ADDR_SIP      : if (mideleg_r[1]) mip_sw_r[1] <= csr_new[1];     // SSIP only
          ADDR_STVEC    : stvec_r   <= {csr_new[31:2], csr_new[1:0] & 2'b01};
          ADDR_SSCRATCH : sscratch_r<= csr_new;
          ADDR_SEPC     : sepc_r    <= {csr_new[31:1], 1'b0};
          ADDR_SCAUSE   : scause_r  <= csr_new;
          ADDR_STVAL    : stval_r   <= csr_new;
          ADDR_MCOUNTEREN: mcounteren_r <= csr_new[2:0] & COUNTEREN_MASK;
          ADDR_SCOUNTEREN: scounteren_r <= csr_new[2:0] & COUNTEREN_MASK;
          ADDR_SATP     : ;                                       // no MMU
          // A locked entry ignores writes to its cfg byte and address. A locked TOR
          // entry also locks the address below it, which is its lower bound.
          // cfg bits 6:5 are reserved and read as zero.
          ADDR_PMPCFG0  : for (int k = 0; k < 4; k++)
                            if (!pmpcfg_r[k][7])   pmpcfg_r[k]   <= csr_new[8*k +: 8] & 8'h9F;
          ADDR_PMPCFG1  : for (int k = 0; k < 4; k++)
                            if (!pmpcfg_r[k+4][7]) pmpcfg_r[k+4] <= csr_new[8*k +: 8] & 8'h9F;
          12'h3B0, 12'h3B1, 12'h3B2, 12'h3B3, 12'h3B4, 12'h3B5, 12'h3B6, 12'h3B7:
            if (!pmp_addr_locked) pmpaddr_r[csr_addr[2:0]] <= csr_new;
          ADDR_MCYCLE   : mcycle_r[31:0]    <= csr_new;
          ADDR_MCYCLEH  : mcycle_r[63:32]   <= csr_new;
          ADDR_MINSTRET : minstret_r[31:0]  <= csr_new;
          ADDR_MINSTRETH: minstret_r[63:32] <= csr_new;
          default: ;
        endcase
      end
    end
  end

endmodule

`default_nettype wire
