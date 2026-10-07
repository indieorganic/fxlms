function report=acoustic_anc_model_metrics(report,d,e,z,fs,Q)
% Compare every result to the same measured pre-ANC baseline.
baseline=report.measured_tone_amplitudes(1);
report.subtract_response.change_vs_measured_pre_db=20*log10(report.subtract_response.late_error_tone_amplitude/baseline);
report.add_response.change_vs_measured_pre_db=20*log10(report.add_response.late_error_tone_amplitude/baseline);
i=(numel(d)-2*fs+1):(numel(d)-fs);
n=(0:numel(i)-1)'/fs;A=[cos(2*pi*300*n),sin(2*pi*300*n),ones(size(n))];
me=A\(double(e(i))/Q);plus=A\(double(d(i))/Q+z(i));minus=A\(double(d(i))/Q-z(i));
me=me(1)-1i*me(2);plus=plus(1)-1i*plus(2);minus=minus(1)-1i*minus(2);
report.replay_prediction=struct('measured_tone_amplitude',abs(me),'add_response_tone_amplitude',abs(plus),'subtract_response_tone_amplitude',abs(minus),'add_response_magnitude_error_db',20*log10(abs(plus)/abs(me)),'add_response_phase_error_deg',angle(plus/me)*180/pi,'subtract_response_magnitude_error_db',20*log10(abs(minus)/abs(me)),'subtract_response_phase_error_deg',angle(minus/me)*180/pi);
end
