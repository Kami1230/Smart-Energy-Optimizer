scriptDir = fileparts(mfilename('fullpath'));
repoRoot = fileparts(scriptDir);
csvPath = fullfile(repoRoot, 'results', 'high_solar_low_load.csv');

if ~isfile(csvPath)
    error('CSV file not found: %s. Run the closed-loop testbench first.', csvPath);
end

data = readtable(csvPath);

stairs(data.time_s, data.state);
yticks(0:4);
yticklabels({'IDLE', 'CHARGING', 'DISCHARGING', 'LOAD_SHED', 'FAULT'});

xlabel('Time (s)');
ylabel('Controller State');
title('Closed Loop Controller State Over Time');
grid on;