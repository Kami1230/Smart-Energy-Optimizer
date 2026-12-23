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

    localparam real COMPRESSION   = 100.0;
    localparam real CONTROL_DT_S  = 0.1;
    localparam real CAPACITY_AH   = 27.0;
    localparam real eta_charge    = 0.95;
    localparam real eta_discharge = 0.95;

    // For Scenarios
    localparam real HIGH_SOLAR_A = 5.0;
    localparam real LOW_SOLAR_A  = 1.0;
    localparam real HIGH_LOAD_A  = 5.0;
    localparam real LOW_LOAD_A   = 1.0;

    localparam real INITIAL_SOC  = 0.50;
    localparam real INITIAL_SOC_DIS  = 0.70;
    localparam real INITIAL_SOC_NF = 0.89;
    localparam real INITIAL_SOC_NE = 0.11;

    localparam real RAPID_SOLAR_A  = 8.0;
    localparam real LOW_DEMAND_LOAD_A = 1.0;
    localparam real HIGH_DEMAND_LOAD_A = 12.0;

    localparam integer SCENARIO_TIMEOUTS_NS = 20000;
    localparam integer HIGH_SOLAR_CYCLES = 100;
    localparam integer LOW_SOLAR_CYCLES = 100;
    localparam integer HIGH_LOAD_CYCLES = 50;
    localparam integer LOW_LOAD_CYCLES = 50;

    localparam integer EXTENDED_LOW_GENERATION_STEPS = 300;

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
    int scenario_id;
    string csv_path;

    task automatic start_scenario(
        input real initial_soc,
        input real solar,
        input real load,
        input logic charger_connected,
        input logic load_connected
    );

        rst_n = 1'b0;
        charger_conn = 1'b0;
        load_conn = 1'b0;
        fault_detect = 1'b0;
        fault_clear = 1'b0;

        repeat (2) @(negedge clk);

        soc_real = initial_soc;
        soc = $rtoi(initial_soc * 256.0);

        set_power_inputs(solar, load);

        charger_conn = charger_connected;
        load_conn = load_connected;

        #1 rst_n = 1'b1;
    endtask

    task automatic set_power_inputs(input real solar, input real load);
        solar_amps = solar;
        load_amps = load;
        surplus = $rtoi((solar - load) * 256.0);
    endtask

    task automatic run_high_solar_low_load(input real initial_soc);
        start_scenario(
            initial_soc,            // initial SoC
            HIGH_SOLAR_A,           // solar
            LOW_LOAD_A,             // load
            1'b1,                   // charger connected
            1'b0                    // load connection
        );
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
    endtask

    task automatic run_low_solar_high_load(input real initial_soc);
        start_scenario(
            initial_soc,    // initial SoC
            LOW_SOLAR_A,   // solar
            HIGH_LOAD_A,     // load
            1'b0, // charger connected
            1'b1  // load connection
        );
        @(negedge clk);

        $display("Initial: SoC=%0.3f state=%0d", soc_real, state);
        checks++;
        if (state != DISCHARGING) begin
            errors++;
            $display("FAIL: FSM did not enter DISCHARGING");
        end
        previous_cmd = battery_cmd;

        repeat(3) begin
            @(negedge clk);
            checks++;
            if ($signed(previous_cmd) - $signed(battery_cmd) != 26) begin
                errors++;
                $display("FAIL: command did not ramp down by 26");
            end

            previous_cmd = battery_cmd;
        end

        while (soc > SOC_CRITICAL) begin
            @(negedge clk);
        end
        
        $display("[%0t] Waiting for FSM to leave DISCHARGING", $time);
        wait(state == IDLE && battery_cmd == 0);
        @(negedge clk);
        #1;
        $display("[%0t] FSM returned to IDLE", $time);

        if (soc <= SOC_CRITICAL) begin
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
    endtask

    task automatic run_changing_power;
        start_scenario(
            INITIAL_SOC, 
            HIGH_SOLAR_A, 
            LOW_LOAD_A, 
            1'b1, 
            1'b1);

        repeat (HIGH_SOLAR_CYCLES) @(negedge clk);
        #1;
        checks++;

        if (state !== CHARGING) begin
            errors++;
            $display("FAIL: FSM did not reach CHARGING");
        end
        checks++;
        if (battery_cmd <= 0) begin
            errors++;
            $display("FAIL: Command not positive");
        end

        set_power_inputs(LOW_SOLAR_A, HIGH_LOAD_A);
        @(negedge clk);
        #1;
        checks++;
        if (state !== IDLE) begin
            errors++;
            $display("FAIL: FSM did not reach IDLE");
        end

        repeat (LOW_SOLAR_CYCLES) @(negedge clk);
        #1;
        checks++;

        if (state !== DISCHARGING) begin
            errors++;
            $display("FAIL: FSM did not reach DISCHARGING");
        end
        checks++;
        if (battery_cmd >= 0) begin
            errors++;
            $display("FAIL: Command not negative");
        end
        
        set_power_inputs(HIGH_SOLAR_A, LOW_LOAD_A);
        @(negedge clk);
        #1;
        checks++;
        if (state !== IDLE) begin
            errors++;
            $display("FAIL: FSM did not reach IDLE");
        end

        repeat (HIGH_SOLAR_CYCLES) @(negedge clk);
        #1;
        checks++;

        if (state !== CHARGING) begin
            errors++;
            $display("FAIL: FSM did not reach CHARGING");
        end
        checks++;
        if (battery_cmd <= 0) begin
            errors++;
            $display("FAIL: Command not positive");
        end
    endtask

    task automatic run_rapidly_changing_demand;
        start_scenario(
        INITIAL_SOC, 
        RAPID_SOLAR_A, 
        LOW_DEMAND_LOAD_A, 
        1'b1, 
        1'b1);

        repeat(5) begin
            repeat (LOW_LOAD_CYCLES) @(negedge clk);
            #1;
            checks++;

            if (state !== CHARGING) begin
                errors++;
                $display("FAIL: FSM did not reach CHARGING");
            end
            checks++;
            if (battery_cmd <= 0) begin
                errors++;
                $display("FAIL: Command not positive");
            end

            set_power_inputs(RAPID_SOLAR_A, HIGH_DEMAND_LOAD_A);
            @(negedge clk);
            #1;
            checks++;
            if (state !== IDLE) begin
                errors++;
                $display("FAIL: FSM did not reach IDLE");
            end

            repeat (HIGH_LOAD_CYCLES - 1) @(negedge clk);
            #1;
            previous_cmd = battery_cmd;

            @(negedge clk);
            #1;
            checks++;

            if (state !== DISCHARGING) begin
                errors++;
                $display("FAIL: FSM did not reach DISCHARGING");
            end
            checks++;
            if ($signed(previous_cmd) - $signed(battery_cmd) != 26) begin
                errors++;
                $display("FAIL: FAIL command did not ramp down");
            end

            set_power_inputs(RAPID_SOLAR_A, LOW_DEMAND_LOAD_A);
            @(negedge clk);
            #1;
            checks++;
            if (state !== IDLE) begin
                errors++;
                $display("FAIL: FSM did not reach IDLE");
            end
        end
    endtask

    task automatic run_extended_low_generation;
        run_low_solar_high_load(INITIAL_SOC_DIS);

        repeat(EXTENDED_LOW_GENERATION_STEPS) begin
            @(negedge clk);
            #1;
            checks++;
            if (state !== IDLE || battery_cmd !== 0) begin
                errors++;
                $display("FAIL: protection did not hold");
            end
        end
    endtask

    task automatic run_dead_zone;
        integer phase;
        real load;

        start_scenario(
            INITIAL_SOC, 
            HIGH_SOLAR_A, 
            LOW_LOAD_A, 
            1'b1, 
            1'b1
        );

        for (phase = 0; phase < 3; phase++) begin
            if (phase == 0) begin
                set_power_inputs(LOW_SOLAR_A, HIGH_LOAD_A);
                load = 5.0;
            end else begin
                set_power_inputs(HIGH_SOLAR_A, LOW_LOAD_A);
                if (phase == 1)
                    load = 3.0;
                else
                    load = 1.0;
            end

            repeat (8) @(negedge clk);
            #1;
            checks++;
            if ((phase == 0 && (state !== DISCHARGING || ($signed(battery_cmd) < 0) !== 1'b1)) ||
                (phase != 0 && (state !== CHARGING || ($signed(battery_cmd) > 0) !== 1'b1))) begin
                errors++;
                $display("FAIL: dead-zone setup did not reach active state");
            end

            set_power_inputs(3.0, load);
            @(negedge clk);
            #1;
            checks++;
            if (state !== IDLE) begin
                errors++;
                $display("FAIL: FSM did not enter IDLE at surplus %0.1f A", 3.0 - load);
            end

            repeat (10) @(negedge clk);
            #1;
            checks++;
            if (state !== IDLE || battery_cmd !== 0) begin
                errors++;
                $display("FAIL: command did not reach zero at surplus %0.1f A", 3.0 - load);
            end
        end
    endtask

    task automatic run_fault_cutoff;
        start_scenario(
            INITIAL_SOC,            // initial SoC
            HIGH_SOLAR_A,           // solar
            LOW_LOAD_A,             // load
            1'b1,                   // charger connected
            1'b0                    // load connection
        );

        @(negedge clk);
        $display("Initial: SoC=%0.3f state=%0d", soc_real, state);
        checks++;
        if (state != CHARGING) begin
            errors++;
            $display("FAIL: FSM did not enter CHARGING");
        end

        wait(battery_cmd > 0)

        fault_detect = 1'b1;
        
        repeat(4) begin
            @(posedge clk);
            #1
            checks++;
            if (state !== FAULT) begin
                errors++;
                $display("FAIL: FSM did not reach fail");
            end
            checks++;
            if (battery_cmd !== 0) begin
                errors++;
                $display("FAIL: Command did not reach zero");
            end
        end

        fault_detect = 0;

        @(posedge clk);
        #1;

        checks++;
        if (state !== FAULT) begin
            errors++;
            $display("FAIL: FSM did not reach fail");
        end

        fault_clear = 1'b1;

        @(posedge clk);            
        #1;
        checks++;
        if (state !== IDLE) begin
            errors++;
            $display("FAIL: FSM did not reach idle");
        end
        checks++;
        if (battery_cmd !== 0) begin
            errors++;
            $display("FAIL: Command did not reach zero");
        end

        fault_clear = 0;
    endtask
    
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
            
            checks++;
            if ((soc_real > 1.0) || (soc_real < 0.0)) begin
                errors++;
                $display("FAIL: clamping failed");
            end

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
        if (!$value$plusargs("SCENARIO=%d", scenario_id))
            $fatal(1, "Missing +SCENARIO=<number>");
        if (scenario_id < 0 || scenario_id > 8)
            $fatal(1, "Invalid scenario ID: %0d", scenario_id);

        if (scenario_id == 1)
            csv_path = "results/high_solar_low_load.csv";
        else if (scenario_id == 2)
            csv_path = "results/low_solar_high_load.csv";
        else if (scenario_id == 3)
            csv_path = "results/charging_power.csv";
        else if (scenario_id == 4)
            csv_path = "results/nearly_full.csv";
        else if (scenario_id == 5)
            csv_path = "results/nearly_empty.csv";
        else if (scenario_id == 6)
            csv_path = "results/rapidly_changing_demand.csv";
        else if (scenario_id == 7)
            csv_path = "results/extended_low_generation.csv";
        else if (scenario_id == 0)
            csv_path = "results/dead_zone_test.csv";
        else if (scenario_id == 8)
            csv_path = "results/fault_cutoff.csv";

        csv_file = $fopen(csv_path, "w");

        if (csv_file == 0)
            $fatal(1, "Could not open CSV file");

        $fdisplay(csv_file, "time_s,soc,solar_a,load_a,surplus_a,state,command_a,charger_conn,load_conn,fault_detect");

        $dumpfile("closed_loop.vcd");
        $dumpvars(0, closed_loop_tb);

        if (scenario_id == 1)
            run_high_solar_low_load(INITIAL_SOC);
        else if (scenario_id == 2)
            run_low_solar_high_load(INITIAL_SOC_DIS);
        else if (scenario_id == 3)
            run_changing_power();
        else if (scenario_id == 4)
            run_high_solar_low_load(INITIAL_SOC_NF);
        else if (scenario_id == 5)
            run_low_solar_high_load(INITIAL_SOC_NE);
        else if (scenario_id == 6)
            run_rapidly_changing_demand();
        else if (scenario_id == 7)
            run_extended_low_generation();
        else if (scenario_id == 0)
            run_dead_zone();
        else if (scenario_id == 8)
            run_fault_cutoff();
        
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
        #(SCENARIO_TIMEOUTS_NS);
        if (csv_file != 0)
            $fclose(csv_file);
        $fatal(1, "TIMEOUT: simulation did not finish");
    end
endmodule