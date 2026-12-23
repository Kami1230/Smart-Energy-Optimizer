scriptDir = fileparts(mfilename('fullpath'));
repoRoot = fileparts(scriptDir);

resultsFolder = fullfile(repoRoot, 'results');

plotsFolder = fullfile(resultsFolder, 'plots');

csvFiles = dir(fullfile(resultsFolder, '*.csv'));

if ~isfolder(plotsFolder)
    mkdir(plotsFolder);
end

for file = 1:numel(csvFiles)
    csvPath = fullfile(resultsFolder, csvFiles(file).name);
    
    if ~isfile(csvPath)
        error('CSV file not found: %s. Run the closed-loop testbench first.', csvPath);
    end

    data = readtable(csvPath);
    [~, name, ~] = fileparts(csvFiles(file).name);
    scenarioName = strrep(name, '_', ' ');

    figure('Color', 'w');
    tiledlayout(3, 1, 'TileSpacing', 'compact', 'Padding', 'compact');

    ax = nexttile;
    plot(data.time_s, data.soc, 'Color', [0 0.35 0.7], 'LineWidth', 1.5);
    set(ax, 'Color', 'w', 'XColor', 'k', 'YColor', 'k');
    yline(0.90, '--', 'SOC Full', 'Color', [0.35 0.35 0.35]);
    yline(0.10, '--', 'SOC Critical', 'Color', [0.35 0.35 0.35]);
    ylim([0 1]);
    grid on;
    title([scenarioName ' - closed-loop results'], 'Interpreter', 'none', 'Color', 'k');
    ylabel('SoC', 'Color', 'k');

    ax = nexttile;
    surplusLine = plot(data.time_s, data.surplus_a, 'Color', [0 0.35 0.7], 'LineWidth', 1.5);
    set(ax, 'Color', 'w', 'XColor', 'k', 'YColor', 'k');
    hold on;
    commandLine = plot(data.time_s, data.command_a, 'Color', [0.8 0.3 0], 'LineWidth', 1.5);
    yline(2.0, '--', '+2 A dead zone', 'Color', [0.35 0.35 0.35]);
    yline(-2.0, '--', '-2 A dead zone', 'Color', [0.35 0.35 0.35]);
    yline(0.0, ':', 'zero', 'Color', [0.35 0.35 0.35]);
    hold off;
    legend([surplusLine commandLine], {'Surplus', 'Battery command'}, ...
        'Location', 'northoutside', 'Orientation', 'horizontal', 'TextColor', 'k', 'Color', 'w');
    grid on;
    ylabel('Current (A)', 'Color', 'k');

    ax = nexttile;
    stairs(data.time_s, data.state, 'Color', [0 0.35 0.7], 'LineWidth', 1.5);
    set(ax, 'Color', 'w', 'XColor', 'k', 'YColor', 'k', 'TickLabelInterpreter', 'none');
    yticks(0:4);
    yticklabels({'IDLE', 'CHARGING', 'DISCHARGING', 'LOAD_SHED', 'FAULT'});
    ylim([-0.2 4.2]);
    grid on;
    xlabel('Time (s)', 'Color', 'k');
    ylabel('Controller state', 'Color', 'k');
    pause(1); % Pause to allow viewing each plot before moving to the next one

    exportgraphics(gcf, fullfile(plotsFolder, [name, '.png']));

    clf; % Clear the figure for the next plot
end