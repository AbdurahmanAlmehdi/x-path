import React from 'react';
import {AbsoluteFill, useCurrentFrame} from 'remotion';
import {c, mono} from '../theme';
import {Backdrop} from '../ui/Backdrop';
import {Headline} from '../ui/Headline';
import {progress} from '../ui/motion';
import {Terminal, TermLine} from '../ui/Terminal';

// The output follows `describeRun` and `renderTable` in apps/xp/lib/src.
const dispatch =
  'xp dispatch xpath-demo prod-release --flavor prod --platform ios --platform android --bump patch';
const table = [
  'JOB                   NAME                    STAGE  STATE',
  'job_6f2a91c04b7e1d3a  Prepare prod            0      queued',
  'job_0b7c55e1a9f2c604  Check prod for android  1      queued',
  'job_93de0a17c4b8f2e5  Check prod for ios      1      queued',
  'job_1c4f8b2a6e90d7a3  Build prod for android  2      queued',
  'job_7a3c9e5d1b2f4086  Build prod for ios      2      queued',
];

const lines: TermLine[] = [
  {at: 10, prompt: dispatch, cps: 66},
  {at: 60, text: 'Dispatched run_8c41f2a9e07b61d4.', color: c.text},
  {at: 60, text: ''},
  {at: 62, text: 'run_8c41f2a9e07b61d4  waiting_for_approval  2.4.1+121', color: c.yellow},
  {at: 62, text: 'sha: a4f91b5  dispatched: 2026-10-17 15:02', color: c.logDim},
  {at: 64, text: ''},
  ...table.map((text, i): TermLine => ({at: 64 + i * 2, text, color: i === 0 ? c.logDim : c.logText})),
  {at: 78, text: ''},
  {at: 78, text: 'Waiting for approval apr_5d2c19e0b4a7f831 (prod_release). Approve', color: c.yellow},
  {at: 78, text: 'with: xp approvals approve apr_5d2c19e0b4a7f831', color: c.yellow},
  {at: 90, text: ''},
  {at: 92, prompt: 'xp logs job_7a3c9e5d1b2f4086 -f', cps: 50},
  {at: 116, text: '[xp] step 2/5 Build iOS · This Mac · Flutter 3.47.4', color: c.logDim},
  {at: 121, text: '$ flutter build ipa --release --flavor prod --build-number 121', color: c.text, bold: true},
  {at: 128, text: 'Running pod install...'},
  {at: 136, text: '√ Xcode archive done. 212.4s'},
  {at: 146, text: '√ Built build/ios/ipa/brew.ipa (31.8MB)', color: c.green},
];

const commands = ['dispatch', 'logs -f', 'approvals', 'releases', 'runners', 'workflows', '--json'];

/** The `xp` CLI: the same engine, from a terminal. */
export const Cli: React.FC = () => {
  const frame = useCurrentFrame();
  const enter = progress(frame, 0, 22);
  return (
    <Backdrop>
      <AbsoluteFill>
        <div style={{position: 'absolute', left: 110, top: 0, bottom: 0, width: 470, display: 'flex', flexDirection: 'column', justifyContent: 'center'}}>
          <Headline
            eyebrow="07 · CLI"
            text="Same engine. *Your terminal.*"
            sub="Everything the app does, xp does too. Scripts get --json and stable exit codes."
            size={70}
            width={470}
            start={4}
          />
          <div style={{display: 'flex', flexWrap: 'wrap', gap: 10, marginTop: 34}}>
            {commands.map((command, i) => {
              const p = progress(frame, 40 + i * 4, 12);
              return (
                <div
                  key={command}
                  style={{
                    fontFamily: mono,
                    fontSize: 19,
                    color: c.accentOn,
                    background: c.accentContainer,
                    border: `1px solid ${c.accent}33`,
                    borderRadius: 6,
                    padding: '7px 12px',
                    opacity: p,
                    transform: `translateY(${(1 - p) * 10}px)`,
                  }}
                >
                  xp {command}
                </div>
              );
            })}
          </div>
        </div>
        <div style={{position: 'absolute', left: 640, top: 190, opacity: enter, transform: `translateX(${(1 - enter) * 120}px)`}}>
          <Terminal width={1200} height={700} title="zsh — ~/brew_app" lines={lines} fontSize={17} />
        </div>
      </AbsoluteFill>
    </Backdrop>
  );
};
