# The XPath demo video

The one-minute product demo (1920×1080, 30 fps, about 57 seconds), made with
[Remotion](https://www.remotion.dev). It is not part of any XPath release, and nothing in the
gate builds it. The rendered video is not in the repository: it is on YouTube, where the website's
`/demo` link points (`site/public/_redirects`), and attached to the README for GitHub's player.

```sh
cd demo-video
npm ci
npm run dev       # Remotion Studio, to preview and scrub
npm run render    # out/xpath-demo.mp4
```

`npm run soundtrack` writes `public/audio/soundtrack.wav`, a synthesized music bed with the UI
sounds of every scene, from `tool/soundtrack.mjs`. It is the same file byte for byte each time, so
it is not committed; `dev` and `render` write it first. When a scene's length changes, move the
cues in `tool/soundtrack.mjs` with it.

## What is in it

- `src/XPathDemo.tsx`: the scenes in order and their lengths.
- `src/scenes`: one file per scene. Hook, the logo, three scenes on real screenshots of the macOS
  app (`public/shots`, a sample project), the pipeline of a production release, runners, the
  stores, the command line, an agent stopping at a gate, the features and the outro.
- `src/ui`: the window, terminal, status and headline pieces the scenes share; `src/theme.ts` the
  colours and fonts.
- `public/brand`: copies of `docs/design/brand` files. `public/fonts`: IBM Plex Sans and Mono,
  unmodified, under the SIL Open Font License (`public/fonts/OFL.txt`).

Every claim in a scene must be one the code backs, as on the website: no iOS builds on Linux, no
App Store review submission.

## Shorter cuts

Each scene starts 14 frames before the previous one ends. To render one part:

```sh
npx remotion render XPathDemo out/clip-runners.mp4 --frames=771-936    # runners
npx remotion render XPathDemo out/clip-agent.mp4 --frames=1108-1469    # the command line and an agent at a gate
npx remotion render XPathDemo out/clip-release.mp4 --frames=404-1122   # dispatch to the stores
npx remotion render XPathDemo out/clip-hook.mp4 --frames=0-186         # the hook and the logo
```

Run `npm run soundtrack` first if `public/audio/soundtrack.wav` is missing. Add `--muted` for a
cut without sound.

Remotion has its own license: free for individuals and small teams, see
[remotion.dev/license](https://www.remotion.dev/license).
