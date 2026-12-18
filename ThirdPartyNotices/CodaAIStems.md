# CodaAIStems (Linwf2004/Coda)

- Source: https://github.com/Linwf2004/Coda (branch `ai-stems-plugin`)
- License: GNU Affero General Public License v3.0 (AGPL-3.0)

Ported and integrated natively into Coda's accompaniment engine:
- 6-connection parallel HTTP Range resumable `SegmentedDownloader` with `.part` + `.json` sidecar persistence, exact byte verification, and `hf-mirror.com` mirror-first + `huggingface.co` fallback.
- 4-channel stem separation (`Local CoreML HTDemucs`, `Replicate`, `HuggingFace Gradio Space`, `Custom API`) with Keychain-stored credentials and cross-platform fuzzy stem cache reuse.
- HTDemucs CoreML FP16 model optimization (`computeUnits = .all`, 1/8 overlap-add window).
