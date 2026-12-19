from pathlib import Path


tb = Path("tb")

Path("design").mkdir(exist_ok=True)
Path("tb").mkdir(exist_ok=True)

for name in ["baud_generator" ,"rx", "tx"]:
    f=Path("design") /f"{name}.v"
    if not f.exists():
        f.write_text(f"module {name}; \n endmodule\n")
        
for name in ["baud_generator_tb" , "rx b_tb" , "tx_tb"]:
    f=Path("tb")/ f"{name}.v"
    if not f.exists():
        f.write_text(f"module {name} ; \nendmodule") 
        
        
        
classes = ["transaction", "generator", "driver", "monitor",
           "ref_model", "scoreboard", "environment", "test"]

for name in classes:
    f=Path("tb")/ f"{name}.sv"
    if not f.exists():
        f.write_text(f"class {name} ; \nendclass") 


f = tb / "uart_if.sv"
if not f.exists():
    f.write_text("interface uart_if (input logic clk);\n\nendinterface\n")

# top
f = tb / "top.sv"
if not f.exists():
    f.write_text("module top;\n\nendmodule\n")

# package that includes the classes in dependency order
f = tb / "uart_pkg.sv"
if not f.exists():
    incs = "\n".join(f'  `include "{n}.sv"' for n in classes)
    f.write_text(f"package uart_pkg;\n{incs}\nendpackage\n")