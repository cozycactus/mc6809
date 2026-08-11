`timescale 1ns / 1ps

module tb_mc6809is_conformance;
    reg CLK = 1'b0;
    always #5 CLK = ~CLK;

    reg fallE_en = 1'b0;
    reg fallQ_en = 1'b0;
    reg nIRQ = 1'b1;
    reg nFIRQ = 1'b1;
    reg nNMI = 1'b1;
    reg nHALT = 1'b1;
    reg nRESET = 1'b0;
    reg nDMABREQ = 1'b1;

    wire [7:0] D;
    wire [7:0] DOut;
    wire [15:0] ADDR;
    wire RnW;
    wire BS;
    wire BA;
    wire AVMA;
    wire BUSY;
    wire LIC;
    wire DReadIndependent;
    wire [111:0] RegData;

    reg [7:0] memory [0:65535];
    assign D = memory[ADDR];

    mc6809is dut (
        .CLK(CLK),
        .fallE_en(fallE_en),
        .fallQ_en(fallQ_en),
        .D(D),
        .DOut(DOut),
        .ADDR(ADDR),
        .RnW(RnW),
        .BS(BS),
        .BA(BA),
        .nIRQ(nIRQ),
        .nFIRQ(nFIRQ),
        .nNMI(nNMI),
        .AVMA(AVMA),
        .BUSY(BUSY),
        .LIC(LIC),
        .DReadIndependent(DReadIndependent),
        .nHALT(nHALT),
        .nRESET(nRESET),
        .nDMABREQ(nDMABREQ),
        .RegData(RegData)
    );

    integer write_phases = 0;
    integer valid_write_phases = 0;
    reg invalid_write_seen = 1'b0;
    reg saw_swi_vector = 1'b0;
    reg saw_swi3_vector = 1'b0;
    // AVMA is an advance qualifier: at an accepted fall-E it describes the
    // bus cycle being entered.  Keep the qualifier for the cycle currently
    // visible on ADDR/RnW separately, seeded valid across reset.
    reg current_vma = 1'b1;
    integer rmw_read_phases = 0;
    integer independent_read_phases = 0;

    always @(posedge CLK) begin
        if (!nRESET)
            current_vma <= 1'b1;
        else if (fallE_en)
            current_vma <= AVMA;

        if (fallE_en) begin
            if (!RnW) begin
                write_phases = write_phases + 1;
                if (current_vma) begin
                    valid_write_phases = valid_write_phases + 1;
                    memory[ADDR] <= DOut;
                end else begin
                    invalid_write_seen = 1'b1;
                end
            end
            if (current_vma && RnW && ((ADDR == 16'hfffa) ||
                                       (ADDR == 16'hfffb)))
                saw_swi_vector = 1'b1;
            if (current_vma && RnW && ((ADDR == 16'hfff2) ||
                                       (ADDR == 16'hfff3)))
                saw_swi3_vector = 1'b1;
            if (current_vma && RnW && (ADDR == 16'h2000)) begin
                rmw_read_phases = rmw_read_phases + 1;
                if (DReadIndependent)
                    independent_read_phases =
                        independent_read_phases + 1;
            end
        end
    end

    task step_enable;
        input q_enable;
        input e_enable;
        begin
            fallQ_en = q_enable;
            fallE_en = e_enable;
            @(posedge CLK);
            #1;
            fallQ_en = 1'b0;
            fallE_en = 1'b0;
            @(negedge CLK);
        end
    endtask

    task test_read_independent;
        begin
            initialize_memory;
            memory[16'h1000] = 8'h7f; // CLR $2000: D-independent read.
            memory[16'h1001] = 8'h20;
            memory[16'h1002] = 8'h00;
            memory[16'h1003] = 8'h7c; // INC $2000: D required.
            memory[16'h1004] = 8'h20;
            memory[16'h1005] = 8'h00;
            memory[16'h1006] = 8'h7d; // TST $2000: D required.
            memory[16'h1007] = 8'h20;
            memory[16'h1008] = 8'h00;
            rmw_read_phases = 0;
            independent_read_phases = 0;
            reset_cpu;
            repeat (80) bus_cycle;
            if ((rmw_read_phases != 3) ||
                (independent_read_phases != 1)) begin
                $display("FAIL: RMW reads=%0d D-independent=%0d",
                         rmw_read_phases, independent_read_phases);
                $fatal(1);
            end
            $display("PASS: only CLR marks its RMW read D-independent");
        end
    endtask

    task bus_cycle;
        begin
            step_enable(1'b1, 1'b0);
            step_enable(1'b0, 1'b1);
        end
    endtask

    task initialize_memory;
        integer address;
        begin
            for (address = 0; address < 65536; address = address + 1)
                memory[address] = 8'h12;
            memory[16'hfffe] = 8'h10;
            memory[16'hffff] = 8'h00;
            memory[16'hfffa] = 8'h30;
            memory[16'hfffb] = 8'h00;
            memory[16'hfff2] = 8'h20;
            memory[16'hfff3] = 8'h00;
        end
    endtask

    task reset_cpu;
        begin
            nIRQ = 1'b1;
            nFIRQ = 1'b1;
            nNMI = 1'b1;
            nHALT = 1'b1;
            nDMABREQ = 1'b1;
            nRESET = 1'b0;
            repeat (3) bus_cycle;
            nRESET = 1'b1;
            repeat (5) bus_cycle;
        end
    endtask

    task wait_for_fetch;
        input [15:0] expected_pc;
        input integer maximum_cycles;
        integer cycles;
        begin
            cycles = 0;
            while (((dut.CpuState !== 7'd4) ||
                    (RegData[111:96] !== expected_pc)) &&
                   (cycles < maximum_cycles)) begin
                bus_cycle;
                cycles = cycles + 1;
            end
            if (cycles == maximum_cycles) begin
                $display("FAIL: fetch at %04x not reached", expected_pc);
                $fatal(1);
            end
        end
    endtask

    task test_swi3;
        begin
            initialize_memory;
            memory[16'h1000] = 8'h10; // LDS #$4000
            memory[16'h1001] = 8'hce;
            memory[16'h1002] = 8'h40;
            memory[16'h1003] = 8'h00;
            memory[16'h1004] = 8'h11; // SWI3
            memory[16'h1005] = 8'h3f;
            reset_cpu;
            repeat (80) bus_cycle;
            if (!saw_swi3_vector || saw_swi_vector) begin
                $display("FAIL: SWI3 vector selection fff2=%0d fffa=%0d",
                         saw_swi3_vector, saw_swi_vector);
                $fatal(1);
            end
            $display("PASS: SWI3 selects vector FFF2");
        end
    endtask

    task test_nmi_mask;
        begin
            initialize_memory;
            memory[16'h1000] = 8'h8d; // BSR +0 changes S internally.
            memory[16'h1001] = 8'h00;
            reset_cpu;
            wait_for_fetch(16'h1002, 40);
            if (dut.NMIMask !== 1'b1) begin
                $display("FAIL: internal stack motion armed NMI");
                $fatal(1);
            end

            // BSR wrote over the reset vector while S wrapped from zero.
            initialize_memory;
            memory[16'h1000] = 8'h10; // LDS #$0000 must arm NMI.
            memory[16'h1001] = 8'hce;
            memory[16'h1002] = 8'h00;
            memory[16'h1003] = 8'h00;
            reset_cpu;
            wait_for_fetch(16'h1004, 40);
            if (dut.NMIMask !== 1'b0) begin
                $display("FAIL: architectural LDS #0 did not arm NMI");
                $fatal(1);
            end
            $display("PASS: only an architectural S write arms NMI");
        end
    endtask

    task test_reset_latches;
        begin
            initialize_memory;
            nIRQ = 1'b0;
            nFIRQ = 1'b0;
            nNMI = 1'b0;
            nHALT = 1'b0;
            nDMABREQ = 1'b0;
            nRESET = 1'b0;
            repeat (3) bus_cycle;
            if ((dut.rnRESET !== 1'b0) ||
                (dut.NMISample !== 1'b1) ||
                (dut.IRQSample !== 1'b1) ||
                (dut.FIRQSample !== 1'b1) ||
                (dut.HALTSample !== 1'b1) ||
                (dut.DMABREQSample !== 1'b1) ||
                (dut.NMILatched !== 1'b1) ||
                (dut.IRQLatched !== 1'b1) ||
                (dut.FIRQLatched !== 1'b1) ||
                (dut.HALTLatched !== 1'b1) ||
                (dut.DMABREQLatched !== 1'b1)) begin
                $display("FAIL: reset did not force control latches inactive");
                $fatal(1);
            end

            nIRQ = 1'b1;
            nFIRQ = 1'b1;
            nNMI = 1'b1;
            nHALT = 1'b1;
            nDMABREQ = 1'b1;
            nRESET = 1'b1;
            wait_for_fetch(16'h1000, 20);
            $display("PASS: reset control latches are deterministic");
        end
    endtask

    task test_interrupt_avma;
        begin
            initialize_memory;
            memory[16'h1000] = 8'h10; // LDS #$4000
            memory[16'h1001] = 8'hce;
            memory[16'h1002] = 8'h40;
            memory[16'h1003] = 8'h00;
            memory[16'h1004] = 8'h3f; // SWI, full 12-byte frame
            reset_cpu;
            write_phases = 0;
            valid_write_phases = 0;
            invalid_write_seen = 1'b0;
            repeat (80) bus_cycle;
            if (invalid_write_seen || (write_phases != 12) ||
                (valid_write_phases != 12)) begin
                $display("FAIL: interrupt writes=%0d valid=%0d invalid=%0d",
                         write_phases, valid_write_phases,
                         invalid_write_seen);
                $fatal(1);
            end
            $display("PASS: AVMA covers all 12 interrupt stack writes");
        end
    endtask

    initial begin
        @(negedge CLK);
        if ($test$plusargs("SWI3"))
            test_swi3;
        else if ($test$plusargs("NMI_MASK"))
            test_nmi_mask;
        else if ($test$plusargs("RESET_LATCHES"))
            test_reset_latches;
        else if ($test$plusargs("INTERRUPT_AVMA"))
            test_interrupt_avma;
        else if ($test$plusargs("READ_INDEPENDENT"))
            test_read_independent;
        else begin
            $display("FAIL: select one conformance test plusarg");
            $fatal(1);
        end
        $finish;
    end
endmodule
