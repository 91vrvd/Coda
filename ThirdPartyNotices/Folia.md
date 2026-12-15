# Folia (folia-major)

- **Upstream**: https://github.com/chthollyphile/folia-major
- **Version**: v0.8.4 (commit embedded in offline stage bundle)
- **License**: GNU Affero General Public License v3.0 (AGPL-3.0)

## Usage in Coda

`Sources/Coda/Features/Player/FoliaStageBundle/` contains a standalone, offline static bundle built directly from `folia-major`'s visualizer renderer (`VisualizerRenderer` with all 19 built-in kinetic lyric visualizers and 6 shell background renderers).

It is loaded on demand inside an isolated `WKWebView` via a local `coda-folia://` custom URL scheme only when the user explicitly enables Folia dynamic lyrics in Settings, with zero external CDN requests and zero runtime overhead when disabled.
