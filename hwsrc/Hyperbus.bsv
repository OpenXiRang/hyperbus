package Hyperbus;

import Vector::*;
import ConfigReg::*;
import RegIf::*;
import HyperbusRegs::*;

typedef struct {
  Bool hyperflash;
} HyperbusCfg;

interface HyperbusIfc#(numeric type aw, numeric type dw, numeric type words);
  interface RegIf#(aw, dw) regs;
  (* always_ready *) method Bool irq;
endinterface

module mkHyperbus#(HyperbusCfg cfg)(HyperbusIfc#(aw, dw, words))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw), Add#(_w0, 32, dw));

  HyperbusRegsIfc#(aw, dw) r <- mkHyperbusRegs;

  Integer nWords = valueOf(words);
  Vector#(words, Reg#(Bit#(32))) mem <- replicateM(mkConfigReg(0));
  Reg#(Bit#(32)) caHiR  <- mkConfigReg(0);
  Reg#(Bit#(32)) caLoR  <- mkConfigReg(0);
  Reg#(Bit#(32)) rdatR  <- mkConfigReg(0);
  Reg#(Bool)     doneR  <- mkConfigReg(False);
  Reg#(Bool)     errR   <- mkConfigReg(False);
  Reg#(Bit#(8))  latCntR <- mkConfigReg(0);
  Reg#(Bit#(8))  opR     <- mkConfigReg(0);
  Reg#(Bool)     busyR   <- mkConfigReg(False);

  Reg#(Bool)     cmdP[2] <- mkCReg(2, False);
  Reg#(Bit#(8))  cmdV[2] <- mkCReg(2, 0);

  (* no_implicit_conditions, fire_when_enabled *)
  rule drive_regs;
    Bit#(16) nw16 = fromInteger(nWords);
    r.arch_id_in(32'h0600_0067);
    r.cap_in({ 15'b0, pack(cfg.hyperflash), nw16 });
    r.version_in(32'h0001_0000);
    r.ca_hi_in(caHiR);
    r.ca_lo_in(caLoR);
    r.rdata_in(rdatR);
    r.sts_in({ 24'b0, 4'h5, 2'b0, pack(errR), pack(doneR) });
  endrule

  rule step_hb;
    if (busyR) begin
      if (latCntR > 1) begin
        latCntR <= latCntR - 1;
      end else begin
        busyR <= False;
        doneR <= True;
        Bit#(32) idx = r.addr;
        if (opR == 8'h4 || zeroExtend(r.cfg_lat[7:0]) > r.t_csm) begin
          errR <= True;
        end else if (opR == 8'h1) begin
          Bit#(32) rv = 0;
          for (Integer i = 0; i < nWords; i = i + 1)
            if (idx == fromInteger(i)) rv = mem[i];
          rdatR <= rv;
        end else if (opR == 8'h2) begin
          for (Integer i = 0; i < nWords; i = i + 1)
            if (idx == fromInteger(i)) mem[i] <= r.wdata;
        end else if (opR == 8'h3) begin
          rdatR <= cfg.hyperflash ? 32'h007E_227E : 32'h0C86_0001;
        end
      end
    end else if (cmdP[0]) begin
      cmdP[0] <= False;
      Bit#(8) c = cmdV[0];
      Bit#(1) isRd = (c == 8'h1 || c == 8'h3) ? 1'b1 : 1'b0;
      Bit#(1) asReg = (c == 8'h3) ? 1'b1 : 1'b0;
      Bit#(48) ca = { isRd, asReg, 1'b1, r.addr, 13'b0 };
      caHiR   <= ca[47:16];
      caLoR   <= zeroExtend(ca[15:0]);
      opR     <= c;
      latCntR <= (r.cfg_lat[7:0] == 0) ? 1 : r.cfg_lat[7:0];
      doneR   <= False;
      errR    <= False;
      busyR   <= True;
    end
  endrule

  interface RegIf regs;
    method ActionValue#(RegRsp#(dw)) access(RegReq#(aw, dw) req);
      Bit#(8) a = truncate(req.addr);
      if (req.write && a == 8'h14 && r.ctrl[0] == 1'b1) begin
        Bit#(32) v = truncate(req.wdata);
        if (v[7:0] != 0) begin
          cmdP[1] <= True;
          cmdV[1] <= v[7:0];
        end
      end
      let rsp <- r.regs.access(req);
      return rsp;
    endmethod
  endinterface

  method Bool irq = doneR && (r.ctrl[1] == 1'b1);
endmodule

endpackage
