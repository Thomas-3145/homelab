# Runbook — Study pipeline (Whisper + local LLM)

Turns recorded lectures into study material: transcript, summary, key points and
exam questions. Whisper and the LLM both run in ai-lab on pve2.

> **2026-12-22:** the workstation helpers (`studieplugg-lecture-allt`, `studieplugg-lecture`,
> `studieplugg-get`) were removed from the dotfiles 2026-11-26. The server side is still in
> `ansible/roles/ai_lab/`. To use the helpers again, restore `zsh/modules/studieplugg.zsh`
> from the parent of dotfiles commit `9d03e1b`.

Every number below was measured on 2026-08-03/04. Where a setting looks wrong, it is
almost certainly deliberate — the "obvious" faster choice was tried and reverted.

## Layout

| Where | What |
|---|---|
| **ai-lab** — LXC 201, pve2, `192.168.10.41` | Ollama `:11434`, Open WebUI `:3000`, whisper-ov `localhost:9000` (transcription). Tailscale `100.70.167.71` |
| **whisper** — LXC 202, pve3, `192.168.10.42:9000` | Whisper large-v3, CPU — fallback only (`ai_lab_whisper_url`). Tailscale `100.99.245.13` |
| `ansible/roles/whisper/`, `ansible/roles/ai_lab/` | Both are Ansible-managed; never edit the scripts on the box |
| `/opt/ai-lab/{inbox,out,work}` | Input per lecture, results, scratch |

Transcription runs on whisper-ov inside ai-lab, on localhost: 3.3x faster than the
pve3 service with no loss of content, and no upload of every part over the LAN (see
`ansible/roles/ai_lab/defaults/main.yaml`). LXC 202 on pve3 still runs and is the
fallback: point `ai_lab_whisper_url` at `http://192.168.10.42:9000`.

## Daily use

```bash
# whole lecture (video parts + slide PDF), start → wait → fetch → file away
studieplugg-lecture-allt F6 ~/studier/sommarkurser/grundämnen/föreläsningar

# same but detached — you can close the laptop; ntfy pings when done
studieplugg-lecture F6 ~/studier/sommarkurser/grundämnen/föreläsningar
studieplugg-get
```

Files must match `<name>*` for the helper's glob to pick them up. A lecture video
called `Föreläsning 7.mp4` will **not** be copied for `F7` — rename it `F7_del_1.mp4`.
The slide PDF is optional but worth having: it grounds terminology and fixes what
Whisper mishears.

LXC 201 is pinned to the P-cores (host CPUs `0-5`).

## Settings that are load-bearing

In `ansible/roles/ai_lab/defaults/main.yaml`. Do not change these on speed grounds
alone — each was measured on output quality.

| Setting | Value | Why |
|---|---|---|
| `ai_lab_llm_model` | `qwen3.6:35b-a3b` | MoE: 36B parameters, ~3B active per token. 21x faster prefill and 17.6x faster generation than `llama3.3:70b`, **and** better output. One lecture: ~149 min → ~17 min |
| `ai_lab_num_ctx` | `32768` | 8192 truncated the summary mid-heading (`truncated = 1`) |
| `ai_lab_num_thread` | `6` | Generation is a per-token barrier and does not parallelise. 14 threads measured 6.3 tok/s against 6 threads at 14.2. Ollama autodetects too many if this is unset |
| `think:false` (in the templates) | on | qwen3.6 reasons into a separate `thinking` field and only writes `response` when finished. Without this a reduce step spent all 8192 context tokens deliberating and returned an **empty file** |
| `ai_lab_chunk_words` | `3000` | See below |
| `ai_lab_vision_slides` | `0` | See below |

### Why chunking stays on

A whole lecture (longest is 13,169 words ≈ 18k tokens) now fits in 32768, so
single-pass is possible. It was tried and reverted: the F1 summary lost the course
code, the excursion details and the Oddo-Harkins rule.

Map-reduce has a property that looks like pure loss but is not — it **guarantees
coverage**. Every chunk is summarised on its own, so nothing can be skipped. Handed
the whole transcript at once the model compresses harder and drops things itself.

### Why vision is off

The model can read images, and the code to send figure-heavy slides is still in
`studieplugg-lecture.j2` (`ollama_gen_vision`, pages ranked by `pdfimages -list`).
It is disabled because it measured *worse*: eight images cost ~6000 context tokens,
cut generation from 14.2 to 5.0 tok/s, and crowded out the slide text — every course
detail vanished (Athena, Ytterby, KZ1001, Oddo-Harkins: 2 hits each → 0).

**Caveat: the mechanism was never isolated.** That same run also switched to
single-pass, so the regression may belong to either change. Re-testing means running
single-pass with `VISION_SLIDES=0` as the control first — one variable at a time.

## Live lectures

> The directory below no longer exists on the workstation (checked 2026-12-22).
> `zoom-live-transcribe.sh` is kept in `homelab-hardware/configuration/ai/`.

Two scripts in `~/studier/sommarkurser/grundämnen/inspelning/`, run in separate
terminals: `zoom-live-transcribe.sh` captures Zoom audio to a growing transcript, and
`question-watch.sh` follows it, spots questions the lecturer asks and answers them
from the course material. See the README there.

## Traps

- **`${#arr[@]}` in a `.j2`** kills the template with "Missing end of comment tag" —
  Jinja reads the brace-hash as a comment opener. Test with `[[ -n "${arr[*]:-}" ]]`.
- **`echo "$json"` under dash** expands the `\n` escapes and corrupts the document.
  Pipe `curl` straight into `jq`.
- **Ansible can report `failed=1` and still look applied.** Always verify the
  deployed script on the box afterwards.
- **`pct exec` gives no login shell** — use the full path, `/usr/local/bin/...`.
- **Never let the thread count exceed the cpuset.** Generation collapses to well under
  1 tok/s. Explained in
  [ADR-003](../adr-Architecture-Decision-Records/003-llm-inference-tuning-ai-lab.md).
- `/tmp` is cleared on boot; scripts must not assume a previous run left files there.

## Related

- pve2's CPU power limit — `docs/`, memory `todo-pve2-thermal`. It is capped at 45 W
  and costs under 1% throughput; do not raise it without re-measuring.
- `scripts/llm-bench.sh` — benchmark harness. Records tok/s alongside peak temperature
  and throttle delta, so a fast number bought with throttling is visible.
