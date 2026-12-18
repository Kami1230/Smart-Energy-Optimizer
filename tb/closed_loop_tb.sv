`timescale 1ns/1ps
import battery_fsm_pkg::*;

module closed_loop_tb;
    logic clk = 0, rst_n = 0;
    fixed_t surplus = 0;
    fixed_t soc = 16'sd128; // 0.50 in Q8.8
    fixed_t battery_cmd, previous_cmd;

    logic charger_conn = 0;
    logic load_conn = 0;
    logic fault_detect = 0;
    logic fault_clear = 0;
    state_t state;

    localparam real COMPRESSION  = 3600.0;
    localparam real CONTROL_DT_S = 0.1;
    localparam real CAPACITY_AH  = 27.0;

    localparam real eta_charge = 0.95;
    localparam real eta_discharge = 0.95;

    real soc_real = 0.50;
    real command_amps;
    real soc_change;
    real solar_amps = 5.0;
    real load_amps = 1.0;

    battery_fsm dut (.*);
    always #5 clk = ~clk;

    int checks = 0, errors = 0;
    int csv_file;
    int plant_step = 0;

    always @(negedge clk) begin
        if (!rst_n) begin
            soc_real = 0.50;
            soc = 16'sd128;
        end else begin
            command_amps = $itor($signed(battery_cmd)) / 256.0;
            soc_change = (command_amps * CONTROL_DT_S * COMPRESSION)
                         / (CAPACITY_AH * 3600.0);
            if (command_amps > 0)
                soc_change = soc_change * eta_charge;
            else if (command_amps < 0)
                soc_change = soc_change / eta_discharge;
            soc_real = soc_real + soc_change;

            if (soc_real > 1.0)
                soc_real = 1.0;
            else if (soc_real < 0.0)
                soc_real = 0.0;

            soc = $rtoi(soc_real * 256.0);
        end

        if (rst_n) begin
            $fdisplay(csv_file,  "%0.1f,%0.6f,%0.3f,%0.3f,%0.3f,%0d,%0.3f,%0d,%0d,%0d",
                plant_step * CONTROL_DT_S,
                soc_real,
                solar_amps,
                load_amps,
                $itor($signed(surplus)) / 256.0,
                state,
                $itor($signed(battery_cmd)) / 256.0,
                charger_conn,
                load_conn,
                fault_detect
            );
            plant_step++;
        end
    end

    initial begin
        csv_file = $fopen("results/high_solar_low_load.csv", "w");

        if (csv_file == 0)
            $fatal(1, "Could not open CSV file");

        $fdisplay(csv_file, "time_s,soc,solar_a,load_a,surplus_a,state,command_a,charger_conn,load_conn,fault_detect");

        $dumpfile("closed_loop.vcd");
        $dumpvars(0, closed_loop_tb);

        rst_n = 1'b0;
        repeat (2) @(negedge clk);
        surplus = $rtoi((solar_amps - load_amps) * 256); // +4.0 A
        charger_conn = 1'b1;
        load_conn = 1'b0;
        #1 rst_n = 1'b1;

        @(negedge clk);
        $display("Initial: SoC=%0.3f state=%0d", soc_real, state);
        checks++;
        if (state != CHARGING) begin
            errors++;
            $display("FAIL: FSM did not enter CHARGING");
        end
        previous_cmd = battery_cmd;

        repeat(3) begin
            @(negedge clk);
            checks++;
            if ($signed(battery_cmd) - $signed(previous_cmd) != 26) begin
                errors++;
                $display("FAIL: command did not ramp by 26");
            end

            previous_cmd = battery_cmd;
        end

        while (soc < SOC_FULL) begin
            @(negedge clk);
        end
        
        $display("[%0t] Waiting for FSM to leave CHARGING", $time);
        wait(state == IDLE && battery_cmd == 0);
        @(negedge clk);
        #1;
        $display("[%0t] FSM returned to IDLE", $time);

        if (soc >= SOC_FULL) begin
            checks++;
        end
        else begin
            errors++;
            checks++;
        end
        if (state == IDLE) begin
            checks++;
        end
        else begin
            errors++;
            checks++;
        end
        if (battery_cmd == 0) begin
            checks++;
        end
        else begin
            errors++;
            checks++;
        end

        $display("Final:   SoC=%0.3f state=%0d command=%0.3f A",
                 soc_real, state, $itor($signed(battery_cmd)) / 256.0);
        $display("-----------------------------------------------");
        $display("%0d checks, %0d failures", checks, errors);

        $fclose(csv_file);
        if (errors == 0) begin
            $display("ALL CHECKS PASSED");
            $finish;
        end else begin
            $fatal(1, "CLOSED-LOOP CHECKS FAILED");
        end
    end
    initial begin
        #2000;
        if (csv_file != 0)
            $fclose(csv_file);
        $fatal(1, "TIMEOUT: simulation did not finish");
    end
endmodule