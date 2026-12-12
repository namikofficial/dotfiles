#!/usr/bin/env python3
"""Session baseline miner (Claude store): tool-use/error/repeat/correction
counts over ~/.claude/projects/*.jsonl. Saved 2026-12-12 from the
AGENT_CONTEXT_PLAN audit so before/after measurement (§14) re-runs the
same script. Read-only; prints aggregates only. Caveat: re-injected
prompts inflate correction counts — directional, not exact rates."""
import json, glob, os, re, collections, pathlib
def texts(msg):
    out=[]
    c=(msg or {}).get("content")
    if isinstance(c,str): out.append(c)
    elif isinstance(c,list):
        for b in c:
            if isinstance(b,dict):
                if b.get("type")=="text" and "text" in b: out.append(b["text"])
                elif b.get("type")=="tool_use":
                    inp=b.get("input") or {}
                    for k in ("command","file_path","path","pattern","query"):
                        if k in inp: out.append(f"TOOL:{b.get('name')}:{k}:{str(inp[k])[:200]}")
                    out.append(f"TOOLUSE:{b.get('name')}")
                elif b.get("type")=="tool_result":
                    out.append("TOOLRESULT_ERR" if b.get("is_error") else "TOOLRESULT_OK")
                elif "content" in b and isinstance(b["content"],str): out.append(b["content"][:500])
    return out

files=glob.glob(os.path.expanduser("~/.claude/projects/*/*.jsonl"))
corr_res={
 "stop/dont/do-not": r"\b(don'?t|do not|stop|never|no need)\b",
 "always/remember": r"\b(always|remember|make sure|ensure)\b",
 "already-told/again": r"\b(again|already (told|said|asked)|as i (said|mentioned)|i told you)\b",
 "wrong/mistake/frustration": r"\b(wrong|mistake|error|broken|not working|doesn'?t work|failed|fail|issue|problem)\b",
 "why/how question": r"^\s*(why|how)\b",
 "just/do it imperative short": r"^\s*(just|please|fix|make|create|update|change|add|remove|delete)\b",
 "context-missing refs": r"\b(mentioned|previous|earlier|above|that file|this repo|same as)\b",
}
corr=collections.Counter(); corr_files=collections.Counter()
tooluse=collections.Counter(); toolerr=0; toolok=0; sessions_with_err=set()
cmd_counter=collections.Counter(); cmd_in_session_repeat=0
user_lens=[]; per_sess_err=[]
sample_corr=[]
for f in files:
    proj=pathlib.Path(f).parent.name
    sess_cmds=collections.Counter(); errs=0; seen_corr=set()
    try:
        for line in open(f,errors="ignore"):
            if '"type":"user"' not in line and '"type": "user"' not in line and "tool_use" not in line and '"is_error"' not in line: continue
            try: o=json.loads(line)
            except: continue
            t=o.get("type"); m=o.get("message") or {}
            if t=="user" and m.get("role")=="user":
                for tx in texts(m):
                    if tx.startswith("TOOL"): continue
                    user_lens.append(len(tx))
                    low=tx.lower()
                    for name,pat in corr_res.items():
                        if re.search(pat,low,re.M):
                            corr[name]+=1
                            if name not in seen_corr: corr_files[name]+=1; seen_corr.add(name)
                    if any(re.search(corr_res[k],low) for k in ("already-told/again","wrong/mistake/frustration")) and len(sample_corr)<40 and len(tx)<300:
                        sample_corr.append((proj,tx.strip().replace("\n"," ")[:180]))
            # tool uses wherever
            for tx in texts(m):
                if tx.startswith("TOOLUSE:"): tooluse[tx[8:]]+=1
                elif tx=="TOOLRESULT_ERR": toolerr+=1; errs+=1; sessions_with_err.add(f)
                elif tx=="TOOLRESULT_OK": toolok+=1
                elif tx.startswith("TOOL:") and ":command:" in tx:
                    cmd=tx.split(":command:",1)[1].strip()
                    sess_cmds[cmd]+=1; cmd_counter[cmd[:120]]+=1
    except Exception as e: pass
    per_sess_err.append(errs)
    cmd_in_session_repeat+=sum(v-1 for v in sess_cmds.values() if v>1)
print(f"CLAUDE files={len(files)} user_msgs={len(user_lens)} median_user_len={sorted(user_lens)[len(user_lens)//2] if user_lens else 0}")
print("tooluse",tooluse.most_common(15))
print(f"tool_err={toolerr} ok={toolok} sessions_with_err={len(sessions_with_err)} max_err_per_sess={max(per_sess_err or [0])}")
print(f"exact_repeat_cmd_within_sessions={cmd_in_session_repeat}")
print("TOP repeated commands:")
for c,n in cmd_counter.most_common(20): print(n,repr(c[:140]))
print("\nCORRECTION patterns (msgs, files):")
for k,v in corr.most_common(): print(k,v,corr_files[k])
print("\nSAMPLE correction/frustration user msgs:")
for p,t in sample_corr[:25]: print("-",p,"|",t)
