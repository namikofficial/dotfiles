# Repo map (GENERATED — do not hand-edit)

Generated 2026-12-12 by `dotfiles/ai/scripts/gen-repo-map.py` from
manifests under `~/Documents/code`. Regenerate after adding/removing a
repo or changing a package-manager pin. Commands shown are *present* in
manifests, not an endorsement that every repo has a full verify gate —
`—` in Verify scripts means the agent must report `NOT_CONFIGURED`
(see `VERIFICATION.md`), not invent a check.

| Path | Stack | Package manager / node | Verify scripts present | Compose ports | AGENTS.md lines | .env.example |
|---|---|---|---|---|---|---|
| `ai` | node+compose | pnpm@10.33.2 | dev,test,lint,typecheck | 6333 | 41 | Y |
| `archive-code/nox-billings` | node+compose | pnpm@11.5.1 node>=24.16.0 <25 | test,lint,typecheck | just:dev,up,api,web,mobile,emulator | 5433 | 594 | Y |
| `archive-code/nox-tickets` | node+compose | pnpm@10.11.0 node>=24 | dev,build,lint,typecheck,check | 5432 | 500 | Y |
| `archive-code/seo-marketing-automation` | node | pnpm@10.33.2 | build,test | — | none | — |
| `archive-code/workspace` | — | — | — | just:default,setup,preflight,validate-env,up,backend-run | — | 208 | Y |
| `author-clipboard` | rust | — | — | just:default,build,build-release,check,fmt,fmt-check | — | 144 | Y |
| `dotfiles` | rust+android | — | — | — | 69 | — |
| `healing-tuch` | — | — | — | — | 15 | — |
| `hypr-phone` | rust | — | — | — | none | — |
| `nox-browser-bridge` | node | — | build,test,typecheck | — | 63 | — |
| `nox-colors` | node | — | dev,build | — | none | — |
| `noxflow-dojo` | node | — node>=22 | dev,build,test,lint,typecheck | — | 71 | — |
| `noxloops` | android | — | — | just:android_home,ndk,android_platform,jni_libs,host_build,default | — | 148 | — |
| `noxorigin/nox-beat-reclaim` | godot+android | — | — | just:godot,apk,aab,default,run,import | — | 89 | — |
| `noxorigin/nox-crypt` | godot+android | — | — | just:godot,default,setup,run,lint,test | — | 11 | — |
| `noxorigin/nox-dead-route` | godot+android | — | — | just:godot,jobs,gdtoolkit,src,default,import | — | 10 | — |
| `noxorigin/nox-factory` | godot+android | — | — | — | 15 | — |
| `noxorigin/nox-game-assets` | godot | — | — | — | 20 | — |
| `noxorigin/nox-game-kit` | rust+godot+android | — | — | — | 37 | — |
| `noxorigin/nox-namik-sales` | — | — | — | just:db-up,up,down,restart,llm-up,llm-down | — | none | — |
| `noxorigin/nox-packer` | godot+android | — | — | just:GODOT_BIN,default,dev,setup,build,install | — | 22 | — |
| `noxorigin/nox-rings` | godot+android | — | — | just:default,build,install,run,test,test-unit | — | none | — |
| `noxorigin/nox-tickets` | node+compose | pnpm@10.11.0 node>=24 | dev,build,lint,typecheck,check | 5432 | 513 | Y |
| `noxorigin/noxorigin` | node+compose | pnpm@11.20.0 node>=24 <25 | dev,build,lint,typecheck,check | just:default,help,up,down,restart,reconcile | 5432,6379 | 75 | Y |
| `noxorigin/noxorigin-docs` | node | pnpm@11.5.1 node>=24.16.0 <25 | dev,build | — | 36 | — |
| `noxorigin/noxorigin-echo-vault` | android | — | — | — | none | — |
| `noxorigin/noxorigin-molt` | — | — | — | — | none | — |
| `noxorigin/noxorigin-website` | node | pnpm@10.33.2 | dev,build,lint,typecheck | — | 110 | Y |
| `noxorigin/pitch-to-legend` | godot+android | — | — | just:godot,default,bootstrap,lint,validate-content,test | — | 103 | — |
| `noxorigin/seo-marketing-automation` | node+compose | pnpm@10.33.2 | build,test | just:default,up,down,status,studio,studio-dev | 5432,6379 | 60 | — |
| `noxplate` | node | pnpm@11.20.0 node24.x | build,test,lint,typecheck,check | — | none | — |
| `noxplay` | node+compose | pnpm@10.33.2 node>=24 | dev,build,test,lint,typecheck,check | 55432,55433 | 100 | Y |
| `pmtc/pmtc-website` | node | pnpm@11.20.0 node>=22.22.0 | dev,build,typecheck | — | 70 | Y |
| `threadhawk` | node+compose | pnpm@10.33.2 node>=24 | dev,build,test,lint,typecheck | 4000,5173,5432,6379 | 58 | Y |
| `trackMe` | — | — | — | just:default,up,tunnel-setup,api,web,mobile | — | 189 | — |
