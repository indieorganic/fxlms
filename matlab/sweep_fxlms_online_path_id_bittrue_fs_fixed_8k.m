function results = sweep_fxlms_online_path_id_bittrue_fs_fixed(rootdir)
% sweep_fxlms_online_path_id_bittrue_fs_fixed
% Compare corrected ANC model at 8/16/24/48 kHz.
%
% Usage:
%   results = sweep_fxlms_online_path_id_bittrue_fs_fixed
%   results = sweep_fxlms_online_path_id_bittrue_fs_fixed('sweep_out')

if nargin < 1 || isempty(rootdir)
    rootdir = 'sweep_out_fixed';
end
if ~exist(rootdir,'dir')
    mkdir(rootdir);
end

fs_list = [8000 16000 24000 48000];
results = repmat(struct(), numel(fs_list), 1);

for i = 1:numel(fs_list)
    Fs = fs_list(i);
    outdir = fullfile(rootdir, sprintf('%dk', round(Fs/1000)));
    stats = gen_fxlms_online_path_id_bittrue_fs_fixed(Fs, outdir, false);
    stats.status = 'ok';
    results(i) = stats;
end

% Keep only successful runs for tables/plots
ok = arrayfun(@(s) isfield(s,'status') && strcmp(s.status,'ok'), results);
r = results(ok);

if isempty(r)
    fprintf('No successful runs.\n');
    return;
end

T = table([r.Fs].', [r.PATH_LEN].', [r.CTRL_LEN].', [r.path_amp_fix].', ...
          [r.s_l1].', [r.p_l1].', [r.shat_rms_err].', [r.noise_reduction_db].', ...
          [r.mean_abs_xf].', [r.mean_gain_anc].', [r.sat_mul].', [r.sat_dot].', ...
          [r.sat_id].', [r.sat_anc].', ...
    'VariableNames', {'Fs_Hz','PATH_LEN','CTRL_LEN','PathAmpFix','S_L1','P_L1', ...
                      'ShatRmsErr','NoiseReduction_dB','MeanAbsXf','MeanGainAnc', ...
                      'SatMul','SatDot','SatID','SatANC'});

disp(T);
writetable(T, fullfile(rootdir,'sweep_summary.csv'));
save(fullfile(rootdir,'sweep_results.mat'),'results','T');

figure('Name','Corrected ANC Fs Sweep','Color','w');
subplot(2,2,1);
plot(T.Fs_Hz/1000, T.NoiseReduction_dB, '-o','LineWidth',1.5); grid on;
xlabel('Fs (kHz)'); ylabel('dB'); title('Steady Noise Reduction');

subplot(2,2,2);
plot(T.Fs_Hz/1000, T.ShatRmsErr, '-o','LineWidth',1.5); grid on;
xlabel('Fs (kHz)'); ylabel('RMS'); title('S-hat RMS Error');

subplot(2,2,3);
plot(T.Fs_Hz/1000, T.MeanAbsXf, '-o','LineWidth',1.5); grid on;
xlabel('Fs (kHz)'); ylabel('mean |x_f|'); title('Filtered-X Magnitude');

subplot(2,2,4);
plot(T.Fs_Hz/1000, T.SatANC + T.SatDot + T.SatMul, '-o','LineWidth',1.5); grid on;
xlabel('Fs (kHz)'); ylabel('count'); title('Saturation/Overflow Proxy');

fprintf('Sweep complete. Summary written to %s\n', fullfile(rootdir,'sweep_summary.csv'));

end
