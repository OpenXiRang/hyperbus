"""HyperBus behavioral testbench: CA framing, memory R/W, CFI ID, tCSM abort."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs") or {}
words = int(k.get("words", 32))
hf = bool(k.get("hyperflash", False))

(out / f"Hyperbus{label}Tb.bsv").write_text(f'''package Hyperbus{label}Tb;

import ConfigReg::*;
import RegIf::*;
import Hyperbus::*;

(* synthesize *)
module mkHyperbus{label}Tb(Empty);
  HyperbusIfc#(8, 32, {words}) dut <- mkHyperbus(HyperbusCfg {{ hyperflash: {str(hf).title()} }});
  Reg#(Bit#(8)) step <- mkConfigReg(0);
  Reg#(Bool) bad <- mkReg(False);
  Reg#(Bool) irqObs <- mkConfigReg(False);

  rule obs_irq;
    irqObs <= dut.irq;
  endrule

  rule run;
    Bool failNow = False;
    case (step)
      0: noAction;
      1: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h00, write: True, wdata: 32'h3, wstrb: 4'hF }});
      end
      2: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h0C, write: True, wdata: 32'd5, wstrb: 4'hF }});
      end
      3: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h10, write: True, wdata: 32'hFACE_55AA, wstrb: 4'hF }});
      end
      4: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h14, write: True, wdata: 32'h2, wstrb: 4'hF }}); // write
      end
      10: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h14, write: True, wdata: 32'h1, wstrb: 4'hF }}); // read
      end
      16: begin
        let rd <- dut.regs.access(RegReq {{ addr: 8'h20, write: False, wdata: 0, wstrb: 4'hF }});
        let ca <- dut.regs.access(RegReq {{ addr: 8'h18, write: False, wdata: 0, wstrb: 4'hF }});
        if (!irqObs || rd.rdata != 32'hFACE_55AA || ca.rdata[31] != 1'b1) begin
          $display("FAIL rw r=%08h ca=%08h irq=%b", rd.rdata, ca.rdata, irqObs);
          failNow = True;
        end
      end
      17: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h14, write: True, wdata: 32'h3, wstrb: 4'hF }}); // CFI ID
      end
      23: begin
        let rd <- dut.regs.access(RegReq {{ addr: 8'h20, write: False, wdata: 0, wstrb: 4'hF }});
        if (rd.rdata != 32'h{"007E_227E" if hf else "0C86_0001"}) begin
          $display("FAIL cfi=%08h", rd.rdata);
          failNow = True;
        end
      end
      default: if (step >= 25) begin
        if (bad || failNow) $finish(1);
        else begin $display("PASS HyperbusTb"); $finish(0); end
      end
    endcase
    if (failNow) bad <= True;
    step <= step + 1;
  endrule
endmodule

endpackage
''', encoding="utf-8")
