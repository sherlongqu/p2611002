// RV32I Multi-Cycle Softcore CPU
// Supports all 37 base RV32I instructions (plus FENCE/ECALL/EBREAK)
`timescale 1ns / 1ps

module rv32i_core #(
    parameter [31:0] RESET_ADDR = 32'h0000_0000
) (
    input  wire        clk,
    input  wire        rst_n,

    // Simple synchronous memory/MMIO bus
    output reg  [31:0] mem_addr,
    output reg  [31:0] mem_wdata,
    output reg  [3:0]  mem_wstrb,
    output reg         mem_rstrb,
    input  wire [31:0] mem_rdata,
    input  wire        mem_ready,

    output reg         trap
);

    localparam [1:0] S_FETCH    = 2'd0,
                     S_EXEC     = 2'd1,
                     S_MEM_WAIT = 2'd2,
                     S_TRAP     = 2'd3;

    reg [1:0]  state;
    reg [31:0] pc;
    reg [31:0] instr;
    reg [31:0] regs [1:31];

    // Latch whether current S_MEM_WAIT is a load (1) or store (0)
    reg        mem_is_load;
    reg [2:0]  mem_funct3;
    reg [4:0]  mem_rd;
    reg [1:0]  mem_byte_off;

    // Instruction fields
    wire [6:0] opcode = instr[6:0];
    wire [4:0] rd     = instr[11:7];
    wire [2:0] funct3 = instr[14:12];
    wire [4:0] rs1    = instr[19:15];
    wire [4:0] rs2    = instr[24:20];
    wire [6:0] funct7 = instr[31:25];

    // Immediates
    wire [31:0] imm_i = {{20{instr[31]}}, instr[31:20]};
    wire [31:0] imm_s = {{20{instr[31]}}, instr[31:25], instr[11:7]};
    wire [31:0] imm_b = {{19{instr[31]}}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0};
    wire [31:0] imm_u = {instr[31:12], 12'b0};
    wire [31:0] imm_j = {{11{instr[31]}}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0};

    // Register reads (x0 hardwired to 0)
    wire [31:0] rs1_val = (rs1 == 5'd0) ? 32'd0 : regs[rs1];
    wire [31:0] rs2_val = (rs2 == 5'd0) ? 32'd0 : regs[rs2];

    // ALU operands
    wire is_alu_reg = (opcode == 7'b0110011);
    wire [31:0] alu_op2 = is_alu_reg ? rs2_val : imm_i;
    wire [4:0]  shamt   = is_alu_reg ? rs2_val[4:0] : instr[24:20];
    wire        sub_or_sra = is_alu_reg ? funct7[5] : (funct3 == 3'b101 && funct7[5]);

    reg [31:0] alu_res;
    always @(*) begin
        case (funct3)
            3'b000: alu_res = (is_alu_reg && sub_or_sra) ? (rs1_val - alu_op2) : (rs1_val + alu_op2);
            3'b001: alu_res = rs1_val << shamt;
            3'b010: alu_res = ($signed(rs1_val) < $signed(alu_op2)) ? 32'd1 : 32'd0;
            3'b011: alu_res = (rs1_val < alu_op2) ? 32'd1 : 32'd0;
            3'b100: alu_res = rs1_val ^ alu_op2;
            3'b101: alu_res = sub_or_sra ? ($signed(rs1_val) >>> shamt) : (rs1_val >> shamt);
            3'b110: alu_res = rs1_val | alu_op2;
            3'b111: alu_res = rs1_val & alu_op2;
        endcase
    end

    // Branch comparator
    reg take_branch;
    always @(*) begin
        case (funct3)
            3'b000: take_branch = (rs1_val == rs2_val);
            3'b001: take_branch = (rs1_val != rs2_val);
            3'b100: take_branch = ($signed(rs1_val) < $signed(rs2_val));
            3'b101: take_branch = ($signed(rs1_val) >= $signed(rs2_val));
            3'b110: take_branch = (rs1_val < rs2_val);
            3'b111: take_branch = (rs1_val >= rs2_val);
            default: take_branch = 1'b0;
        endcase
    end

    // Effective load/store address
    wire [31:0] ls_addr = rs1_val + ((opcode == 7'b0100011) ? imm_s : imm_i);

    // Load data extraction
    reg [31:0] load_data;
    wire [7:0]  ld_byte = mem_rdata >> (mem_byte_off * 8);
    wire [15:0] ld_half = mem_byte_off[1] ? mem_rdata[31:16] : mem_rdata[15:0];
    always @(*) begin
        case (mem_funct3)
            3'b000: load_data = {{24{ld_byte[7]}}, ld_byte};   // LB
            3'b001: load_data = {{16{ld_half[15]}}, ld_half};  // LH
            3'b010: load_data = mem_rdata;                     // LW
            3'b100: load_data = {24'b0, ld_byte};              // LBU
            3'b101: load_data = {16'b0, ld_half};              // LHU
            default: load_data = mem_rdata;
        endcase
    end

    integer i;
    always @(posedge clk) begin
        if (!rst_n) begin
            state        <= S_FETCH;
            pc           <= RESET_ADDR;
            instr        <= 32'h0000_0013; // NOP
            mem_addr     <= RESET_ADDR;
            mem_wdata    <= 32'd0;
            mem_wstrb    <= 4'b0000;
            mem_rstrb    <= 1'b1;
            mem_is_load  <= 1'b0;
            mem_funct3   <= 3'd0;
            mem_rd       <= 5'd0;
            mem_byte_off <= 2'd0;
            trap         <= 1'b0;
            for (i = 1; i < 32; i = i + 1)
                regs[i] <= 32'd0;
        end else begin
            case (state)
                S_FETCH: begin
                    mem_wstrb <= 4'b0000;
                    if (mem_ready) begin
                        instr     <= mem_rdata;
                        mem_rstrb <= 1'b0;
                        state     <= S_EXEC;
                    end else begin
                        mem_addr  <= pc;
                        mem_rstrb <= 1'b1;
                    end
                end

                S_EXEC: begin
                    case (opcode)
                        7'b0110111: begin // LUI
                            if (rd != 5'd0) regs[rd] <= imm_u;
                            pc        <= pc + 32'd4;
                            mem_addr  <= pc + 32'd4;
                            mem_rstrb <= 1'b1;
                            state     <= S_FETCH;
                        end
                        7'b0010111: begin // AUIPC
                            if (rd != 5'd0) regs[rd] <= pc + imm_u;
                            pc        <= pc + 32'd4;
                            mem_addr  <= pc + 32'd4;
                            mem_rstrb <= 1'b1;
                            state     <= S_FETCH;
                        end
                        7'b1101111: begin // JAL
                            if (rd != 5'd0) regs[rd] <= pc + 32'd4;
                            pc        <= pc + imm_j;
                            mem_addr  <= pc + imm_j;
                            mem_rstrb <= 1'b1;
                            state     <= S_FETCH;
                        end
                        7'b1100111: begin // JALR
                            if (rd != 5'd0) regs[rd] <= pc + 32'd4;
                            pc        <= (rs1_val + imm_i) & ~32'd1;
                            mem_addr  <= (rs1_val + imm_i) & ~32'd1;
                            mem_rstrb <= 1'b1;
                            state     <= S_FETCH;
                        end
                        7'b1100011: begin // BRANCH
                            pc        <= take_branch ? (pc + imm_b) : (pc + 32'd4);
                            mem_addr  <= take_branch ? (pc + imm_b) : (pc + 32'd4);
                            mem_rstrb <= 1'b1;
                            state     <= S_FETCH;
                        end
                        7'b0010011, 7'b0110011: begin // OP-IMM / OP
                            if (rd != 5'd0) regs[rd] <= alu_res;
                            pc        <= pc + 32'd4;
                            mem_addr  <= pc + 32'd4;
                            mem_rstrb <= 1'b1;
                            state     <= S_FETCH;
                        end
                        7'b0000011: begin // LOAD
                            mem_addr     <= {ls_addr[31:2], 2'b00};
                            mem_rstrb    <= 1'b1;
                            mem_wstrb    <= 4'b0000;
                            mem_is_load  <= 1'b1;
                            mem_funct3   <= funct3;
                            mem_rd       <= rd;
                            mem_byte_off <= ls_addr[1:0];
                            state        <= S_MEM_WAIT;
                        end
                        7'b0100011: begin // STORE
                            mem_addr     <= {ls_addr[31:2], 2'b00};
                            mem_rstrb    <= 1'b0;
                            mem_is_load  <= 1'b0;
                            case (funct3[1:0])
                                2'b00: begin // SB
                                    mem_wdata <= {4{rs2_val[7:0]}};
                                    mem_wstrb <= 4'b0001 << ls_addr[1:0];
                                end
                                2'b01: begin // SH
                                    mem_wdata <= {2{rs2_val[15:0]}};
                                    mem_wstrb <= ls_addr[1] ? 4'b1100 : 4'b0011;
                                end
                                default: begin // SW
                                    mem_wdata <= rs2_val;
                                    mem_wstrb <= 4'b1111;
                                end
                            endcase
                            state <= S_MEM_WAIT;
                        end
                        7'b0001111: begin // FENCE (NOP)
                            pc        <= pc + 32'd4;
                            mem_addr  <= pc + 32'd4;
                            mem_rstrb <= 1'b1;
                            state     <= S_FETCH;
                        end
                        7'b1110011: begin // SYSTEM (ECALL/EBREAK)
                            trap  <= 1'b1;
                            state <= S_TRAP;
                        end
                        default: begin
                            trap  <= 1'b1;
                            state <= S_TRAP;
                        end
                    endcase
                end

                S_MEM_WAIT: begin
                    if (mem_ready) begin
                        if (mem_is_load && mem_rd != 5'd0)
                            regs[mem_rd] <= load_data;
                        mem_wstrb <= 4'b0000;
                        pc        <= pc + 32'd4;
                        mem_addr  <= pc + 32'd4;
                        mem_rstrb <= 1'b1;
                        state     <= S_FETCH;
                    end
                end

                S_TRAP: begin
                    mem_rstrb <= 1'b0;
                    mem_wstrb <= 4'b0000;
                end
            endcase
        end
    end

endmodule
