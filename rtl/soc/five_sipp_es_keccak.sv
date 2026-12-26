// ============================================================================
// five_sipp_es_keccak.sv — Keccak-f[1600] permutation accelerator (PQC)
//
// Underlies SHA3, SHAKE128/256, and the hashing layer of all NIST PQC
// finalists (Kyber, Dilithium, SPHINCS+, FALCON-internal). Implementing it
// in hardware moves the bottleneck of PQC software away from the CPU.
//
// State layout: 25 lanes of 64 bits each, indexed `state[y*5 + x]`.
//
// Sequential implementation: one full round per clock cycle (θ ∘ ρ ∘ π ∘ χ ∘ ι),
// 24 rounds per permutation.  `busy` is asserted while permuting.
//
// Memory map (offset within block base):
//   0x000 .. 0x0C7   state (50×32-bit, lane[i].lo at i*8, lane[i].hi at i*8+4)
//   0x100  W          ctrl  — write 1 to start a permutation
//   0x104  R          status — bit0 = busy
// ============================================================================

`default_nettype none

module five_sipp_es_keccak (
  input  wire logic        clk, rst,
  input  wire logic [11:0] addr,
  input  wire logic [31:0] wdata,
  input  wire logic        we,
  output logic [31:0] rdata,
  output logic        busy
);

  // --------------------------------------------------------------------------
  // State
  // --------------------------------------------------------------------------
  logic [63:0] state [0:24];
  logic [4:0]  round_cnt;
  logic        running;

  assign busy = running;

  // --------------------------------------------------------------------------
  // Round constants
  // --------------------------------------------------------------------------
  function automatic logic [63:0] rc (input [4:0] r);
    case (r)
      5'd0 : rc = 64'h0000000000000001;
      5'd1 : rc = 64'h0000000000008082;
      5'd2 : rc = 64'h800000000000808A;
      5'd3 : rc = 64'h8000000080008000;
      5'd4 : rc = 64'h000000000000808B;
      5'd5 : rc = 64'h0000000080000001;
      5'd6 : rc = 64'h8000000080008081;
      5'd7 : rc = 64'h8000000000008009;
      5'd8 : rc = 64'h000000000000008A;
      5'd9 : rc = 64'h0000000000000088;
      5'd10: rc = 64'h0000000080008009;
      5'd11: rc = 64'h000000008000000A;
      5'd12: rc = 64'h000000008000808B;
      5'd13: rc = 64'h800000000000008B;
      5'd14: rc = 64'h8000000000008089;
      5'd15: rc = 64'h8000000000008003;
      5'd16: rc = 64'h8000000000008002;
      5'd17: rc = 64'h8000000000000080;
      5'd18: rc = 64'h000000000000800A;
      5'd19: rc = 64'h800000008000000A;
      5'd20: rc = 64'h8000000080008081;
      5'd21: rc = 64'h8000000000008080;
      5'd22: rc = 64'h0000000080000001;
      5'd23: rc = 64'h8000000080008008;
      default: rc = 64'h0;
    endcase
  endfunction

  // 64-bit rotate-left
  function automatic logic [63:0] rotl64 (input [63:0] x, input [5:0] n);
    rotl64 = (n == 6'd0) ? x : ((x << n) | (x >> (7'd64 - n)));
  endfunction

  // --------------------------------------------------------------------------
  // One Keccak round (combinational)
  // --------------------------------------------------------------------------
  logic [63:0] C  [0:4];
  logic [63:0] D  [0:4];
  logic [63:0] th [0:24];     // state after θ
  logic [63:0] B  [0:24];     // state after ρ ∘ π
  logic [63:0] next_state [0:24];

  integer x, y, i;

  always_comb begin
    // θ: column parities
    for (x = 0; x < 5; x = x + 1) begin
      C[x] = state[x] ^ state[x+5] ^ state[x+10] ^ state[x+15] ^ state[x+20];
    end
    for (x = 0; x < 5; x = x + 1) begin
      D[x] = C[(x+4) % 5] ^ rotl64(C[(x+1) % 5], 6'd1);
    end
    for (i = 0; i < 25; i = i + 1) begin
      th[i] = state[i] ^ D[i % 5];
    end

    // ρ ∘ π combined.  B[((2x+3y) mod 5)*5 + y] = rotl(th[y*5+x], rho[x][y])
    for (i = 0; i < 25; i = i + 1) B[i] = 64'h0;

    // Explicit per-lane rotations
    B[ 0] = rotl64(th[ 0],  6'd0);    // (0,0)
    B[10] = rotl64(th[ 1],  6'd1);    // (1,0)
    B[20] = rotl64(th[ 2],  6'd62);   // (2,0)
    B[ 5] = rotl64(th[ 3],  6'd28);   // (3,0)
    B[15] = rotl64(th[ 4],  6'd27);   // (4,0)
    B[16] = rotl64(th[ 5],  6'd36);   // (0,1)
    B[ 1] = rotl64(th[ 6],  6'd44);   // (1,1)
    B[11] = rotl64(th[ 7],  6'd6);    // (2,1)
    B[21] = rotl64(th[ 8],  6'd55);   // (3,1)
    B[ 6] = rotl64(th[ 9],  6'd20);   // (4,1)
    B[ 7] = rotl64(th[10],  6'd3);    // (0,2)
    B[17] = rotl64(th[11],  6'd10);   // (1,2)
    B[ 2] = rotl64(th[12],  6'd43);   // (2,2)
    B[12] = rotl64(th[13],  6'd25);   // (3,2)
    B[22] = rotl64(th[14],  6'd39);   // (4,2)
    B[23] = rotl64(th[15],  6'd41);   // (0,3)
    B[ 8] = rotl64(th[16],  6'd45);   // (1,3)
    B[18] = rotl64(th[17],  6'd15);   // (2,3)
    B[ 3] = rotl64(th[18],  6'd21);   // (3,3)
    B[13] = rotl64(th[19],  6'd8);    // (4,3)
    B[14] = rotl64(th[20],  6'd18);   // (0,4)
    B[24] = rotl64(th[21],  6'd2);    // (1,4)
    B[ 9] = rotl64(th[22],  6'd61);   // (2,4)
    B[19] = rotl64(th[23],  6'd56);   // (3,4)
    B[ 4] = rotl64(th[24],  6'd14);   // (4,4)

    // χ: A'[x,y] = B[x,y] ^ ((~B[x+1,y]) & B[x+2,y])
    for (y = 0; y < 5; y = y + 1) begin
      for (x = 0; x < 5; x = x + 1) begin
        next_state[y*5 + x] = B[y*5 + x] ^
                              ((~B[y*5 + ((x+1)%5)]) & B[y*5 + ((x+2)%5)]);
      end
    end

    // ι: XOR round constant into lane 0
    next_state[0] = next_state[0] ^ rc(round_cnt);
  end

  // --------------------------------------------------------------------------
  // FSM + state-register writes
  // --------------------------------------------------------------------------
  integer wi;
  always_ff @(posedge clk) begin
    if (rst) begin
      for (wi = 0; wi < 25; wi = wi + 1) state[wi] <= 64'h0;
      round_cnt <= 5'h0;
      running   <= 1'b0;
    end else if (running) begin
      // Iterate
      for (wi = 0; wi < 25; wi = wi + 1) state[wi] <= next_state[wi];
      if (round_cnt == 5'd23) begin
        running   <= 1'b0;
        round_cnt <= 5'h0;
      end else begin
        round_cnt <= round_cnt + 5'd1;
      end
    end else if (we) begin
      // Idle: accept register writes
      casez (addr)
        12'h100: if (wdata[0]) running <= 1'b1;
        12'h0??: begin
          // state lane access
          // addr[7:3] = lane index (0..24), addr[2] = low/high half
          if (addr[7:3] < 5'd25) begin
            if (addr[2] == 1'b0)
              state[addr[7:3]][31: 0] <= wdata;
            else
              state[addr[7:3]][63:32] <= wdata;
          end
        end
        default: ;
      endcase
    end
  end

  // --------------------------------------------------------------------------
  // Read mux (combinational)
  // --------------------------------------------------------------------------
  always_comb begin
    rdata = 32'h0;
    casez (addr)
      12'h104: rdata = {31'h0, running};
      12'h0??: begin
        if (addr[7:3] < 5'd25) begin
          if (addr[2] == 1'b0)
            rdata = state[addr[7:3]][31: 0];
          else
            rdata = state[addr[7:3]][63:32];
        end
      end
      default: ;
    endcase
  end

endmodule

`default_nettype wire
