#!/usr/bin/env python3
"""Session baseline miner (Claude tool-errors + Codex Dec sample):
error categories and cwd distribution. Saved 2026-12-12 from the
AGENT_CONTEXT_PLAN audit (§14 before/after). Read-only; aggregates only."""
import json,glob,os,re,collections,pathlib
# --- Claude tool_result error text categories ---
cats=collections.Counter(); examples={}
pat={
 "file/not found":r"(no such file|not found|does not exist|ENOENT)",
 "permission/denied":r"(permission denied|not permitted|EACCES)",
 "timeout":r"(timed out|timeout)",
 "port in use":r"(EADDRINUSE|address already in use)",
 "adb/no device":r"(no devices|device .* not found|adb:|emulator.*not)",
 "command not found":r"(command not found|No such file or directory.*bin)",
 "git conflict/dirty":r"(conflict|unmerged|would be overwritten|nothing to commit)",
 "type/build error":r"(error TS|FAIL|✗|panicked|exception|Traceback)",
 "rate/model/429":r"(429|rate limit|overloaded|400.*model)",
 "killed/OOM":r"(killed|OOM|exit code 137|signal SIGKILL)",
}
files=glob.glob(os.path.expanduser("~/.claude/projects/*/*.jsonl"))
for f in files:
    for line in open(f,errors="ignore"):
        if '"is_error":true' not in line and '"is_error": true' not in line: continue
        try:o=json.loads(line)
        except:continue
        def walk(x):
            if isinstance(x,dict):
                if x.get("is_error"):
                    c=x.get("content"); s=c if isinstance(c,str) else json.dumps(c)[:400]
                    for k,p in pat.items():
                        if re.search(p,s,re.I): cats[k]+=1; examples.setdefault(k,s[:160].replace("\n"," "))
                for v in x.values(): walk(v)
            elif isinstance(x,list):
                for v in x: walk(v)
        walk(o)
print("CLAUDE tool-error categories (of 510 errors):")
for k,v in cats.most_common(): print(v,k,"|",examples[k][:140])
# --- Codex: count cwd + user msgs in Dec rollouts (sample newest 120) ---
rf=sorted(glob.glob(os.path.expanduser("~/.codex/sessions/2026/12/**/*.jsonl"),recursive=True)+glob.glob(os.path.expanduser("~/.codex/sessions/2026/11/**/*.jsonl"),recursive=True))[-120:]
cwd=collections.Counter(); umsg=0; corr=collections.Counter(); errs=collections.Counter()
for f in rf:
    seen=set()
    for line in open(f,errors="ignore"):
        if '"cwd"' in line and len(cwd)<9999:
            m=re.search(r'"cwd"\s*:\s*"([^"]+)"',line)
            if m: cwd[m.group(1)]+=1
        if 'user_message' in line or '"role":"user"' in line or '"role": "user"' in line:
            try:o=json.loads(line)
            except:continue
            s=json.dumps(o)[:2000]
            # extract text fields roughly
            for tx in re.findall(r'"text"\s*:\s*"((?:[^"\\]|\\.){10,300})"',s):
                try: tx=json.loads('"'+tx+'"')
                except: continue
                if tx.startswith("<") or len(tx)<10: continue
                umsg+=1; low=tx.lower()
                for name,p in [("dont/stop",r"\b(don'?t|stop|never)\b"),("again/already",r"\b(again|already)\b"),("always/remember",r"\b(always|remember)\b"),("wrong/broken",r"\b(wrong|broken|failing|error)\b")]:
                    if re.search(p,low): corr[name]+=1
                break
        if '"is_error":true' in line or 'exit_code":1' in line or '"exit_code": 1' in line: errs["exit1_or_error"]+=1
print(f"\nCODEX sample files={len(rf)} user_texts={umsg} errs={dict(errs)}")
print("cwd top:"); [print(v,k) for k,v in cwd.most_common(12)]
print("correction-ish:",dict(corr))
