"""Silent (output gain 0, muted) board validation of kr260_anc3_nlms.

Checks: bit-exact Phase4 before and after an NLMS run, FxLMS live-record with
mu 0 (must report the legacy update) and mu 83886 (must report NLMS with a
nonzero gain and xf power and zero live faults), and tool rejection of an
out-of-range mu. Live SHAT: the 2026-11-21 board identification. No speaker
output is produced (-g 0), so these are digital/transport checks only.
"""
import json, os, re, shlex
from pathlib import Path
for k in ("OPENSSL_CONF", "OPENSSL_ENGINES", "OPENSSL_MODULES"): os.environ.pop(k, None)
import paramiko

HERE = Path(__file__).resolve().parent; REPO = HERE.parents[3]
HOST = "192.168.2.226"; BASE = "/home/ubuntu/kr260_anc3_nlms/test"; TOOL = BASE + "/kr260_anc_tool"
PASS = re.search(r"`ubuntu`/`([^`]+)`", (REPO / "AGENTS.md").read_text()).group(1)
SHAT = REPO / "lab/results/2026-11-21_anc3_random_noise/identify_b_shat.hex"
c = paramiko.SSHClient(); c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
c.connect(HOST, username="ubuntu", password=PASS, look_for_keys=False, allow_agent=False, timeout=15)

def run(cmd, label, root=False, ok=(0,)):
    remote = "sudo -S -p '' bash -c " + shlex.quote(cmd) if root else cmd
    i, o, e = c.exec_command(remote, timeout=180)
    if root: i.write(PASS + "\n"); i.flush()
    data = o.read().decode() + e.read().decode(); code = o.channel.recv_exit_status()
    (HERE / (label + ".log")).write_text(f"$ {cmd}\nexit={code}\n" + data)
    if code not in ok: raise RuntimeError(f"{label}: exit {code}: {data[-1500:]}")
    return data, code

def field(text, name):
    m = re.search(r"^" + name + r"=(\S+)", text, re.M); return m.group(1) if m else None

res = {"board": HOST, "app": "kr260_anc3_nlms"}
try:
    names, _ = run("for f in /sys/class/uio/uio*/name; do echo \"$f $(cat \"$f\")\"; done", "v_uio")
    dev = {l.split(maxsplit=1)[1]: "/dev/" + l.split("/")[4] for l in names.splitlines()}
    flags = " -r " + dev["kr260_axil_regs"] + " -u " + dev.get("dma", dev.get("axi_dma_0"))
    res["uio"] = flags.strip()
    apps, _ = run("xmutil listapps", "v_apps", True)
    assert re.search(r"kr260_anc3_nlms\s.*\s0,?\s*$", apps, re.M), "kr260_anc3_nlms not active"
    run("if pgrep -x kr260_anc_tool; then exit 1; fi", "v_idle")
    s = c.open_sftp(); vec = BASE + "/phase4_data/"; run("mkdir -p " + vec, "v_mkdir")
    items = [("-s", "shat_final_q23_hex"), ("-p", "s_true_q23_int"), ("-x", "x_q23_int"),
             ("-d", "d_q23_int"), ("-y", "y_q23_int"), ("-e", "e_q23_int")]
    for _, n in items: s.put(str(REPO / "matlab/matlab_out_bittrue_fixed_v2_24k" / (n + ".txt")), vec + n + ".txt")
    s.put(str(SHAT), BASE + "/live_shat.hex"); s.close()
    p4 = TOOL + " phase4 " + " ".join(f + " " + vec + n + ".txt" for f, n in items) + flags
    out, _ = run(p4, "v_phase4_before", True)
    assert "PHASE4_CLOSED_LOOP: PASS" in out and "Y_COMPARE total=48000 mismatches=0" in out
    res["phase4_before"] = "48000/48000 exact"
    common = " -s " + BASE + "/live_shat.hex -g 0 -l 65536 -t 2"
    for label, mu, want in (("v_live_mu0", 0, "legacy"), ("v_live_mu83886", 83886, "nlms")):
        out, _ = run(TOOL + " live-record" + common + " --fxlms-nlms-mu " + str(mu) +
                     " -o " + BASE + "/" + label + flags, label, True)
        st, _ = run(TOOL + " status" + flags, label + "_status", True)
        r = {k: field(out, k) for k in ("fxlms_update", "fxlms_nlms_mu_q23", "fxlms_nlms_gain_q19", "fxlms_xf_power_q23")}
        r["live_faults"] = field(st.replace(" ", "\n"), "live_faults")
        r["record_ovf"] = field(st.replace(" ", "\n"), "wav_record_ovf")
        assert r["fxlms_update"] == want, r
        assert r["live_faults"] == "0x0" and r["record_ovf"] == "0", r
        if mu:
            assert int(r["fxlms_nlms_mu_q23"]) == mu and int(r["fxlms_nlms_gain_q19"]) > 0 and int(r["fxlms_xf_power_q23"]) > 0, r
        res[label] = r
    out, code = run(TOOL + " live-record" + common + " --fxlms-nlms-mu 8388608 -o " + BASE + "/v_bad" + flags,
                    "v_reject_mu", True, ok=(1, 2))
    assert "--fxlms-nlms-mu must be" in out; res["reject_out_of_range_mu"] = f"exit {code}"
    out, _ = run(p4, "v_phase4_after", True)
    assert "PHASE4_CLOSED_LOOP: PASS" in out and "Y_COMPARE total=48000 mismatches=0" in out
    res["phase4_after_nlms"] = "48000/48000 exact"
    st, _ = run(TOOL + " status" + flags, "v_status_final", True); res["final_status"] = st.strip()
    (HERE / "validation.json").write_text(json.dumps(res, indent=2) + "\n")
    print("ANC3_NLMS_SILENT_VALIDATION_PASS"); print(json.dumps({k: v for k, v in res.items() if k != "final_status"}, indent=1))
finally:
    c.close()
