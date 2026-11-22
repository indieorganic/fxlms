"""Silent (-g 0) check of the NLMS default (25166) on kr260_anc3_nlms after rebuilding the
on-board tool from the working-tree kr260_anc3_tool.c. Checks: omitted option -> nlms 25166;
explicit 0 -> legacy; Phase4 48000/48000 exact afterwards; zero live faults/overflow.
Digital/transport checks only; no speaker output."""
import json, os, re, shlex
from pathlib import Path
for k in ("OPENSSL_CONF", "OPENSSL_ENGINES", "OPENSSL_MODULES"): os.environ.pop(k, None)
import paramiko

HERE = Path(__file__).resolve().parent; REPO = HERE.parents[3]
HOST = "192.168.2.226"; BASE = "/home/ubuntu/kr260_anc3_nlms/test"; TOOL = BASE + "/kr260_anc_tool"
PASS = re.search(r"`ubuntu`/`([^`]+)`", (REPO / "AGENTS.md").read_text()).group(1)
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
field = lambda t, n: (lambda m: m.group(1) if m else None)(re.search(r"^" + n + r"=(\S+)", t, re.M))

res = {"board": HOST, "app": "kr260_anc3_nlms"}
try:
    names, _ = run("for f in /sys/class/uio/uio*/name; do echo \"$f $(cat \"$f\")\"; done", "uio")
    dev = {l.split(maxsplit=1)[1]: "/dev/" + l.split("/")[4] for l in names.splitlines()}
    flags = " -r " + dev["kr260_axil_regs"] + " -u " + dev.get("dma", dev.get("axi_dma_0")); res["uio"] = flags.strip()
    apps, _ = run("xmutil listapps", "apps", True)
    assert re.search(r"kr260_anc3_nlms\s.*\s0,?\s*$", apps, re.M), "kr260_anc3_nlms not active"
    run("if pgrep -x kr260_anc_tool; then exit 1; fi", "idle")
    run("cp " + TOOL + " " + TOOL + ".pre_default_mu && cp " + BASE + "/kr260_anc_tool.c " + BASE + "/kr260_anc_tool.c.pre_default_mu", "backup")
    s = c.open_sftp(); s.put(str(REPO / "kr260_dma/sw/kr260_anc3_tool.c"), BASE + "/kr260_anc_tool.c"); s.close()
    run("gcc -O2 -Wall -Wextra -Werror -o " + TOOL + " " + BASE + "/kr260_anc_tool.c -lm -lpthread", "compile")
    res["tool_sha256"], _ = run("sha256sum " + BASE + "/kr260_anc_tool.c", "src_hash")
    common = " -s " + BASE + "/live_shat.hex -g 0 -l 65536 -t 2"
    for label, opt, want, mu in (("live_default", "", "nlms", 25166), ("live_explicit0", " --fxlms-nlms-mu 0", "legacy", 0)):
        out, _ = run(TOOL + " live-record" + common + opt + " -o " + BASE + "/dm_" + label + flags, label, True)
        st, _ = run(TOOL + " status" + flags, label + "_status", True)
        r = {k: field(out, k) for k in ("fxlms_update", "fxlms_nlms_mu_q23", "fxlms_nlms_gain_q19", "fxlms_xf_power_q23")}
        r["live_faults"] = field(st.replace(" ", "\n"), "live_faults"); r["record_ovf"] = field(st.replace(" ", "\n"), "wav_record_ovf")
        assert r["fxlms_update"] == want and int(r["fxlms_nlms_mu_q23"]) == mu, r
        assert r["live_faults"] == "0x0" and r["record_ovf"] == "0", r
        if mu: assert int(r["fxlms_nlms_gain_q19"]) > 0 and int(r["fxlms_xf_power_q23"]) > 0, r
        res[label] = r
    vec = BASE + "/phase4_data/"
    items = [("-s", "shat_final_q23_hex"), ("-p", "s_true_q23_int"), ("-x", "x_q23_int"), ("-d", "d_q23_int"), ("-y", "y_q23_int"), ("-e", "e_q23_int")]
    out, _ = run(TOOL + " phase4 " + " ".join(f + " " + vec + n + ".txt" for f, n in items) + flags, "phase4_after", True)
    assert "PHASE4_CLOSED_LOOP: PASS" in out and "Y_COMPARE total=48000 mismatches=0" in out; res["phase4_after"] = "48000/48000 exact"
    st, _ = run(TOOL + " status" + flags, "status_final", True); res["final_status"] = st.strip()
    (HERE / "validation.json").write_text(json.dumps(res, indent=2) + "\n")
    print("DEFAULT_MU_VALIDATION_PASS"); print(json.dumps({k: v for k, v in res.items() if k != "final_status"}, indent=1))
finally:
    c.close()
