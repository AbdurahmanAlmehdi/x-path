import {loadFont} from '@remotion/fonts';
import {Easing, staticFile} from 'remotion';

// XPath "Run Sheet" tokens, dark theme (docs/design/system/project/assets/Handoff/xp-tokens.css).
export const c = {
  window: '#141412',
  sidebar: '#191917',
  base: '#1A1A18',
  raised: '#1E1E1B',
  sunken: '#121210',
  overlay: '#262623',
  hover: '#262622',
  selected: '#2A2A25',
  text: '#ECEAE3',
  text2: '#A8A59B',
  text3: '#97948A',
  disabled: '#5E5C55',
  border: '#33322D',
  borderSubtle: '#262622',
  borderStrong: '#7A776D',
  accent: '#7EA2FF',
  accentContainer: '#1D2742',
  accentOn: '#B5CAFF',
  onAccent: '#0F1424',
  positive: '#4CC38A',
  positiveContainer: '#12291D',
  positiveOn: '#5CCB94',
  negative: '#F97066',
  warning: '#F0B44C',
  attentionContainer: '#2D2310',
  attentionOn: '#F5C873',
  infoContainer: '#172238',
  infoOn: '#8FBBFF',
  merged: '#BBA6FF',
  mergedContainer: '#241C3A',
  logSurface: '#10100E',
  logGutter: '#151513',
  logText: '#DAD7CE',
  logDim: '#8F8C83',
  logStderr: '#241D10',
  logCurrent: '#1A2232',
  cyan: '#5CC8D6',
  magenta: '#E08BE0',
  green: '#4CC38A',
  yellow: '#F5C873',
};

export const sans = '"IBM Plex Sans", -apple-system, sans-serif';
export const mono = '"IBM Plex Mono", ui-monospace, Menlo, monospace';

// motion.easing.* tokens.
export const ease = {
  standard: Easing.bezier(0.2, 0, 0, 1),
  enter: Easing.bezier(0.05, 0.7, 0.1, 1),
  exit: Easing.bezier(0.3, 0, 1, 1),
};

const faces: [string, string, string][] = [
  ['IBM Plex Sans', 'IBMPlexSans-Regular.ttf', '400'],
  ['IBM Plex Sans', 'IBMPlexSans-Medium.ttf', '500'],
  ['IBM Plex Sans', 'IBMPlexSans-SemiBold.ttf', '600'],
  ['IBM Plex Sans', 'IBMPlexSans-Bold.ttf', '700'],
  ['IBM Plex Mono', 'IBMPlexMono-Regular.ttf', '400'],
  ['IBM Plex Mono', 'IBMPlexMono-Medium.ttf', '500'],
  ['IBM Plex Mono', 'IBMPlexMono-SemiBold.ttf', '600'],
];

for (const [family, file, weight] of faces) {
  loadFont({family, url: staticFile(`fonts/${file}`), weight});
}
