

module top (
    input  logic        clk, reset,
    output logic [31:0] WriteData, DataAdr,
    output logic        MemWrite
);
    logic [31:0] ReadData;


    riscv rvmulti (
        .clk(clk), .reset(reset),
        .ReadData(ReadData),
        .MemWrite(MemWrite),
        .Adr(DataAdr),
        .WriteData(WriteData)
    );

    mem memory (
        .clk(clk), .we(MemWrite),
        .a(DataAdr), .wd(WriteData),
        .rd(ReadData)
    );
endmodule

module mem (
    input  logic        clk, we,
    input  logic [31:0] a, wd,
    output logic [31:0] rd
);
    logic [31:0] RAM[63:0];
    
    initial begin
     
        $readmemh("riscvtest.txt", RAM);
    end
    
  
    assign rd = RAM[a[31:2]];
    always_ff @(posedge clk)
        if (we) RAM[a[31:2]] <= wd;
endmodule

module riscv (
    input  logic        clk, reset,
    input  logic [31:0] ReadData,
    output logic        MemWrite,
    output logic [31:0] Adr, WriteData
);
    logic       PCWrite, AdrSrc, IRWrite, RegWrite, Zero;
    logic [1:0] ResultSrc, ALUSrcA, ALUSrcB, ImmSrc;
    logic [2:0] ALUControl;
    logic [31:0] Instr;

    controller c (
        .clk(clk), .reset(reset),
        .op(Instr[6:0]), .funct3(Instr[14:12]), .funct7b5(Instr[30]),
        .Zero(Zero),
        .PCWrite(PCWrite), .AdrSrc(AdrSrc), .MemWrite(MemWrite), .IRWrite(IRWrite),
        .ResultSrc(ResultSrc), .ALUSrcA(ALUSrcA), .ALUSrcB(ALUSrcB), .ImmSrc(ImmSrc),
        .RegWrite(RegWrite), .ALUControl(ALUControl)
    );

    datapath dp (
        .clk(clk), .reset(reset),
        .PCWrite(PCWrite), .AdrSrc(AdrSrc), .IRWrite(IRWrite),
        .ResultSrc(ResultSrc), .ALUSrcA(ALUSrcA), .ALUSrcB(ALUSrcB), .ImmSrc(ImmSrc),
        .RegWrite(RegWrite), .ALUControl(ALUControl),
        .ReadData(ReadData),
        .Zero(Zero),
        .Adr(Adr), .WriteData(WriteData), .Instr(Instr)
    );
endmodule

module controller (
    input  logic       clk, reset,
    input  logic [6:0] op,
    input  logic [2:0] funct3,
    input  logic       funct7b5,
    input  logic       Zero,
    output logic       PCWrite, AdrSrc, MemWrite, IRWrite,
    output logic [1:0] ResultSrc, ALUSrcA, ALUSrcB, ImmSrc,
    output logic       RegWrite,
    output logic [2:0] ALUControl
);
    logic [1:0] ALUOp;
    logic       Branch, PCUpdate;

    mainfsm fsm (
        .clk(clk), .reset(reset), .op(op),
        .PCUpdate(PCUpdate), .Branch(Branch),
        .AdrSrc(AdrSrc), .MemWrite(MemWrite), .IRWrite(IRWrite),
        .ResultSrc(ResultSrc), .ALUSrcA(ALUSrcA), .ALUSrcB(ALUSrcB), .ImmSrc(ImmSrc),
        .RegWrite(RegWrite), .ALUOp(ALUOp)
    );

    aludec ad (
        .opb5(op[5]), .funct3(funct3), .funct7b5(funct7b5),
        .ALUOp(ALUOp), .ALUControl(ALUControl)
    );

    assign PCWrite = PCUpdate | (Branch & Zero);
endmodule

module mainfsm (
    input  logic       clk, reset,
    input  logic [6:0] op,
    output logic       PCUpdate, Branch,
    output logic       AdrSrc, MemWrite, IRWrite,
    output logic [1:0] ResultSrc, ALUSrcA, ALUSrcB, ImmSrc,
    output logic       RegWrite,
    output logic [1:0] ALUOp
);
    typedef enum logic [3:0] {
        FETCH, DECODE, MEMADR, MEMREAD, MEMWB,
        MEMWRITE, EXECUTER, ALUWB, EXECUTEI, JAL, BEQ
    } statetype;

    statetype state, nextstate;

 
    always_ff @(posedge clk, posedge reset)
        if (reset) state <= FETCH;
        else       state <= nextstate;


    always_comb begin
        case (state)
            FETCH:    nextstate = DECODE;
            DECODE: begin
                case (op)
                    7'b0000011: nextstate = MEMADR;   // lw
                    7'b0100011: nextstate = MEMADR;   // sw
                    7'b0110011: nextstate = EXECUTER; // R-type (XOR dahil)
                    7'b0010011: nextstate = EXECUTEI; // I-type ALU
                    7'b1101111: nextstate = JAL;      // jal
                    7'b1100011: nextstate = BEQ;      // beq
                    default:    nextstate = FETCH;
                endcase
            end
            MEMADR:   nextstate = (op == 7'b0000011) ? MEMREAD : MEMWRITE;
            MEMREAD:  nextstate = MEMWB;
            MEMWB:    nextstate = FETCH;
            MEMWRITE: nextstate = FETCH;
            EXECUTER: nextstate = ALUWB;
            EXECUTEI: nextstate = ALUWB;
            ALUWB:    nextstate = FETCH;
            JAL:      nextstate = ALUWB; 
            BEQ:      nextstate = FETCH;
            default:  nextstate = FETCH;
        endcase
    end


    always_comb begin
 
        PCUpdate = 0; Branch = 0;
        AdrSrc = 0; MemWrite = 0; IRWrite = 0;
        ResultSrc = 2'b00; ALUSrcA = 2'b00; ALUSrcB = 2'b00; ImmSrc = 2'b00;
        RegWrite = 0; ALUOp = 2'b00;


        case (op)
            7'b0100011: ImmSrc = 2'b01; // S-type (sw)
            7'b1100011: ImmSrc = 2'b10; // B-type (beq)
            7'b1101111: ImmSrc = 2'b11; // J-type (jal)
            default:    ImmSrc = 2'b00; // I-type, R-type
        endcase

        case (state)
            FETCH: begin
                AdrSrc = 0; IRWrite = 1; ALUSrcA = 2'b00; ALUSrcB = 2'b01;
                ALUOp = 2'b00; ResultSrc = 2'b10; PCUpdate = 1;
            end
            DECODE: begin
                ALUSrcA = 2'b01; ALUSrcB = 2'b10; ALUOp = 2'b00;
            end
            MEMADR: begin
                ALUSrcA = 2'b10; ALUSrcB = 2'b10; ALUOp = 2'b00;
            end
            MEMREAD: begin
                ResultSrc = 2'b00; AdrSrc = 1;
            end
            MEMWB: begin
                ResultSrc = 2'b01; RegWrite = 1;
            end
            MEMWRITE: begin
                ResultSrc = 2'b00; AdrSrc = 1; MemWrite = 1;
            end
            EXECUTER: begin
                ALUSrcA = 2'b10; ALUSrcB = 2'b00; ALUOp = 2'b10;
            end
            EXECUTEI: begin
                ALUSrcA = 2'b10; ALUSrcB = 2'b10; ALUOp = 2'b10;
            end
            ALUWB: begin
                ResultSrc = 2'b00; RegWrite = 1;
            end
            JAL: begin
                PCUpdate = 1; ALUSrcA = 2'b01; ALUSrcB = 2'b01;
                ALUOp = 2'b00; ResultSrc = 2'b00;
            end
            BEQ: begin
                ALUSrcA = 2'b10; ALUSrcB = 2'b00; ALUOp = 2'b01;
                ResultSrc = 2'b00; Branch = 1;
            end
        endcase
    end
endmodule

module datapath (
    input  logic        clk, reset,
    input  logic        PCWrite, AdrSrc, IRWrite,
    input  logic [1:0]  ResultSrc,
    input  logic [1:0]  ALUSrcA, ALUSrcB,
    input  logic [1:0]  ImmSrc,
    input  logic        RegWrite,
    input  logic [2:0]  ALUControl,
    input  logic [31:0] ReadData,
    output logic        Zero,
    output logic [31:0] Adr, WriteData, Instr
);
    logic [31:0] PC, OldPC, Data, A, B;
    logic [31:0] ALUResult, ALUOut, Result;
    logic [31:0] ImmExt;
    logic [31:0] SrcA, SrcB;
    logic [31:0] RD1, RD2;


    flopenr #(32) pcreg    (clk, reset, PCWrite, Result, PC);
    mux2    #(32) adrmux   (PC, Result, AdrSrc, Adr);
    flopenr #(32) ir       (clk, reset, IRWrite, ReadData, Instr);
    flopenr #(32) oldpcreg (clk, reset, IRWrite, PC, OldPC); // Komutun kendi adresi
    flopr   #(32) datareg  (clk, reset, ReadData, Data);


    regfile       rf       (clk, RegWrite, Instr[19:15], Instr[24:20], Instr[11:7], Result, RD1, RD2);
    

    flopr   #(32) areg     (clk, reset, RD1, A);
    flopr   #(32) breg     (clk, reset, RD2, B);
    assign WriteData = B;


    extend        ext      (Instr[31:7], ImmSrc, ImmExt);


    mux3    #(32) srcamux  (PC, OldPC, A, ALUSrcA, SrcA);
    mux3    #(32) srcbmux  (B, 32'd4, ImmExt, ALUSrcB, SrcB);


    alu           alu      (SrcA, SrcB, ALUControl, ALUResult, Zero);
    flopr   #(32) aluoutreg(clk, reset, ALUResult, ALUOut);


    mux3    #(32) resultmux(ALUOut, Data, ALUResult, ResultSrc, Result);
endmodule



module aludec (
    input  logic       opb5,
    input  logic [2:0] funct3,
    input  logic       funct7b5,
    input  logic [1:0] ALUOp,
    output logic [2:0] ALUControl
);
    logic RtypeSub;
    assign RtypeSub = funct7b5 & opb5;

    always_comb begin
        case (ALUOp)
            2'b00: ALUControl = 3'b000;
            2'b01: ALUControl = 3'b001;
            default:
                case (funct3)
                    3'b000: if (RtypeSub) ALUControl = 3'b001;
                            else          ALUControl = 3'b000;
                    3'b010: ALUControl = 3'b101;
                    3'b100: ALUControl = 3'b100; 
                    3'b110: ALUControl = 3'b011;
                    3'b111: ALUControl = 3'b010;
                    default: ALUControl = 3'bxxx;
                endcase
        endcase
    end
endmodule

module alu (
    input  logic [31:0] a, b,
    input  logic [2:0]  alucontrol,
    output logic [31:0] result,
    output logic        zero
);
    always_comb begin
        case (alucontrol)
            3'b000: result = a + b;
            3'b001: result = a - b;
            3'b010: result = a & b;
            3'b011: result = a | b;
            3'b100: result = a ^ b; 
            3'b101: result = (a < b) ? 32'b1 : 32'b0;
            default: result = 32'b0;
        endcase
    end
    assign zero = (result == 32'b0);
endmodule

module regfile (
    input  logic        clk, we3,
    input  logic [4:0]  a1, a2, a3,
    input  logic [31:0] wd3,
    output logic [31:0] rd1, rd2
);
    logic [31:0] rf[31:0];
    always_ff @(posedge clk)
        if (we3) rf[a3] <= wd3;
    assign rd1 = (a1 != 0) ? rf[a1] : 0;
    assign rd2 = (a2 != 0) ? rf[a2] : 0;
endmodule

module extend (
    input  logic [31:7] instr,
    input  logic [1:0]  immsrc,
    output logic [31:0] immext
);
    always_comb begin
        case (immsrc)
            2'b00: immext = {{20{instr[31]}}, instr[31:20]}; // I-Type
            2'b01: immext = {{20{instr[31]}}, instr[31:25], instr[11:7]}; // S-Type
            2'b10: immext = {{20{instr[31]}}, instr[7], instr[30:25], instr[11:8], 1'b0}; // B-Type
            2'b11: immext = {{12{instr[31]}}, instr[19:12], instr[20], instr[30:21], 1'b0}; // J-Type
            default: immext = 32'bx;
        endcase
    end
endmodule

module flopr #(parameter WIDTH=8) (
    input  logic             clk, reset,
    input  logic [WIDTH-1:0] d,
    output logic [WIDTH-1:0] q
);
    always_ff @(posedge clk, posedge reset)
        if (reset) q <= 0;
        else       q <= d;
endmodule

module flopenr #(parameter WIDTH=8) (
    input  logic             clk, reset, en,
    input  logic [WIDTH-1:0] d,
    output logic [WIDTH-1:0] q
);
    always_ff @(posedge clk, posedge reset)
        if (reset)   q <= 0;
        else if (en) q <= d;
endmodule

module mux2 #(parameter WIDTH=8) (
    input  logic [WIDTH-1:0] d0, d1,
    input  logic             s,
    output logic [WIDTH-1:0] y
);
    assign y = s ? d1 : d0;
endmodule

module mux3 #(parameter WIDTH=8) (
    input  logic [WIDTH-1:0] d0, d1, d2,
    input  logic [1:0]       s,
    output logic [WIDTH-1:0] y
);
    assign y = s[1] ? d2 : (s[0] ? d1 : d0);
endmodule